import Foundation
import SerenityCore

final class GuardClient {
    private var connection: NSXPCConnection?

    func report(healthy: Bool, lock: GuardLock?, completion: @escaping @MainActor (GuardStatus?) -> Void) {
        if connection == nil {
            #if DEBUG
            let new = NSXPCConnection(machServiceName: GuardInfo.service + ".dev")
            #else
            let new = NSXPCConnection(machServiceName: GuardInfo.service, options: .privileged)
            #endif
            new.remoteObjectInterface = NSXPCInterface(with: GuardXPC.self)
            new.resume()
            connection = new
        }
        let proxy = connection?.remoteObjectProxyWithErrorHandler { @Sendable _ in
            Task { @MainActor in
                self.connection?.invalidate()
                self.connection = nil
                completion(nil)
            }
        } as? GuardXPC
        proxy?.report(healthy: healthy, lock: lock.flatMap { try? JSONEncoder().encode($0) }) { @Sendable data in
            let status = try? JSONDecoder().decode(GuardStatus.self, from: data)
            Task { @MainActor in completion(status) }
        }
    }
}
