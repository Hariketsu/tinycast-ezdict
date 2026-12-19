import Foundation
import TinycastProtocol

/// Errors thrown by `IPCTransport` when the pipe closes or a host call is aborted.
enum IPCTransportError: Error, Sendable {
    case closed
}

/// Thread-safe `PipeFraming` transport for Tinycast extension IPC (`stdin` / `stdout`).
/// Replies are correlated directly on the reader thread so awaiting a host call inside
/// an event handler can never deadlock the incoming stream.
final class IPCTransport: @unchecked Sendable {
    let incoming: AsyncStream<ExtensionWire.ToExtension>

    private let inputHandle: FileHandle
    private let outputHandle: FileHandle
    private let continuation: AsyncStream<ExtensionWire.ToExtension>.Continuation

    private let writeLock = NSLock()
    private let stateLock = NSLock()
    private var revisionCounter = 0
    private var nextRequestID = 1
    private var pendingReplies: [Int: CheckedContinuation<ExtensionWire.Reply, Error>] = [:]
    private var isClosed = false
    private var readerThread: Thread?

    init(
        inputHandle: FileHandle = .standardInput,
        outputHandle: FileHandle = .standardOutput
    ) {
        self.inputHandle = inputHandle
        self.outputHandle = outputHandle
        var captured: AsyncStream<ExtensionWire.ToExtension>.Continuation!
        self.incoming = AsyncStream<ExtensionWire.ToExtension> { cont in
            captured = cont
        }
        self.continuation = captured
    }

    func startReading() {
        stateLock.lock()
        guard readerThread == nil, !isClosed else {
            stateLock.unlock()
            return
        }
        let thread = Thread { [weak self] in
            self?.readLoop()
        }
        thread.name = "com.ezdict.ipc-reader"
        readerThread = thread
        stateLock.unlock()
        thread.start()
    }

    @discardableResult
    func sendRender(ui: ExtensionUI, screenToken: UUID?) -> Int {
        let rev = nextRevision()
        let message = ExtensionWire.ToMainApp.render(
            ExtensionWire.Render(revision: rev, ui: ui, screenToken: screenToken)
        )
        try? send(message)
        return rev
    }

    func sendPreview(_ reply: ExtensionWire.PreviewReply) {
        try? send(.preview(reply))
    }

    func sendFormSubmission(_ submission: ExtensionWire.FormSubmission) {
        try? send(.formSubmission(submission))
    }

    func sendActionFailure(screenToken: UUID?) {
        try? send(.actionFailure(screenToken: screenToken))
    }

    func sendFinish(hud: String? = nil) {
        try? send(.finish(ExtensionWire.Finish(hud: hud)))
    }

    func send(_ message: ExtensionWire.ToMainApp) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        if isTransportClosed() {
            throw IPCTransportError.closed
        }
        try PipeFraming.write(
            message,
            to: outputHandle,
            maximum: ExtensionWire.maximumFrameBytes
        )
    }

    func request(_ call: ExtensionWire.HostCall) async throws -> ExtensionWire.Reply {
        let requestID = allocateRequestID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                stateLock.lock()
                if isClosed {
                    stateLock.unlock()
                    cont.resume(throwing: IPCTransportError.closed)
                    return
                }
                pendingReplies[requestID] = cont
                stateLock.unlock()

                do {
                    try send(.request(ExtensionWire.Request(id: requestID, call: call)))
                } catch {
                    stateLock.lock()
                    let removed = pendingReplies.removeValue(forKey: requestID)
                    stateLock.unlock()
                    removed?.resume(throwing: error)
                }
            }
        } onCancel: { [weak self] in
            self?.cancelRequest(id: requestID, error: CancellationError())
        }
    }

    func close() {
        let waiters: [CheckedContinuation<ExtensionWire.Reply, Error>]
        stateLock.lock()
        if isClosed {
            stateLock.unlock()
            return
        }
        isClosed = true
        waiters = Array(pendingReplies.values)
        pendingReplies.removeAll()
        stateLock.unlock()

        for waiter in waiters {
            waiter.resume(throwing: IPCTransportError.closed)
        }
        continuation.finish()
    }

    // MARK: - Private

    private func readLoop() {
        defer { close() }
        while !isTransportClosed() {
            let message: ExtensionWire.ToExtension?
            do {
                message = try PipeFraming.read(
                    ExtensionWire.ToExtension.self,
                    from: inputHandle,
                    maximum: ExtensionWire.maximumFrameBytes
                )
            } catch {
                break
            }
            guard let message else {
                // Clean EOF on stdin.
                break
            }
            if case .reply(let reply) = message {
                resolveReply(reply)
                continue
            }
            continuation.yield(message)
            if case .stop = message {
                break
            }
        }
    }

    private func resolveReply(_ reply: ExtensionWire.Reply) {
        stateLock.lock()
        let waiter = pendingReplies.removeValue(forKey: reply.id)
        stateLock.unlock()
        waiter?.resume(returning: reply)
    }

    private func cancelRequest(id: Int, error: Error) {
        stateLock.lock()
        let waiter = pendingReplies.removeValue(forKey: id)
        stateLock.unlock()
        waiter?.resume(throwing: error)
    }

    private func nextRevision() -> Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        revisionCounter += 1
        return revisionCounter
    }

    private func allocateRequestID() -> Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        let id = nextRequestID
        nextRequestID += 1
        return id
    }

    private func isTransportClosed() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return isClosed
    }
}
