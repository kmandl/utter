import Foundation
import Network

/// Meldet, wenn wieder eine Internetverbindung besteht (NWPathMonitor, macOS 10.14+).
/// Sendet selbst nichts; die App zeigt nur einen Hinweis auf gespeicherte Aufnahmen.
final class NetworkWatcher {
    /// Wird auf dem Main-Thread aufgerufen, wenn der Pfad (wieder) `.satisfied` ist –
    /// auch bei der ersten Meldung nach dem Start, wenn dann schon eine Verbindung besteht.
    var onBecameOnline: (() -> Void)?

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.kmandl.utter.network")
    /// Letzter bekannter Zustand (nil = noch keine Meldung), nur auf dem Main-Thread benutzt.
    private var wasSatisfied: Bool?

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self = self else { return }
                let before = self.wasSatisfied
                self.wasSatisfied = ok
                if ok && before != true { self.onBecameOnline?() }
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
    }
}
