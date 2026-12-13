import Foundation
import RadioDirectory
import Synchronization

/// The thread libFuzzer calls the target on. It saves the failing input only
/// for a signal that arrives there.
let fuzzingThread = pthread_self()

/// Ends the run as a failure libFuzzer will record, from whichever thread
/// found it. Async targets run their checks on the concurrency pool, and a
/// signal raised there would end the process with nothing saved.
func failRun() -> Never {
    if pthread_equal(pthread_self(), fuzzingThread) != 0 {
        abort()
    }
    pthread_kill(fuzzingThread, SIGABRT)
    while true {
        pause()
    }
}

/// Fails the run when a property the code promises does not hold. libFuzzer
/// treats the abort as a crash and saves the input that caused it.
func require(_ condition: Bool, _ message: @autoclosure () -> String, line: UInt = #line, file: StaticString = #fileID) {
    guard condition == false else { return }
    FileHandle.standardError.write(Data("\nPROPERTY FAILED (\(file):\(line)): \(message())\n".utf8))
    failRun()
}

/// A string as a Swift literal, so control characters in a failure are legible.
func quoted(_ text: String?) -> String {
    text.map { String(reflecting: $0) } ?? "nil"
}

/// Runs async code to completion from libFuzzer's synchronous callback. The
/// code under test must not need the main actor, which is blocked meanwhile.
func blocking<T: Sendable>(_ operation: @escaping @Sendable () async -> T) -> T {
    let result = Mutex<T?>(nil)
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        let value = await operation()
        result.withLock { $0 = value }
        done.signal()
    }
    done.wait()
    return result.withLock { $0 }!
}

/// Answers every request with the same body, as a directory server sending
/// `body` would. Nothing reaches the network.
struct CannedTransport: HTTPTransporting {
    let body: Data
    var statusCode = 200
    var contentType = "application/json"

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url ?? URL(fileURLWithPath: "/")
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": contentType],
        ) else {
            throw HTTPTransportError.invalidResponse
        }
        return (body, response)
    }
}

/// One attempt and no backoff: a retry would only fuzz `Task.sleep`.
let singleAttempt = RetryPolicy(maximumRetries: 0, timeout: 1, baseDelay: 0)

/// A directory of this process's own for targets that read files, on a
/// memory-backed filesystem where there is one.
let scratchDirectory: URL = {
    let shared = URL(fileURLWithPath: "/dev/shm", isDirectory: true)
    let parent = FileManager.default.isWritableFile(atPath: shared.path)
        ? shared
        : FileManager.default.temporaryDirectory
    let directory = parent.appendingPathComponent("shoutkit-fuzz-\(getpid())", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    atexit { try? FileManager.default.removeItem(at: scratchDirectory) }
    return directory
}()

func isWebScheme(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased()
    return scheme == "http" || scheme == "https"
}

func hasHost(_ url: URL) -> Bool {
    url.host()?.isEmpty == false
}

/// Whether a URL is the one its own text reads as.
///
/// Not every URL is. Foundation rewrites some hosts on the way in
/// (`https://\u{A0}a` becomes `https:// a`, with a plain space) and then
/// refuses the text it produced. Everything the app does with a URL goes
/// through text sooner or later (a link, a file, a database column), so a
/// round-trip property can only be asked of a URL that passes this.
func readsBack(_ url: URL) -> Bool {
    URL(string: url.absoluteString) == url
}
