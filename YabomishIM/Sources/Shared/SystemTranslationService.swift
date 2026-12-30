import Foundation

#if canImport(Translation)
import Translation
#endif

/// Thin async wrapper around Apple's on-device Translation framework.
/// Kept in Shared so the headless test runner and a standalone harness can
/// verify the real framework call without booting the IMK controller.
enum SystemTranslationService {
    static var isAvailable: Bool {
        #if canImport(Translation)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    /// Translate `text` from `source` to `target` using an already-installed
    /// language pack. Never downloads packs. Returns a user-presentable
    /// `TranslationError` on failure.
    static func translate(text: String,
                          source: String,
                          target: String,
                          timeout: Double = TranslationSupport.timeoutSeconds,
                          onProgress: (@Sendable (Int, Int) -> Void)? = nil) async -> Result<String, TranslationError> {
        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            return await translateInstalled(text: text, source: source, target: target,
                                             timeout: timeout, onProgress: onProgress)
        }
        #endif
        return .failure(.runtimeUnavailable)
    }

    #if canImport(Translation)
    @available(macOS 26.0, *)
    private static func translateInstalled(text: String,
                                           source: String,
                                           target: String,
                                           timeout: Double,
                                           onProgress: (@Sendable (Int, Int) -> Void)?) async -> Result<String, TranslationError> {
        let src = Locale.Language(identifier: source)
        let tgt = Locale.Language(identifier: target)
        let status = await LanguageAvailability().status(from: src, to: tgt)
        switch status {
        case .unsupported:
            return .failure(.unsupportedPair(from: source, to: target))
        case .supported:
            return .failure(.notInstalled(from: source, to: target))
        case .installed:
            break
        @unknown default:
            return .failure(.failed("未知的語言可用性狀態"))
        }

        let session = TranslationSession(installedSource: src, target: tgt)
        guard await session.isReady else {
            return .failure(.notInstalled(from: source, to: target))
        }
        let box = TranslationSessionBox(session)
        let chunks = TranslationSupport.splitIntoChunks(text)
        let boundedTimeout = min(max(timeout, 0.1), 3_600)
        let timeoutNanos = UInt64(boundedTimeout * 1_000_000_000)
        let gate = TranslationRaceGate()
        let race: TranslationRace = await withCheckedContinuation { continuation in
            gate.install(continuation)
            let worker = Task {
                var pieces: [String] = []
                for (index, chunk) in chunks.enumerated() {
                    if Task.isCancelled { return }
                    if !TranslationSupport.validateTranslatableText(chunk) {
                        pieces.append(chunk)
                        onProgress?(index + 1, chunks.count)
                        continue
                    }
                    do {
                        let response = try await box.session.translate(chunk)
                        guard !Task.isCancelled else { return }
                        guard !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            gate.finish(.failure(.emptyResult))
                            return
                        }
                        pieces.append(response.targetText)
                        onProgress?(index + 1, chunks.count)
                    } catch {
                        guard !Task.isCancelled else { return }
                        gate.finish(.failure(.failed(error.localizedDescription)))
                        return
                    }
                }
                gate.finish(.success(pieces.joined()))
            }
            let timer = Task {
                do {
                    try await Task.sleep(nanoseconds: timeoutNanos)
                } catch {
                    return
                }
                if gate.finish(.timeout) {
                    box.session.cancel()
                }
            }
            gate.setTasks(worker: worker, timer: timer)
        }

        switch race {
        case .success(let translated):
            guard !translated.isEmpty else { return .failure(.emptyResult) }
            return .success(translated)
        case .timeout:
            return .failure(.timeout(seconds: Int(boundedTimeout.rounded(.up))))
        case .failure(let error):
            return .failure(error)
        }
    }
    #endif
}

#if canImport(Translation)
/// Lets us pass TranslationSession across structured-concurrency closures; the
/// session itself serializes its own work and has an explicit cancel().
@available(macOS 26.0, *)
private final class TranslationSessionBox: @unchecked Sendable {
    let session: TranslationSession
    init(_ session: TranslationSession) { self.session = session }
}

/// Continuation gate so a timeout can return without waiting for an
/// uncooperative `TranslationSession.translate` task to finish.
@available(macOS 26.0, *)
private final class TranslationRaceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<TranslationRace, Never>?
    private var finished = false
    private var workerTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?

    func install(_ continuation: CheckedContinuation<TranslationRace, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func setTasks(worker: Task<Void, Never>, timer: Task<Void, Never>) {
        lock.lock()
        let done = finished
        if !done {
            workerTask = worker
            timerTask = timer
        }
        lock.unlock()
        if done {
            worker.cancel()
            timer.cancel()
        }
    }

    @discardableResult
    func finish(_ result: TranslationRace) -> Bool {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return false
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        let worker = workerTask
        let timer = timerTask
        workerTask = nil
        timerTask = nil
        lock.unlock()
        worker?.cancel()
        timer?.cancel()
        continuation?.resume(returning: result)
        return true
    }
}

@available(macOS 26.0, *)
private enum TranslationRace: Sendable {
    case success(String)
    case failure(TranslationError)
    case timeout
}
#endif
