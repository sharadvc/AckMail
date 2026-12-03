import Foundation

final class OAuthRefreshGate: @unchecked Sendable {
    private final class Flight {
        private let condition = NSCondition()
        private var result: Result<String, Error>?

        func wait() throws -> String {
            condition.lock()
            defer { condition.unlock() }
            while true {
                if let result { return try result.get() }
                condition.wait()
            }
        }

        func finish(_ result: Result<String, Error>) {
            condition.lock()
            self.result = result
            condition.broadcast()
            condition.unlock()
        }
    }

    private let lock = NSLock()
    private var flights: [UUID: Flight] = [:]

    func run(account: UUID, refresh: () throws -> String) throws -> String {
        lock.lock()
        if let current = flights[account] {
            lock.unlock()
            return try current.wait()
        }
        let flight = Flight()
        flights[account] = flight
        lock.unlock()

        let result = Result { try refresh() }
        lock.lock()
        flight.finish(result)
        flights.removeValue(forKey: account)
        lock.unlock()
        return try result.get()
    }
}
