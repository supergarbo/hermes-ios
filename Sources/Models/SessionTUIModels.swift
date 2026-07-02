import Foundation

// SessionTUITerminal (the live TUI wrapper) is ported in Phase 4 alongside the
// terminal layer it depends on (TerminalSession / SSHTransport PTY / workflow
// diagnostics). Only the mode enum is needed by earlier phases.
enum SessionDetailMode: String, CaseIterable, Equatable, Sendable {
    case transcript
    case chat
}
