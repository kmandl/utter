import Foundation
import Network

/// Reports changes of the internet connection (NWPathMonitor, macOS 10.14+).
/// Sends nothing itself; the app only displays the state ("Offline", "Back online").
final class NetworkWatcher {
    /// Current state according to NWPathMonitor (`.satisfied` or `.requiresConnection`), used on the main thread only.
    /// `true` until the first report, so that nothing is wrongly considered offline. Note: Wi-Fi without
    /// internet often still reports `.satisfied` – the short timeout in `GroqClient` covers that.
    private(set) var isOnline = true

    /// Called on the main thread when the state changes (`true` = online) –
    /// also on the first report after launch (online or offline). `isOnline` is already set by then.
    var onChange: ((Bool) -> Void)?

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.kmandl.utter.network")
    /// Last known state (nil = no report yet), used on the main thread only.
    private var wasSatisfied: Bool?

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            // `.requiresConnection` (on-demand VPN, always-on VPN): the connection is only established on the first
            // request – treat as online, then Utter simply tries (if it fails, the recording is kept).
            let ok = path.status == .satisfied || path.status == .requiresConnection
            DispatchQueue.main.async {
                guard let self = self else { return }
                let before = self.wasSatisfied
                self.wasSatisfied = ok
                self.isOnline = ok
                if before != ok { self.onChange?(ok) }
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
    }
}
