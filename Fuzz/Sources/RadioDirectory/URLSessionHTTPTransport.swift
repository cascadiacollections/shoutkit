import Foundation

/// Stands in for the URLSession transport in `HTTPTransport.swift`, which sets
/// session options that Foundation on Linux does not have. The directory
/// clients name `shared` as a default argument; a fuzz target always passes
/// its own transport, so this one only refuses.
public actor URLSessionHTTPTransport: HTTPTransporting {
    public static let shared = URLSessionHTTPTransport()

    public init(session _: URLSession = .shared) {}

    public func send(_: URLRequest) async throws -> (Data, URLResponse) {
        throw HTTPTransportError.transport("no network in a fuzz build")
    }
}
