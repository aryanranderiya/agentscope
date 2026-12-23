import Foundation

/// Takes a reading every few seconds on its own thread and hands each one to the main queue.
public final class Feed {
    private let monitor: Monitor
    private let interval: TimeInterval
    private let deliver: (Result<Snapshot, Error>) -> Void

    public init(monitor: Monitor, interval: TimeInterval, deliver: @escaping (Result<Snapshot, Error>) -> Void) {
        self.monitor = monitor
        self.interval = interval
        self.deliver = deliver
    }

    public func start() {
        let thread = Thread { [self] in
            while true {
                let started = Date()
                autoreleasepool {
                    let result = Result { try monitor.tick() }
                    DispatchQueue.main.async { self.deliver(result) }
                }
                Thread.sleep(forTimeInterval: max(0.05, interval - Date().timeIntervalSince(started)))
            }
        }
        // Readings must keep coming on an overloaded Mac: that is when the app is opened.
        thread.qualityOfService = .userInitiated
        thread.start()
    }
}
