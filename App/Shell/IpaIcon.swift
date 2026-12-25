import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// Puts another icon into an .ipa before it is signed and installed. Updates come without any art of the game, so the app adds the heart
/// from the player's own copy to each one here on the device. The same change as tools/game_icon.py makes.
enum IpaIcon {
    struct Entry {
        let name: String
        let method: Int, packed: Int, size: Int, offset: Int
        /// Its part of the table at the end.
        let record: Data
    }

    /// `icons`: file name and PNG. Everything else in the archive stays as it is.
    static func add(_ icons: [String: Data], to ipa: Data) throws -> Data {
        let (entries, table) = try read(ipa)
        guard let info = entries.first(where: { $0.name.hasPrefix("Payload/") && $0.name.hasSuffix(".app/Info.plist") && $0.name.split(separator: "/").count == 3 }),
              var plist = try PropertyListSerialization.propertyList(from: contents(of: info, in: ipa), format: nil) as? [String: Any]
        else { throw damaged }
        // Without CFBundleIconName iOS takes these files instead of the icon in the asset catalog.
        plist["CFBundleIconName"] = nil
        // The others, "Icon-dog60x60@2x.png", can be chosen in the wardrobe.
        let others = icons.keys.compactMap { $0.hasPrefix("Icon-") && $0.hasSuffix("60x60@2x.png") ? String($0.dropFirst(5).dropLast(12)) : nil }
        for (key, sizes) in [("CFBundleIcons", ["60x60"]), ("CFBundleIcons~ipad", ["60x60", "76x76"])] {
            func files(_ name: String) -> [String: Any] { ["CFBundleIconFiles": sizes.map { name + $0 }] }
            plist[key] = ["CFBundlePrimaryIcon": files("GameIcon"), "CFBundleAlternateIcons": Dictionary(uniqueKeysWithValues: others.map { ($0, files("Icon-" + $0)) })]
        }
        let folder = info.name.dropLast("Info.plist".count)
        var new = [info.name: try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)]
        for (name, png) in icons { new[folder + name] = png }

        // The old files, the new ones behind them, and a new table without what was replaced.
        var out = ipa.prefix(table), records = Data(), count = 0
        for entry in entries where new[entry.name] == nil {
            records.append(entry.record)
            count += 1
        }
        for (name, data) in new.sorted(by: { $0.key < $1.key }) {
            let path = Data(name.utf8), at = out.count
            // version, flags (names are UTF-8), stored, 1 January 2026, checksum, both sizes, length of the name, nothing extra
            let common = bytes(le16(20), le16(0x800), le16(0), le16(0), le16(0x5C21), le32(crc(data)), le32(data.count), le32(data.count),
                               le16(path.count), le16(0))
            out.append(contentsOf: bytes(le32(0x04034B50), common))
            out.append(path)
            out.append(data)
            // made on Unix, no comment, first disk, no flags, an ordinary file
            records.append(contentsOf: bytes(le32(0x02014B50), le16(0x0314), common, le16(0), le16(0), le16(0), le32(0o100644 << 16), le32(at)))
            records.append(path)
            count += 1
        }
        let start = out.count
        guard count < 0xFFFF, start + records.count < 0xFFFF_FFFF else { throw damaged }
        out.append(records)
        out.append(contentsOf: bytes(le32(0x06054B50), le16(0), le16(0), le16(count), le16(count), le32(records.count), le32(start), le16(0)))
        return out
    }

    /// The icons that an update's wardrobe has, by id, as `Award.icon`: it can have some that this version does not know. [:] = it has no list.
    static func wanted(by ipa: Data) throws -> [String: String] {
        guard let list = try read(ipa).0.first(where: { $0.name.hasPrefix("Payload/") && $0.name.hasSuffix(".app/icons.json") && $0.name.split(separator: "/").count == 3 }),
              let icons = try? JSONDecoder().decode([String: String].self, from: contents(of: list, in: ipa)) else { return [:] }
        // The id becomes the name of a file.
        return icons.filter { $0.key.range(of: "^[a-z0-9_]{1,40}$", options: .regularExpression) != nil && $0.value.range(of: "^[0-9] [A-Za-z0-9_]{1,63} [0-9]{1,4}$", options: .regularExpression) != nil }
    }

    private static let damaged = ShellError("The update is damaged. Try again.")

    /// The files, and where their table begins.
    static func read(_ zip: Data) throws -> ([Entry], Int) {
        let zip = Data(zip) // indexes from 0
        guard let end = zip.range(of: Data(le32(0x06054B50)), options: .backwards)?.lowerBound, end + 22 <= zip.count else { throw damaged }
        let count = number(zip, end + 10, 2), table = number(zip, end + 16, 4)
        var entries: [Entry] = [], at = table
        for _ in 0..<count {
            guard at + 46 <= end, number(zip, at, 4) == 0x02014B50 else { throw damaged }
            let name = number(zip, at + 28, 2), size = 46 + name + number(zip, at + 30, 2) + number(zip, at + 32, 2)
            guard at + size <= end else { throw damaged }
            entries.append(Entry(name: String(decoding: zip[at + 46..<at + 46 + name], as: UTF8.self), method: number(zip, at + 10, 2),
                                 packed: number(zip, at + 20, 4), size: number(zip, at + 24, 4), offset: number(zip, at + 42, 4), record: zip[at..<at + size]))
            at += size
        }
        return (entries, table)
    }

    static func contents(of entry: Entry, in zip: Data) throws -> Data {
        let zip = Data(zip)
        guard entry.offset + 30 <= zip.count else { throw damaged }
        let start = entry.offset + 30 + number(zip, entry.offset + 26, 2) + number(zip, entry.offset + 28, 2)
        guard start + entry.packed <= zip.count else { throw damaged }
        let data = zip.subdata(in: start..<start + entry.packed)
        switch entry.method {
        case 0: return data
        case 8: return try (data as NSData).decompressed(using: .zlib) as Data // Apple's name for plain deflate
        default: throw damaged
        }
    }

    private static func number(_ data: Data, _ at: Int, _ bytes: Int) -> Int {
        (0..<bytes).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
    }
    private static func le16(_ value: Int) -> [UInt8] { [UInt8(value & 255), UInt8(value >> 8 & 255)] }
    private static func le32(_ value: Int) -> [UInt8] { le16(value) + le16(value >> 16) }

    private static func bytes(_ parts: [UInt8]...) -> [UInt8] { Array(parts.joined()) }

    static func crc(_ data: Data) -> Int {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? crc >> 1 ^ 0xEDB8_8320 : crc >> 1 }
        }
        return Int(~crc)
    }
}
