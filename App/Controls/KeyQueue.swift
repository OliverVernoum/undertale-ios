// Pure input logic: no UIKit, no C. Unit-tested in Tests/KeyQueueTests.swift.

enum GameKey: Int32, CaseIterable {
    case confirm = 90, cancel = 88, menu = 67, left = 37, up = 38, right = 39, down = 40, escape = 27
    // Mad Mew Mew's red half (I J K L). The game reads these only in debug code, apart from an L egg on its title screen.
    case redUp = 73, redLeft = 74, redDown = 75, redRight = 76
}

/// Reference-counts key sources and queues transitions so each key changes at most once per flush.
struct KeyQueue {
    private var sources: [GameKey: Set<String>] = [:]
    private var pending: [(key: GameKey, down: Bool)] = []

    mutating func press(_ key: GameKey, source: String) {
        let wasUp = sources[key, default: []].isEmpty
        sources[key, default: []].insert(source)
        if wasUp { enqueue(key, down: true) }
    }

    mutating func release(_ key: GameKey, source: String) {
        guard sources[key]?.remove(source) != nil, sources[key]?.isEmpty == true else { return }
        enqueue(key, down: false)
    }

    /// Makes `keys` exactly what this source holds.
    mutating func hold(_ keys: Set<GameKey>, source: String) {
        for key in GameKey.allCases {
            if keys.contains(key) { press(key, source: source) } else { release(key, source: source) }
        }
    }

    mutating func flush(_ emit: (Int32, Bool) -> Void) {
        var sent: Set<GameKey> = []
        var later: [(key: GameKey, down: Bool)] = []
        for edge in pending {
            if sent.insert(edge.key).inserted {
                emit(edge.key.rawValue, edge.down)
            } else {
                later.append(edge)
            }
        }
        pending = later
    }

    mutating func clear() {
        sources.removeAll()
        pending.removeAll()
    }

    private mutating func enqueue(_ key: GameKey, down: Bool) {
        let queued = pending.indices.filter { pending[$0].key == key }
        // Mashing faster than the step rate must not build up lag: dropping the last (opposite) edge
        // leaves the same final state.
        if queued.count >= 4, let last = queued.last {
            pending.remove(at: last)
        } else {
            pending.append((key: key, down: down))
        }
    }
}

/// 8-way sectors shared by the touch D-pad and the analog stick.
enum DPadSectors {
    /// `dx`, `dy` are offsets from the center in units of the pad radius; +y is down.
    /// Cardinals span 50 degrees and diagonals 40; held directions get 5 degrees of hysteresis.
    static func directions(dx: Double, dy: Double, deadZone: Double,
                           previous: Set<GameKey> = []) -> Set<GameKey> {
        let limit = previous.isEmpty ? deadZone : deadZone * 0.75
        guard (dx * dx + dy * dy).squareRoot() > limit else { return [] }
        let horizontal: GameKey = dx < 0 ? .left : .right
        let vertical: GameKey = dy < 0 ? .up : .down
        let enter = 0.4663   // tan 25 deg
        let stay = 0.3640    // tan 20 deg
        var keys: Set<GameKey> = []
        if abs(dx) > abs(dy) * (previous.contains(horizontal) ? stay : enter) { keys.insert(horizontal) }
        if abs(dy) > abs(dx) * (previous.contains(vertical) ? stay : enter) { keys.insert(vertical) }
        return keys
    }
}
