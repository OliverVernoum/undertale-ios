import SwiftUI
import UIKit

@MainActor
final class AwardCenter: ObservableObject {
    static let shared = AwardCenter()
    static let popUps = "awards.popUps"

    @Published private(set) var all: [Award] = []
    @Published private(set) var unlocked = AwardBook.unlocked()

    private init() { reload() }

    /// Also after an update file changed the list.
    func reload() {
        let files = [Bundle.main.url(forResource: "awards", withExtension: "json"), PackStore.shared.file(Award.file)]
        all = Award.merge(files.compactMap { $0.flatMap { try? Data(contentsOf: $0) }.flatMap { try? Award.read($0) } })
        checkDojo()
    }

    /// For bs_set_awards: what this game can still earn.
    func watched(in game: Game) -> String {
        all.filter { $0.game == game && unlocked[$0.id] == nil }.compactMap { award in award.when.map { "\(award.id) \($0)" } }.joined(separator: "\n")
    }

    func unlock(ids: [String]) -> [Award] { unlock(all.filter { ids.contains($0.id) }) }

    /// Found in the app itself, not in a game.
    func findSecret(_ id: String) {
        if let new = unlock(all.filter { $0.id == id && $0.secret == true }).first { Updater.shared.message = "Achievement: \(new.title)\n\(new.text)" }
    }

    @discardableResult
    func checkDojo() -> [Award] {
        let records = DojoRecords.all()
        return unlock(all.filter { $0.isEarned(by: records, challenges: ChallengeLog.load($0.game).total) })
    }

    private func unlock(_ awards: [Award]) -> [Award] {
        let new = AwardBook.unlock(awards)
        if !new.isEmpty { unlocked = AwardBook.unlocked() }
        return new
    }
}

struct AwardsView: View {
    let game: Game
    let back: () -> Void
    @ObservedObject private var center = AwardCenter.shared
    @ObservedObject private var pictures = Pictures.shared
    @AppStorage(AwardCenter.popUps) private var popUps = true
    @State private var all = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(game: Game, back: @escaping () -> Void) {
        self.game = game
        self.back = back
    }

    var body: some View {
        let awards = center.all.filter { $0.game == game }
        let mine = awards.filter { center.unlocked[$0.id] != nil }.sorted { center.unlocked[$0.id] ?? .distantPast > center.unlocked[$1.id] ?? .distantPast }
        let open = awards.filter { center.unlocked[$0.id] == nil }, shown = all ? open : Array(open.prefix(5))
        return PixelScreen(title: "ACHIEVEMENTS", back: back, scene: game == .undertale ? .ruins : .forge) {
            Host(game == .undertale ? "awards" : "awards.deltarune")
            PixelBox {
                Text("\(mine.count) of \(awards.count)").font(Theme.font(.title2)).foregroundStyle(Color(Theme.yellow))
                PixelBar(part: Double(mine.count) / Double(max(1, awards.count)))
                PixelToggle(title: "Tell me while I play", isOn: $popUps)
            }
            if !open.isEmpty {
                PixelBox(header: "Next") {
                    ForEach(shown, id: \.id) { row($0) }
                    if shown.count < open.count { PixelButton(title: "Show the other \(open.count - shown.count)") { all = true } }
                }
            }
            numbers
            if !mine.isEmpty {
                PixelBox(header: "Yours", footer: "They count in the story and in the dojo. Assist and practice do not count for fights without a hit. Loading an old save also counts what it has done.") {
                    ForEach(mine, id: \.id) { row($0) }
                }
            }
        }
        .onDisappear { News.look(at: "awards") }
    }

    private var numbers: some View {
        let lines = Stats.lines(game: game.rawValue)
        return PixelBox(header: "Your numbers") {
            MenuItem(activate: {}) { _ in
                VStack(spacing: 10) {
                    ForEach(lines, id: \.name) { one in
                        HStack { Text(one.name); Spacer(); Text(one.value).foregroundStyle(Color(Theme.yellow)) }
                    }
                }
                .font(Theme.font(.body))
                .padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(lines.map { "\($0.name), \($0.value)" }.joined(separator: ". "))
            }
        }
    }

    // A button without an action, so that a controller can scroll through them.
    private func row(_ award: Award) -> some View {
        let date = center.unlocked[award.id], secret = date == nil && award.hidden == true
        return PixelButton(title: secret ? "???" : award.title, detail: secret ? "A secret." : award.text,
                           icon: secret ? "icon_lock" : "icon_awards", picture: secret ? nil : Pictures.image(award.id),
                           mark: News.isNew(award.id, on: "awards") ? "NEW" : date.map { $0.formatted(date: .numeric, time: .omitted) }, boxed: false, selected: date != nil,
                           spoken: [secret ? "Secret" : award.title, secret ? nil : award.text, date == nil ? "locked" : "unlocked"]
                               .compactMap { $0 }.joined(separator: ", ")) {}
    }
}

/// Slides over the top of the game for a moment, one after the other. Touches go through.
@MainActor
final class AwardToast: UIView {
    private let heading = UILabel(), title = UILabel(), picture = UIImageView()
    private var waiting: [(String, String, UIImage?)] = []

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        alpha = 0
        backgroundColor = .black
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 3
        heading.font = Theme.uiFont(16)
        heading.textColor = Theme.yellow
        title.font = Theme.uiFont(20)
        title.textColor = .white
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.6
        picture.contentMode = .scaleAspectFit
        picture.layer.magnificationFilter = .nearest
        addSubview(picture)
        for label in [heading, title] {
            label.textAlignment = .center
            addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ awards: [Award]) {
        guard !awards.isEmpty else { return }
        // An old save can bring many at once.
        waiting += awards.count > 3 ? [("Achievements", "\(awards.count) new ones, see the menu", nil)] : awards.map { ("Achievement", $0.title, Pictures.image($0.id)) }
        if alpha == 0 { showNext() }
    }

    func show(heading: String, title: String) {
        waiting.append((heading, title, nil))
        if alpha == 0 { showNext() }
    }

    private func showNext() {
        guard !waiting.isEmpty, let host = superview else { return }
        (heading.text, title.text, picture.image) = waiting.removeFirst()
        let side: CGFloat = picture.image == nil ? 0 : 48
        let safe = host.safeAreaLayoutGuide.layoutFrame
        let width = min(max(heading.intrinsicContentSize.width, title.intrinsicContentSize.width) + 32 + side, safe.width - 24)
        frame = CGRect(x: safe.midX - width / 2, y: safe.minY + 8, width: width, height: 64)
        picture.frame = CGRect(x: 10, y: 10, width: 44, height: 44)
        heading.frame = CGRect(x: 12 + side, y: 8, width: width - 24 - side, height: 20)
        title.frame = CGRect(x: 12 + side, y: 30, width: width - 24 - side, height: 26)
        UIAccessibility.post(notification: .announcement, argument: "\(heading.text ?? ""): \(title.text ?? "")")
        UIView.animate(withDuration: 0.2) { self.alpha = 1 } completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 3) { self.alpha = 0 } completion: { _ in self.showNext() }
        }
    }
}
