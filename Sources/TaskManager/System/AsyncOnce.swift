import Foundation

/// Computes a slow, never-changing value once on a background queue.
///
/// Samplers read `value` on every tick: it is nil until the work finishes and
/// never blocks, so a slow subprocess (system_profiler) cannot delay a sample.
final class AsyncOnce<T> {
    private let lock = NSLock()
    private var result: T?

    init(_ work: @escaping () -> T) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let computed = work()
            guard let self else { return }
            self.lock.lock()
            self.result = computed
            self.lock.unlock()
        }
    }

    var value: T? {
        lock.lock()
        defer { lock.unlock() }
        return result
    }
}
