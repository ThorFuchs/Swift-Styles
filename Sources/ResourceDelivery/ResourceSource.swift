// SPDX-License-Identifier: Apache-2.0
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where a host gets a pack's files from. The store checks size and digest of whatever it returns,
/// so a source needs no trust of its own.
public protocol ResourceSource: Sendable {
    /// The bytes of `file`. A source stops as soon as more than `file.bytes` arrive.
    func data(for file: ResourceFile) async throws -> Data
}

public enum ResourceSourceError: Error, Equatable, Sendable {
    /// Only `https` addresses are accepted, plus plain `http` to this machine for tests.
    case insecureAddress
    /// The server has no such file.
    case notFound(String)
    case status(Int, String)
    /// The server sent more bytes than the index announces.
    case tooLarge(String)
    /// No answer: offline, unreachable or interrupted.
    case unreachable(String)
}

/// Files at fixed addresses: `<base>/files/<sha256>/<file name>`.
///
/// An address never changes its content. Requests carry no cookies and no identifiers, and redirects
/// are not followed. The server still sees the network address, so hosts load only when a person asks.
public struct HTTPResourceSource: ResourceSource {
    public let base: URL
    private let timeout: TimeInterval

    public init(base: URL, timeout: TimeInterval = 60) throws(ResourceSourceError) {
        let host = base.host?.lowercased() ?? ""
        let isLocal = ["127.0.0.1", "localhost", "::1"].contains(host)
        guard !host.isEmpty, base.scheme == "https" || (base.scheme == "http" && isLocal),
              base.user == nil, base.query == nil, base.fragment == nil
        else { throw .insecureAddress }
        self.base = base
        self.timeout = timeout
    }

    /// The address of a file. Also usable in a web page that its author serves deliberately.
    public func url(for file: ResourceFile) -> URL {
        let name = file.path.split(separator: "/").last.map(String.init) ?? file.path
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let escaped = name.addingPercentEncoding(withAllowedCharacters: allowed)!
        let prefix = base.absoluteString.hasSuffix("/") ? base.absoluteString : base.absoluteString + "/"
        return URL(string: "\(prefix)files/\(file.sha256)/\(escaped)")!
    }

    public func data(for file: ResourceFile) async throws -> Data {
        try await BoundedTransfer.data(from: url(for: file), maximum: file.bytes, path: file.path, timeout: timeout)
    }
}

/// One request. Collects the response in memory and cancels it once it exceeds the announced size.
/// Uses the delegate API because the streaming one isn't available in Foundation on Linux.
private final class BoundedTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let maximum: Int
    private let path: String
    private var received = Data()
    private var failure: ResourceSourceError?
    private var continuation: CheckedContinuation<Data, any Error>?

    private init(maximum: Int, path: String) {
        self.maximum = maximum
        self.path = path
    }

    static func data(from url: URL, maximum: Int, path: String, timeout: TimeInterval) async throws -> Data {
        try Task.checkCancellation()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        let transfer = BoundedTransfer(maximum: maximum, path: path)
        let session = URLSession(configuration: configuration, delegate: transfer, delegateQueue: nil)
        // The session keeps its delegate until it is invalidated.
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                transfer.lock.withLock { transfer.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            lock.withLock { failure = status == 404 ? .notFound(path) : .status(status, path) }
            return completionHandler(.cancel)
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let exceeded = lock.withLock { () -> Bool in
            guard failure == nil else { return false }
            guard received.count + data.count <= maximum else {
                failure = .tooLarge(path)
                return true
            }
            received.append(data)
            return false
        }
        if exceeded { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (waiting, result): (CheckedContinuation<Data, any Error>?, Result<Data, any Error>) = lock.withLock {
            defer { continuation = nil }
            if let failure { return (continuation, .failure(failure)) }
            guard let error else { return (continuation, .success(received)) }
            let cancelled = (error as? URLError)?.code == .cancelled
            return (continuation, .failure(cancelled ? CancellationError() : ResourceSourceError.unreachable(path)))
        }
        waiting?.resume(with: result)
    }
}
