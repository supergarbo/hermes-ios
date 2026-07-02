import Foundation
import Citadel
import NIOCore
import NIOSSH
import Crypto

struct SSHCommandResult: Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int32
}

enum SSHTransportError: LocalizedError, Equatable {
    case invalidConnection(String)
    case authFailure(String)
    case launchFailure(String)
    case remoteFailure(String)
    case invalidResponse(String)
    case hostKeyMismatch(String)
    case notConnected

    var errorDescription: String? {
        switch self {
        case .invalidConnection(let m), .authFailure(let m), .launchFailure(let m),
             .remoteFailure(let m), .invalidResponse(let m), .hostKeyMismatch(let m):
            return m
        case .notConnected:
            return "Not connected to the Hermes host."
        }
    }
}

// The iOS transport. Where the desktop app spawned `/usr/bin/ssh` per call and
// relied on ControlMaster multiplexing, iOS holds ONE persistent Citadel client
// per connection and opens exec/PTY channels on it. The remote command wrappers
// (from ConnectionProfile) and the JSON contract are identical to desktop, so
// every RemotePythonScript-based service works unchanged above this layer.
//
// Exec model: instead of piping the script to `python3 -` over stdin (which needs
// a stdin half-close many SSH client libs don't expose), we base64-embed the
// script and run `python3 -c "exec(b64decode(...))"`. Proven in the Phase 0 spike.
actor SSHTransport {
    private let connection: ConnectionProfile
    private let credential: SSHCredential
    private let hostKeyStore: HostKeyStore
    // Citadel's SSHClient is internally thread-safe (NIO event loop). We serialize
    // access through this actor, so treat it as nonisolated(unsafe) to satisfy
    // Swift 6's sending checks when handing it to its own async methods.
    private nonisolated(unsafe) var client: SSHClient?
    // In-flight handshake. Concurrent connect() callers await this single task
    // instead of each opening their own SSHClient (actor reentrancy guard).
    private var connectTask: Task<Void, Error>?

    init(connection: ConnectionProfile, credential: SSHCredential, hostKeyStore: HostKeyStore) {
        self.connection = connection
        self.credential = credential
        self.hostKeyStore = hostKeyStore
    }

    // MARK: Connection lifecycle

    func connect() async throws {
        if client != nil { return }
        if let connectTask {
            // A handshake is already running; await its result rather than racing.
            try await connectTask.value
            return
        }
        let task = Task { try await performConnect() }
        connectTask = task
        defer { connectTask = nil }
        try await task.value
    }

    private func performConnect() async throws {
        if client != nil { return }
        guard let host = connection.trimmedHost else {
            throw SSHTransportError.invalidConnection("The SSH host is empty.")
        }
        if let validationError = connection.validationError {
            throw SSHTransportError.invalidConnection(validationError)
        }
        let port = connection.resolvedPort ?? 22
        let user = connection.trimmedUser ?? ""

        let auth: SSHAuthenticationMethod
        do {
            auth = try credential.authenticationMethod(user: user)
        } catch {
            throw SSHTransportError.authFailure("Could not load credentials: \(error.localizedDescription)")
        }

        let validator = TOFUHostKeyValidator(
            host: host, port: port, store: hostKeyStore
        )

        do {
            client = try await SSHClient.connect(
                host: host,
                port: port,
                authenticationMethod: auth,
                hostKeyValidator: .custom(validator),
                reconnect: .never
            )
        } catch {
            throw Self.mapConnectError(error, host: host)
        }
    }

    func disconnect() async {
        if let client { try? await client.close() }
        client = nil
    }

    var isConnected: Bool { client != nil }

    // Ensures a live connection exists. The client itself is read via the
    // nonisolated(unsafe) property at the call site so it never crosses isolation.
    private func ensureConnected() async throws {
        if client == nil { try await connect() }
        if client == nil { throw SSHTransportError.notConnected }
    }

    // MARK: Exec + JSON RPC

    // Desktop-compatible overload. The desktop services call
    // `executeJSON(on: connection, pythonScript:, responseType:)`. Our connection
    // is bound at init, so the passed profile is accepted for source-compatibility
    // and ignored (it always equals our connection in practice).
    func executeJSON<Response: Decodable>(
        on _: ConnectionProfile,
        pythonScript: String,
        responseType: Response.Type
    ) async throws -> Response {
        try await executeJSON(pythonScript: pythonScript, responseType: responseType)
    }

    // Run a python RPC script under the Hermes shell wrapper, decode JSON.
    func executeJSON<Response: Decodable>(
        pythonScript: String,
        responseType: Response.Type
    ) async throws -> Response {
        let result = try await runPython(pythonScript)
        try validateSuccessfulExit(result)
        guard let data = result.stdout.data(using: .utf8) else {
            throw SSHTransportError.invalidResponse("Remote output was not valid UTF-8.")
        }
        do {
            // Shared ISO-8601-aware decoder so any Date-bearing response decodes
            // correctly rather than under the default .deferredToDate (review L1).
            return try JSONDecoder.hermesDecoder().decode(Response.self, from: data)
        } catch {
            throw SSHTransportError.invalidResponse(
                Self.formattedInvalidJSON(stdout: result.stdout, stderr: result.stderr, decodingError: error)
            )
        }
    }

    // Run a raw remote command line (already a full shell command).
    func execute(remoteCommand: String) async throws -> SSHCommandResult {
        try await ensureConnected()
        guard let client else { throw SSHTransportError.notConnected }
        return try await Self.runExec(on: client, remoteCommand: remoteCommand)
    }

    // MARK: Interactive PTY (terminal)

    // Opens an interactive PTY, runs `command`, and streams output to `onOutput`.
    // `onReady` hands back the stdin writer once the channel is up. Returns when
    // the remote shell exits. Used by PTYSession for the Terminal screen.
    func runPTY(
        command: String,
        cols: Int,
        rows: Int,
        onReady: @escaping @Sendable (TTYStdinWriter) async -> Void,
        onOutput: @escaping @Sendable (ArraySlice<UInt8>) -> Void
    ) async throws {
        try await ensureConnected()
        guard let client else { throw SSHTransportError.notConnected }
        try await Self.runPTY(on: client, command: command, cols: cols, rows: rows, onReady: onReady, onOutput: onOutput)
    }

    private nonisolated static func runPTY(
        on client: SSHClient,
        command: String,
        cols: Int,
        rows: Int,
        onReady: @escaping @Sendable (TTYStdinWriter) async -> Void,
        onOutput: @escaping @Sendable (ArraySlice<UInt8>) -> Void
    ) async throws {
        let request = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: true, term: "xterm-256color",
            terminalCharacterWidth: cols, terminalRowHeight: rows,
            terminalPixelWidth: 0, terminalPixelHeight: 0,
            terminalModes: .init([:])
        )
        try await client.withPTY(request) { inbound, outbound in
            await onReady(outbound)
            // Kick the interactive shell off with the bootstrap command line.
            try await outbound.write(ByteBuffer(string: command + "\n"))
            for try await chunk in inbound {
                switch chunk {
                case .stdout(let b), .stderr(let b):
                    onOutput(ArraySlice(b.readableBytesView))
                }
            }
        }
    }

    // Desktop-compatible overload. Desktop piped `standardInput` to `python3 -`;
    // iOS can't half-close stdin over the SSH channel, so when stdin is present we
    // detect the `python3 -` sentinel and rewrite it to a base64 exec of that input
    // (the Phase 0 approach). Commands without stdin run unchanged. `allocateTTY`
    // is irrelevant for RPC exec and accepted for source-compatibility.
    func execute(
        on _: ConnectionProfile,
        remoteCommand: String,
        standardInput: Data? = nil,
        allocateTTY: Bool = false
    ) async throws -> SSHCommandResult {
        guard let stdin = standardInput, !stdin.isEmpty else {
            return try await execute(remoteCommand: remoteCommand)
        }
        // Desktop passes remoteServiceCommand("python3 -") + the script on stdin. iOS
        // can't half-close stdin over the channel, so rebuild the inline base64-exec
        // form and wrap it through remoteServiceCommand — the SAME correctly-nested
        // escaping path runPython/executeJSON use. (The old naive replace of the
        // "python3 -" substring injected raw double quotes into an already-escaped
        // sh -c string, which broke quoting → `base64: ... unexpected EOF`.)
        let b64 = stdin.base64EncodedString()
        let inlinePython = "python3 -c \"import base64; exec(base64.b64decode('\(b64)').decode('utf-8'))\""
        let wrapped = connection.remoteServiceCommand(inlinePython)
        return try await execute(remoteCommand: wrapped)
    }

    // Desktop-compatible exit validation used directly by a couple of services.
    nonisolated func validateSuccessfulExit(_ result: SSHCommandResult, for connection: ConnectionProfile? = nil) throws {
        guard result.exitCode == 0 else {
            throw SSHTransportError.remoteFailure(
                Self.formattedRemoteFailure(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode, host: connection?.trimmedHost)
            )
        }
        if let structured = Self.structuredRemoteError(in: result.stdout) {
            throw SSHTransportError.remoteFailure(structured)
        }
    }

    // Performed in a nonisolated context: the client is passed as a parameter so
    // it never crosses actor isolation, satisfying Swift 6 sending rules. Citadel's
    // client is internally thread-safe; the actor still serializes call ordering.
    private nonisolated static func runExec(on client: SSHClient, remoteCommand: String) async throws -> SSHCommandResult {
        // Use Citadel's executeCommandStream directly and merge stdout+stderr
        // ourselves. We tolerate the benign post-command channel-close throws
        // (inputClosed/alreadyClosed/eof) once output has been drained — Citadel
        // surfaces those on some servers even on a clean exit (Phase 0 note). A
        // genuine CommandFailed still yields the real exit code.
        let buffer = OutputBuffer()
        var exitCode: Int32 = 0
        var streamCompleted = false
        do {
            let stream = try await client.executeCommandStream(remoteCommand, inShell: false)
            for try await chunk in stream {
                switch chunk {
                case .stdout(let b): buffer.appendStdout(Data(b.readableBytesView))
                case .stderr(let b): buffer.appendStderr(Data(b.readableBytesView))
                }
            }
            // Ran to the end of the stream with no throw: a clean exit-0.
            streamCompleted = true
        } catch let failure as SSHClient.CommandFailed {
            // Citadel got a real exit-status frame: authoritative, even non-zero.
            exitCode = Int32(failure.exitCode)
            streamCompleted = true
        } catch let error where Self.isBenignCloseError(error) {
            // Citadel raises a typed channel-close (inputClosed/eof/...) AFTER the
            // remote already streamed its output on some servers even on a clean
            // exit (Phase 0 note). Tolerate ONLY when we actually captured output;
            // a close with an empty buffer is indistinguishable from a truncated
            // response and must fail rather than be parsed as an empty success.
            guard !buffer.isEmpty else { throw mapExecError(error) }
            streamCompleted = true
        }
        // Defence in depth: never hand back a silent exit-0 for a stream that
        // neither completed nor produced a tolerated close. (Unreachable given the
        // catches above, but guards against a future refactor masking a failure.)
        guard streamCompleted else {
            throw SSHTransportError.remoteFailure("The SSH command channel closed before the remote reported an exit status.")
        }
        return buffer.result(exitCode: exitCode)
    }

    // Channel-close conditions Citadel/NIO raise AFTER a command completes that are
    // not real failures (the remote already sent its output + exit-status). This is
    // an allowlist of KNOWN typed close cases only — no broad string matching, so a
    // genuine transport error can't be mistaken for a benign close (review F-1).
    private nonisolated static func isBenignCloseError(_ error: Error) -> Bool {
        if let ce = error as? ChannelError {
            return ce == .inputClosed || ce == .alreadyClosed || ce == .outputClosed || ce == .eof || ce == .ioOnClosedChannel
        }
        return false
    }

    private func runPython(_ script: String) async throws -> SSHCommandResult {
        let b64 = Data(script.utf8).base64EncodedString()
        let inner = "python3 -c \"import base64; exec(base64.b64decode('\(b64)').decode('utf-8'))\""
        let wrapped = connection.remoteServiceCommand(inner)
        return try await execute(remoteCommand: wrapped)
    }

    // MARK: Exit validation + error shaping (ported from desktop)

    private func validateSuccessfulExit(_ result: SSHCommandResult) throws {
        try validateSuccessfulExit(result, for: connection)
    }

    nonisolated static func mapConnectError(_ error: Error, host: String) -> SSHTransportError {
        let lowered = "\(error)".lowercased()
        if lowered.contains("authentication") || lowered.contains("allauthentication") {
            return .authFailure("SSH authentication failed. Verify the key/password and user for this host.")
        }
        if lowered.contains("no route to host") || lowered.contains("network is unreachable") {
            return .remoteFailure("The host is unreachable. Check the address, VPN, or Wi‑Fi. If it's on your local network, allow Hermes in Settings > Privacy > Local Network.")
        }
        if lowered.contains("connection refused") {
            return .remoteFailure("The SSH server refused the connection. Confirm SSH is enabled and reachable on \(host).")
        }
        if lowered.contains("timed out") || lowered.contains("timeout") {
            return .remoteFailure("The SSH connection timed out. Check that \(host) is reachable.")
        }
        if lowered.contains("host key") || lowered.contains("hostkey") {
            return .hostKeyMismatch("The host key for \(host) changed or was rejected. Review the host key before retrying.")
        }
        return .launchFailure("SSH connection failed: \(error.localizedDescription)")
    }

    nonisolated static func mapExecError(_ error: Error) -> SSHTransportError {
        .remoteFailure("Remote command failed: \(error.localizedDescription)")
    }

    nonisolated static func formattedRemoteFailure(stdout: String, stderr: String, exitCode: Int32, host: String?) -> String {
        if let s = structuredRemoteError(in: stdout) { return s }
        if let s = structuredRemoteError(in: stderr) { return s }
        let raw = [stderr, stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty }) ?? ""
        let lowered = raw.lowercased()
        if lowered.contains("permission denied") {
            return "SSH authentication failed. Verify the key, and user for this host."
        }
        if lowered.contains("python3: command not found") || lowered.contains("python3: not found") || lowered.contains("no such file or directory") && lowered.contains("python3") {
            return "SSH succeeded, but python3 is not available in the remote shell PATH. Hermes requires python3 for discovery, files, sessions, cron, and skills."
        }
        if !raw.isEmpty { return raw }
        return "Remote command failed with exit code \(exitCode)."
    }

    nonisolated static func formattedInvalidJSON(stdout: String, stderr: String, decodingError: Error) -> String {
        let outTrim = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let errTrim = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = outTrim.first, first != "{" , first != "[" {
            let guidance = "Remote command returned non-JSON output. This usually means a shell startup file printed text during a non-interactive command. Keep startup files quiet for non-interactive sessions and retry."
            let preview = outTrim.count > 240 ? String(outTrim.prefix(240)) + "..." : outTrim
            return preview.isEmpty ? guidance : "\(guidance)\n\nPreview:\n\(preview)"
        }
        var message = "Failed to decode remote JSON: \(decodingError.localizedDescription)"
        if !outTrim.isEmpty { message += "\n\n\(outTrim)" }
        else if !errTrim.isEmpty { message += "\n\nstderr:\n\(errTrim)" }
        return message
    }

    nonisolated static func structuredRemoteError(in output: String) -> String? {
        guard let data = output.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RemoteErrorPayload.self, from: data),
              let error = payload.trimmedError else {
            return nil
        }
        return error
    }
}

// Small thread-safe accumulator for exec output collected inside a nonisolated
// streaming closure.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var stdout = Data()
    private var stderr = Data()

    func appendStdout(_ d: Data) { lock.lock(); stdout.append(d); lock.unlock() }
    func appendStderr(_ d: Data) { lock.lock(); stderr.append(d); lock.unlock() }
    var isEmpty: Bool { lock.lock(); defer { lock.unlock() }; return stdout.isEmpty && stderr.isEmpty }
    func result(exitCode: Int32) -> SSHCommandResult {
        lock.lock(); defer { lock.unlock() }
        return SSHCommandResult(
            stdout: String(decoding: stdout, as: UTF8.self),
            stderr: String(decoding: stderr, as: UTF8.self),
            exitCode: exitCode
        )
    }
}

private struct RemoteErrorPayload: Decodable {
    let error: String?
    var trimmedError: String? {
        guard let error else { return nil }
        let t = error.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
