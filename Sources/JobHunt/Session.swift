import AppKit
import SwiftTerm

/// Hosts the interactive job-hunt session (run-session.command, which starts `claude`)
/// in an embedded terminal. The view lives as long as the app, so switching screens
/// or closing the window never ends the session.
@MainActor
final class SessionController: NSObject, ObservableObject, LocalProcessTerminalViewDelegate {
    static let shared = SessionController()

    let container = NSView()
    private var terminal: JHTerminalView?

    @Published private(set) var isRunning = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var endedAt: Date?
    @Published private(set) var exitCode: Int32?
    @Published private(set) var title = ""
    /// Last time the session printed anything. Used to tell "working" from "waiting for you".
    private(set) var lastOutput = Date.distantPast

    var onExit: (() -> Void)?

    /// Same lock and flags as run-session.command, but resumes an existing session id.
    private static let resumeScript = #"""
    export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    JH="$HOME/Documents/Job Hunt"; DAY="$(TZ=Africa/Lagos date +%F)"
    printf '\033]0;Job hunt %s\007' "$DAY"
    LOCK="$JH/logs/.running"; touch "$LOCK"; trap 'rm -f "$LOCK"' EXIT
    cd "$JH"
    claude --resume "$1" \
      --permission-mode auto --settings "$HOME/.claude/skills/job-hunt/sandbox-settings.json" \
      --add-dir "$HOME/.claude/skills/job-hunt" --add-dir "$HOME/.claude/skills/professional-brand"
    """#

    /// Continues a session that was started in Terminal.
    func resume(sessionID: String) {
        start(args: ["-c", Self.resumeScript, "job-hunt-resume", sessionID])
    }

    func start() { start(args: [Paths.sessionScript.path]) }

    private func start(args: [String]) {
        guard !isRunning else { return }
        terminal?.removeFromSuperview()
        let t = JHTerminalView(frame: container.bounds)
        t.autoresizingMask = [.width, .height]
        t.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        t.nativeBackgroundColor = Theme.baseNS
        t.nativeForegroundColor = .textColor
        t.caretColor = .controlAccentColor
        t.processDelegate = self
        t.onOutput = { [weak self] in self?.lastOutput = Date() }
        container.addSubview(t)
        terminal = t

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["HOME"] = Paths.home.path
        env["JOBHUNT_APP"] = "1"
        t.startProcess(executable: "/bin/bash", args: args,
                       environment: env.map { "\($0.key)=\($0.value)" },
                       currentDirectory: Paths.dataDir.path)
        isRunning = true
        startedAt = Date(); endedAt = nil; exitCode = nil
        lastOutput = Date()
        if container.window != nil { container.window?.makeFirstResponder(t) }
    }

    /// Ends the session (used when quitting). The script's own trap removes the lock;
    /// remove it here too in case the shell is killed before it can.
    func stop() {
        guard isRunning else { return }
        terminal?.terminate()
        try? FileManager.default.removeItem(at: Paths.lock)
    }

    func focus() {
        if let t = terminal { container.window?.makeFirstResponder(t) }
    }

    // MARK: LocalProcessTerminalViewDelegate
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        Task { @MainActor in self.title = title }
    }
    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in
            self.isRunning = false
            self.endedAt = Date()
            self.exitCode = exitCode
            // If the shell was killed before its trap ran, don't leave a stale lock behind
            // that would block the next run for 4 hours. Only touch a lock this session made.
            if let start = self.startedAt,
               let m = (try? FileManager.default.attributesOfItem(atPath: Paths.lock.path))?[.modificationDate] as? Date,
               m >= start.addingTimeInterval(-5) {
                try? FileManager.default.removeItem(at: Paths.lock)
            }
            source.feed(text: "\r\n\u{1b}[2m[Session ended. Use Run now to start a new one.]\u{1b}[0m\r\n")
            self.onExit?()
        }
    }
}

/// Notes when the session prints, so the app can tell "working" from "waiting for you".
final class JHTerminalView: LocalProcessTerminalView {
    var onOutput: (() -> Void)?
    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        onOutput?()
    }
}
