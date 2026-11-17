import Foundation

enum FieldConnection {
    static let openingBudget: Duration = .seconds(4)
    static let uncachedMapBudget: Duration = .seconds(8)
    static let roundLookupBudget: Duration = .seconds(1)

    /// Stop waiting even if a shared request is still running for another caller.
    static func within<Value: Sendable>(
        _ budget: Duration = openingBudget,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let (stream, result) = AsyncThrowingStream<Value, Error>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let request = Task {
            do {
                let value = try await operation()
                result.yield(value)
                result.finish()
            } catch {
                result.finish(throwing: error)
            }
        }
        let deadline = Task {
            do {
                try await Task.sleep(for: budget)
                result.finish(throwing: URLError(.timedOut))
            } catch {}
        }
        defer {
            request.cancel()
            deadline.cancel()
        }

        var iterator = stream.makeAsyncIterator()
        guard let value = try await iterator.next() else { throw CancellationError() }
        try Task.checkCancellation()
        return value
    }

    static func allowsCachedRound(after error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .timedOut, .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .dataNotAllowed:
            return true
        default:
            return false
        }
    }
}
