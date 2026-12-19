import Foundation

/// The operation's value, or `fallback` once `duration` has passed, whichever comes first.
///
/// Unlike a task group, this does not wait for the operation once the time is up: the operation
/// is cancelled and left to end on its own, so even a call that ignores being cancelled cannot
/// hold the caller past the deadline. Cancelling the caller returns `fallback` at once.
func withDeadline<T: Sendable>(
    _ duration: Duration,
    otherwise fallback: T,
    _ operation: @escaping @Sendable () async -> T
) async -> T {
    let gate = FirstAnswer<T>()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            let work = Task { gate.answer(await operation()) }
            let timer = Task {
                try? await Task.sleep(for: duration)
                gate.answer(fallback)
            }
            gate.start(continuation, fallback: fallback) {
                work.cancel()
                timer.cancel()
            }
        }
    } onCancel: {
        gate.answer(fallback)
    }
}

/// Hands the first answer to the waiting caller, exactly once, then stops the rest.
private final class FirstAnswer<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var pending: T?
    private var stopAll: (@Sendable () -> Void)?
    private var answered = false

    /// Called once, from inside `withCheckedContinuation`. An answer that came first (an early
    /// cancel, or an operation that returned at once) is delivered straight away.
    func start(
        _ continuation: CheckedContinuation<T, Never>,
        fallback: T,
        stop: @escaping @Sendable () -> Void
    ) {
        let early: T? = lock.withLock {
            if let pending {
                answered = true
                return pending
            }
            self.continuation = continuation
            self.stopAll = stop
            return nil
        }
        if let early {
            stop()
            continuation.resume(returning: early)
        }
    }

    func answer(_ value: T) {
        let (waiting, stop): (CheckedContinuation<T, Never>?, (@Sendable () -> Void)?) = lock.withLock {
            guard !answered else { return (nil, nil) }
            guard let continuation else {
                if pending == nil { pending = value }
                return (nil, nil)
            }
            answered = true
            self.continuation = nil
            defer { stopAll = nil }
            return (continuation, stopAll)
        }
        stop?()
        waiting?.resume(returning: value)
    }
}
