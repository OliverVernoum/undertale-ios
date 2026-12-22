/// Single funnel from touch, controller and keyboard into the runner. Main thread only.
final class InputHub {
    static let shared = InputHub()
    private var queue = KeyQueue()

    private init() {}

    func press(_ k: GameKey, source: String) { queue.press(k, source: source) }
    func release(_ k: GameKey, source: String) { queue.release(k, source: source) }
    func hold(_ keys: Set<GameKey>, source: String) { queue.hold(keys, source: source) }

    /// Called by the shell once per game step, right after bs_begin_frame.
    func flush() {
        queue.flush { vk, down in bs_key(vk, down) }
    }

    func releaseAll() {
        queue.clear()
        bs_release_all_keys()
    }
}
