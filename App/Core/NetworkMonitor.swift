import Combine
import Foundation
import Network

@MainActor
final class NetworkMonitor: ObservableObject {
    private final class PathMonitorHandle: @unchecked Sendable {
        private let monitorQueue = DispatchQueue(
            label: "com.antigravitymobile.network-monitor",
            qos: .utility
        )
        private let lock = NSLock()
        private var monitor: NWPathMonitor?

        func start(onUpdate: @escaping @Sendable (Bool, Bool) -> Void) {
            lock.lock()
            defer { lock.unlock() }
            guard monitor == nil else { return }

            let pathMonitor = NWPathMonitor()
            pathMonitor.pathUpdateHandler = { path in
                onUpdate(path.status == .satisfied, path.isExpensive)
            }
            monitor = pathMonitor
            pathMonitor.start(queue: monitorQueue)
        }

        func stop() {
            lock.lock()
            let activeMonitor = monitor
            monitor = nil
            lock.unlock()

            activeMonitor?.pathUpdateHandler = nil
            activeMonitor?.cancel()
        }

        deinit {
            stop()
        }
    }

    @Published private(set) var isConnected: Bool = true
    @Published private(set) var isExpensive: Bool = false

    private let handle = PathMonitorHandle()

    init() {}

    func start() {
        handle.start { [weak self] connected, expensive in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isConnected = connected
                self.isExpensive = expensive
            }
        }
    }

    func stop() {
        handle.stop()
    }
}
