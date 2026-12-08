import Foundation
import SerenityCore

final class GuardClient {
    typealias Completion = @MainActor (GuardStatus?) -> Void
    private var connection: NSXPCConnection?

    func report(unreadable: [String], lock: GuardLock?, completion: @escaping Completion) {
        proxy(completion)?.report(unreadable: unreadable, lock: lock.flatMap { try? JSONEncoder().encode($0) }, reply: reply(completion))
    }

    func takeBreak(seconds: Double, completion: @escaping Completion) {
        proxy(completion)?.takeBreak(seconds: seconds, reply: reply(completion))
    }

    func endBreak(completion: @escaping Completion) {
        proxy(completion)?.endBreak(reply: reply(completion))
    }

    private func reply(_ completion: @escaping Completion) -> @Sendable (Data) -> Void {
        { data in
            let status = try? JSONDecoder().decode(GuardStatus.self, from: data)
            Task { @MainActor in completion(status) }
        }
    }

    private func proxy(_ completion: @escaping Completion) -> GuardXPC? {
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
        return connection?.remoteObjectProxyWithErrorHandler { @Sendable _ in
            Task { @MainActor in
                self.connection?.invalidate()
                self.connection = nil
                completion(nil)
            }
        } as? GuardXPC
    }
}
