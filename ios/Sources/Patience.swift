import Foundation

/// Runs something that might never come back, and gives up on it after a while. The answer is nothing if it gave up.
func within<T>(_ seconds: Double, on queue: DispatchQueue, _ work: @escaping () -> T) async -> T? {
    await withCheckedContinuation { c in
        let once = Once(c)
        queue.async { once.answer(work()) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) { once.answer(nil) }
    }
}
/// Whoever answers first wins. Later answers are ignored.
private final class Once<T>: @unchecked Sendable {
    private var waiting: CheckedContinuation<T?, Never>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<T?, Never>) { waiting = c }
    func answer(_ x: T?) { let c = lock.withLock { let c = waiting; waiting = nil; return c }; c?.resume(returning: x) }
}
