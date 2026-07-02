import SwiftUI
import SwiftTerm

// Bridges SwiftTerm's iOS TerminalView to a Citadel PTYSession. Remote bytes are
// fed into the terminal; keystrokes from the terminal are written back over the
// PTY. One coordinator owns the PTY lifecycle for the view's lifetime.
struct SwiftTermView: UIViewRepresentable {
    let transport: SSHTransport
    let connection: ConnectionProfile
    var startupCommandLine: String?
    var onTitleChange: (String) -> Void = { _ in }
    var onClosed: (Int32?) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(transport: transport, connection: connection, startupCommandLine: startupCommandLine,
                    onTitleChange: onTitleChange, onClosed: onClosed)
    }

    func makeUIView(context: Context) -> TerminalView {
        let term = TerminalView(frame: .zero)
        term.terminalDelegate = context.coordinator
        term.backgroundColor = UIColor(HermesTheme.bg)
        term.nativeBackgroundColor = UIColor(HermesTheme.bg)
        term.nativeForegroundColor = UIColor(white: 0.92, alpha: 1)
        context.coordinator.attach(terminal: term)
        return term
    }

    func updateUIView(_ uiView: TerminalView, context: Context) {}

    static func dismantleUIView(_ uiView: TerminalView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency TerminalViewDelegate {
        private let transport: SSHTransport
        private let connection: ConnectionProfile
        private let startupCommandLine: String?
        private let onTitleChange: (String) -> Void
        private let onClosed: (Int32?) -> Void
        private weak var terminal: TerminalView?
        private var pty: PTYSession?
        private var started = false

        // Remote output and user keystrokes are each funneled through a single
        // AsyncStream drained by one long-lived Task, so bytes reach the terminal
        // / PTY in the exact order they were produced. Spawning a Task per chunk
        // (the previous approach) left ordering to executor scheduling, which
        // Swift doesn't guarantee across independently-created Tasks (review M1).
        private let outputStream: AsyncStream<[UInt8]>
        private let outputContinuation: AsyncStream<[UInt8]>.Continuation
        private let inputStream: AsyncStream<[UInt8]>
        private let inputContinuation: AsyncStream<[UInt8]>.Continuation
        private var outputPump: Task<Void, Never>?
        private var inputPump: Task<Void, Never>?

        init(transport: SSHTransport, connection: ConnectionProfile, startupCommandLine: String?,
             onTitleChange: @escaping (String) -> Void, onClosed: @escaping (Int32?) -> Void) {
            self.transport = transport
            self.connection = connection
            self.startupCommandLine = startupCommandLine
            self.onTitleChange = onTitleChange
            self.onClosed = onClosed
            (outputStream, outputContinuation) = AsyncStream<[UInt8]>.makeStream(bufferingPolicy: .unbounded)
            (inputStream, inputContinuation) = AsyncStream<[UInt8]>.makeStream(bufferingPolicy: .unbounded)
        }

        func attach(terminal: TerminalView) {
            self.terminal = terminal
            guard !started else { return }
            started = true
            let cols = terminal.getTerminal().cols
            let rows = terminal.getTerminal().rows
            let session = PTYSession(
                transport: transport,
                connection: connection,
                cols: cols, rows: rows,
                onOutput: { [outputContinuation] bytes in
                    // Enqueue in producer order; the single pump preserves it.
                    outputContinuation.yield(Array(bytes))
                },
                onClosed: { [weak self] code in
                    Task { @MainActor in self?.onClosed(code) }
                }
            )
            self.pty = session

            // Single ordered consumer for remote output → terminal feed.
            outputPump = Task { @MainActor [weak self] in
                guard let self else { return }
                for await chunk in self.outputStream {
                    self.terminal?.feed(byteArray: chunk[...])
                }
            }
            // Single ordered consumer for keystrokes → PTY write.
            inputPump = Task { [weak self] in
                guard let self else { return }
                for await chunk in self.inputStream {
                    await self.pty?.send(chunk[...])
                }
            }

            Task { await session.start(startupCommandLine: startupCommandLine) }
        }

        func stop() {
            outputContinuation.finish()
            inputContinuation.finish()
            outputPump?.cancel(); outputPump = nil
            inputPump?.cancel(); inputPump = nil
            let session = pty
            pty = nil
            Task { await session?.stop() }
        }

        // MARK: TerminalViewDelegate

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            // Enqueue keystrokes in order; the input pump serializes the writes.
            inputContinuation.yield(Array(data))
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            let session = pty
            Task { await session?.resize(cols: newCols, rows: newRows) }
        }

        func setTerminalTitle(source: TerminalView, title: String) { onTitleChange(title) }
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
        func bell(source: TerminalView) {}
        func clipboardCopy(source: TerminalView, content: Data) {}
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
