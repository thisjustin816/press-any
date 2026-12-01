import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol ArtworkHTTPClient: Sendable {
    func image(at url: URL, maximumBytes: Int64) async throws -> (data: Data, sourceURL: URL)?
}

public enum ArtworkDownloadError: Error, Equatable, LocalizedError {
    case httpStatus(Int)
    case serviceUnavailable
    case invalidImage
    case tooLarge
    case unexpectedResponse

    public var isServiceUnavailable: Bool {
        switch self {
        case .httpStatus, .serviceUnavailable: true
        default: false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .httpStatus: "The artwork service is unavailable. Try again later."
        case .serviceUnavailable: "Could not reach the artwork service. Try again later."
        case .invalidImage: "The artwork service returned an unreadable image."
        case .tooLarge: "The artwork service returned an image that is too large."
        case .unexpectedResponse: "The artwork service returned an unexpected response."
        }
    }
}

public struct URLSessionArtworkHTTPClient: ArtworkHTTPClient {
    private let configuration: @Sendable () -> URLSessionConfiguration

    public init(configuration: @escaping @Sendable () -> URLSessionConfiguration = { .ephemeral }) {
        self.configuration = configuration
    }

    public func image(at url: URL, maximumBytes: Int64) async throws -> (data: Data, sourceURL: URL)? {
        switch try await download(at: url, maximumBytes: maximumBytes) {
        case .image(let data): return (data, url)
        case .alias(let filename):
            // Libretro shares some covers with relative Git symlinks. Resolve one sibling PNG.
            let target = url.deletingLastPathComponent().appendingPathComponent(filename)
            guard case .image(let data)? = try await download(at: target, maximumBytes: maximumBytes) else {
                throw ArtworkDownloadError.invalidImage
            }
            return (data, target)
        case nil: return nil
        }
    }

    private func download(at url: URL, maximumBytes: Int64) async throws -> ArtworkResponse? {
        guard url.scheme == "https" else { throw ArtworkDownloadError.unexpectedResponse }
        guard maximumBytes > 0 else { throw ArtworkDownloadError.tooLarge }
        let config = configuration()
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        let isLibretroRepository = url.host == "raw.githubusercontent.com" && url.path.hasPrefix("/libretro-thumbnails/")
            && url.deletingLastPathComponent().lastPathComponent == "Named_Boxarts"
        let transfer = ArtworkTransfer(configuration: config, maximumBytes: maximumBytes,
            acceptsRepositoryPlainText: isLibretroRepository)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { transfer.start(url: url, continuation: $0) }
        } onCancel: {
            transfer.cancel()
        }
    }
}

private enum ArtworkResponse: Sendable {
    case image(Data)
    case alias(String)
}

extension Data {
    var hasPNGSignature: Bool { starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) }
}

/// URLSession delegates arrive on their own queue; cancellation can arrive on any executor.
/// The lock protects both the bounded buffer and the continuation's single completion.
private final class ArtworkTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let configuration: URLSessionConfiguration
    private let maximumBytes: Int64
    private let acceptsRepositoryPlainText: Bool
    private let lock = NSLock()
    private var continuation: CheckedContinuation<ArtworkResponse?, any Error>?
    private var session: URLSession?
    private var data = Data()
    private var responseType: String?
    private var canceled = false

    init(configuration: URLSessionConfiguration, maximumBytes: Int64, acceptsRepositoryPlainText: Bool) {
        self.configuration = configuration
        self.maximumBytes = maximumBytes
        self.acceptsRepositoryPlainText = acceptsRepositoryPlainText
    }

    func start(url: URL, continuation: CheckedContinuation<ArtworkResponse?, any Error>) {
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: url)
        let canceled = lock.withLock {
            self.continuation = continuation
            self.session = session
            return self.canceled
        }
        if canceled { finish(.failure(CancellationError())) }
        else { task.resume() }
    }

    func cancel() {
        lock.withLock { canceled = true }
        finish(.failure(CancellationError()))
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let response = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            finish(.failure(ArtworkDownloadError.unexpectedResponse))
            return
        }
        if response.statusCode == 404 {
            completionHandler(.cancel)
            finish(.success(nil))
            return
        }
        // Foundation can infer a MIME type from the body. Apply the host policy to the header.
        let declaredType = response.value(forHTTPHeaderField: "Content-Type")
        let type = declaredType?.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let acceptsType = type == "image/png" || (acceptsRepositoryPlainText && type == "text/plain")
        let error: ArtworkDownloadError?
        if response.statusCode != 200 { error = .httpStatus(response.statusCode) }
        else if type != nil && !acceptsType { error = .invalidImage }
        else if response.expectedContentLength > maximumBytes { error = .tooLarge }
        else { error = nil }
        if let error {
            completionHandler(.cancel)
            finish(.failure(error))
        } else {
            // A proxy-backed session can report CONNECT headers before the image response.
            // A response without a content type cannot authorize body bytes.
            lock.withLock { responseType = type }
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        let error = lock.withLock { () -> ArtworkDownloadError? in
            guard continuation != nil else { return nil }
            guard responseType != nil else { return .invalidImage }
            guard Int64(chunk.count) <= maximumBytes - Int64(data.count) else { return .tooLarge }
            data.append(chunk)
            return nil
        }
        if let error { finish(.failure(error)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error { finish(.failure(error)) }
        else {
            let result = lock.withLock { () -> Result<ArtworkResponse?, any Error> in
                if responseType == "image/png" || (responseType == "text/plain" && data.hasPNGSignature) {
                    return .success(.image(data))
                }
                if responseType == "text/plain", data.count <= 255, let filename = String(data: data, encoding: .utf8),
                   filename.hasSuffix(".png"), filename.rangeOfCharacter(from: .controlCharacters) == nil,
                   !filename.contains("/"), !filename.contains("\\") {
                    return .success(.alias(filename))
                }
                return .failure(ArtworkDownloadError.invalidImage)
            }
            finish(result)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
        finish(.failure(ArtworkDownloadError.unexpectedResponse))
    }

    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) {
        lock.withLock { self.session = nil }
    }

    private func finish(_ result: Result<ArtworkResponse?, any Error>) {
        let pending = lock.withLock { () -> (CheckedContinuation<ArtworkResponse?, any Error>, URLSession?)? in
            guard let continuation else { return nil }
            let session = self.session
            self.continuation = nil
            data = Data()
            return (continuation, session)
        }
        guard let (continuation, session) = pending else { return }
        session?.invalidateAndCancel()
        continuation.resume(with: result)
    }
}
