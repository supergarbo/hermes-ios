import Foundation
import Citadel
import NIOCore
import NIOSSH

// A live interactive PTY over the connection's SSH client. Bytes from the remote
// are handed to `onOutput`; call `send` to write keystrokes, `resize` on size
// change. Built on the withPTY primitive proven in the Phase 0 spike.
//
// Lifecycle: create with an already-connected SSHTransport, call `start`. The PTY
// runs until the remote shell exits or `stop` is called.
actor PTYSession {
    private let transport: SSHTransport
    private let connection: ConnectionProfile
    // Citadel's TTYStdinWriter is NIO-backed and thread-safe. It isn't Sendable, so
    // we hold it nonisolated(unsafe) and serialize writes through this actor.
    private nonisolated(unsafe) var writer: TTYStdinWriter?
    private var task: Task<Void, Never>?
    private var cols: Int
    private var rows: Int

    // Called on the main actor with each chunk of remote output.
    private let onOutput: @Sendable (ArraySlice<UInt8>) -> Void
    private let onClosed: @Sendable (Int32?) -> Void

    init(
        transport: SSHTransport,
        connection: ConnectionProfile,
        cols: Int = 80,
        rows: Int = 24,
        onOutput: @escaping @Sendable (ArraySlice<UInt8>) -> Void,
        onClosed: @escaping @Sendable (Int32?) -> Void
    ) {
        self.transport = transport
        self.connection = connection
        self.cols = cols
        self.rows = rows
        self.onOutput = onOutput
        self.onClosed = onClosed
    }

    func start(startupCommandLine: String?) async {
        guard task == nil else { return }
        let cols = self.cols, rows = self.rows
        let onOutput = self.onOutput
        let onClosed = self.onClosed
        // The login shell exports HERMES_HOME/PATH then execs an interactive shell,
        // matching the desktop bootstrap contract.
        let command = connection.remoteShellBootstrapCommand(startupCommandLine: startupCommandLine)
        let t = Task { [transport] in
            do {
                try await transport.runPTY(
                    command: command, cols: cols, rows: rows,
                    onReady: { writer in await self.setWriter(writer) },
                    onOutput: onOutput
                )
                onClosed(0)
            } catch {
                onClosed(nil)
            }
        }
        self.task = t
    }

    private func setWriter(_ writer: TTYStdinWriter) { self.writer = writer }

    func send(_ bytes: ArraySlice<UInt8>) async {
        guard let writer else { return }
        try? await Self.writeBytes(writer, ByteBuffer(bytes: bytes))
    }

    // Nonisolated write: the writer is passed as a parameter so it never crosses
    // actor isolation (Swift 6 sending rule).
    private nonisolated static func writeBytes(_ writer: TTYStdinWriter, _ buffer: ByteBuffer) async throws {
        try await writer.write(buffer)
    }

    func resize(cols: Int, rows: Int) async {
        self.cols = cols
        self.rows = rows
        // Citadel doesn't expose a window-change on the writer in this version;
        // size is set at PTY creation. A reconnect picks up the new size. Keeping
        // the stored values so a future restart uses them.
    }

    func stop() {
        task?.cancel()
        task = nil
        writer = nil
    }
}
