import Foundation

/// A read-only view of today's job-hunt session when it runs in Terminal instead of the app.
/// Reads only the newest transcript in the CLI's projects folder for the data directory
/// (the folder used for sessions started in ~/Documents/Job Hunt).
@MainActor
final class OutsideSession: ObservableObject {
    static let shared = OutsideSession()

    struct Entry: Identifiable, Hashable {
        enum Kind { case user, text, tool }
        let id: Int
        let kind: Kind
        let text: String
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var sessionID: String?
    /// PID of the Terminal `claude` process running today's session, if any.
    @Published private(set) var pid: Int32?

    private var file: URL?
    private var offset: UInt64 = 0
    private var partial = Data()
    private var nextID = 0
    private var timer: Timer?

    static var transcriptDir: URL {
        let folder = "-" + Paths.dataDir.path.dropFirst().replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: " ", with: "-")
        return Paths.home.appendingPathComponent(".claude/projects/\(folder)")
    }

    func startWatching() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in OutsideSession.shared.refresh() }
        }
    }

    func stopWatching() { timer?.invalidate(); timer = nil }

    private var lookingUp = false

    func refresh() {
        if !lookingUp {
            lookingUp = true
            Task.detached(priority: .utility) {
                let found = OutsideSession.findTerminalSession()
                await MainActor.run { OutsideSession.shared.pid = found; OutsideSession.shared.lookingUp = false }
            }
        }
        let fm = FileManager.default
        let newest = (try? fm.contentsOfDirectory(at: Self.transcriptDir, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .filter { $0.pathExtension == "jsonl" }
            .max { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }
        guard let newest else { return }
        if newest != file {
            file = newest; offset = 0; partial = Data(); entries = []; nextID = 0
            sessionID = newest.deletingPathExtension().lastPathComponent
        }
        guard let h = try? FileHandle(forReadingFrom: newest) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        guard let data = try? h.readToEnd(), !data.isEmpty else { return }
        offset += UInt64(data.count)
        partial.append(data)
        var added: [Entry] = []
        while let nl = partial.firstIndex(of: 0x0A) {
            let line = partial[partial.startIndex..<nl]
            partial.removeSubrange(partial.startIndex...nl)
            added += parse(Data(line))
        }
        if !added.isEmpty { entries = Array((entries + added).suffix(600)) }
    }

    private func add(_ kind: Entry.Kind, _ text: String) -> Entry {
        nextID += 1
        return Entry(id: nextID, kind: kind, text: text)
    }

    private func parse(_ line: Data) -> [Entry] {
        guard let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = d["type"] as? String, type == "user" || type == "assistant",
              d["isMeta"] as? Bool != true,
              let msg = d["message"] as? [String: Any] else { return [] }
        if let s = msg["content"] as? String {
            return type == "user" && Self.isHumanText(s) ? [add(.user, s)] : []
        }
        guard let blocks = msg["content"] as? [[String: Any]] else { return [] }
        var out: [Entry] = []
        for b in blocks {
            switch b["type"] as? String {
            case "text":
                let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                if type == "assistant" { out.append(add(.text, t)) }
                else if Self.isHumanText(t) { out.append(add(.user, t)) }
            case "tool_use":
                out.append(add(.tool, Self.summary(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:])))
            default: break
            }
        }
        return out
    }

    private static func isHumanText(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return !t.isEmpty && !t.hasPrefix("<") && !t.hasPrefix("[Request interrupted")
    }

    /// One line per tool call, e.g. "Ran: python3 scripts/find_jobs.py …".
    static func summary(_ name: String, _ input: [String: Any]) -> String {
        func s(_ k: String) -> String { (input[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func short(_ x: String, _ n: Int = 110) -> String {
            let one = x.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        func file(_ p: String) -> String { (p as NSString).lastPathComponent }
        let lower = name.lowercased()
        switch name {
        case "Bash": return s("description").isEmpty ? "Ran: \(short(s("command")))" : "Ran: \(short(s("description")))"
        case "Read": return "Read \(file(s("file_path")))"
        case "Write": return "Wrote \(file(s("file_path")))"
        case "Edit", "MultiEdit": return "Edited \(file(s("file_path")))"
        case "Grep", "Glob": return "Searched for \(short(s("pattern"), 60))"
        case "Skill": return "Loaded the \(s("skill")) skill"
        case "WebFetch": return "Fetched \(short(s("url"), 90))"
        case "WebSearch": return "Searched the web: \(short(s("query"), 80))"
        case "TodoWrite": return "Updated the task list"
        default:
            if lower.contains("navigate"), !s("url").isEmpty { return "Opened \(short(s("url"), 90))" }
            if lower.contains("click") { return "Clicked \(short(s("element").isEmpty ? s("selector") : s("element"), 80))" }
            if lower.contains("fill") || lower.contains("type") { return "Filled a form field" }
            if lower.contains("screenshot") || lower.contains("snapshot") { return "Looked at the page" }
            if lower.contains("upload") { return "Uploaded a file" }
            let pretty = name.split(separator: "__").last.map(String.init) ?? name
            return "Used \(pretty.replacingOccurrences(of: "_", with: " "))"
        }
    }

    // MARK: Terminal process

    /// The `claude` process started by run-session.command: its arguments start with the
    /// daily prompt and its working directory is the Job Hunt folder.
    nonisolated static func findTerminalSession() -> Int32? {
        guard let ps = run("/bin/ps", ["-axo", "pid=,command="]) else { return nil }
        for line in ps.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let sp = t.firstIndex(of: " "), let pid = Int32(t[..<sp]) else { continue }
            let cmd = t[sp...].trimmingCharacters(in: .whitespaces)
            guard cmd.hasPrefix("claude Run the job-hunt skill for today") else { continue }
            if isInsideApp(pid) { continue }
            if cwd(of: pid) == Paths.dataDir.path { return pid }
        }
        return nil
    }

    nonisolated private static func cwd(of pid: Int32) -> String? {
        guard let out = run("/usr/sbin/lsof", ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"]) else { return nil }
        return out.split(separator: "\n").first { $0.hasPrefix("n") }.map { String($0.dropFirst()) }
    }

    nonisolated static func parent(of pid: Int32) -> Int32? {
        run("/bin/ps", ["-o", "ppid=", "-p", "\(pid)"]).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// True if the process descends from this app (the embedded session).
    nonisolated private static func isInsideApp(_ pid: Int32) -> Bool {
        var p: Int32? = pid
        for _ in 0..<6 {
            guard let cur = p, cur > 1 else { return false }
            if cur == ProcessInfo.processInfo.processIdentifier { return true }
            p = parent(of: cur)
        }
        return false
    }

    nonisolated static func isAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

    @discardableResult
    nonisolated static func run(_ exe: String, _ args: [String]) -> String? {
        let p = Process(); p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    /// Stops the Terminal session and waits for it and its run-session.command shell to exit,
    /// so the shell's lock-removal trap has run before the app takes the lock.
    func stopTerminalSession() async -> Bool {
        guard let pid = Self.findTerminalSession() else { return true }
        let shell = Self.parent(of: pid)
        kill(pid, SIGTERM)
        for i in 0..<50 {
            let shellDone = shell.map { !Self.isAlive($0) || Self.isTerminalShell($0) } ?? true
            if !Self.isAlive(pid) && shellDone { return true }
            if i == 30 { kill(pid, SIGKILL) }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return !Self.isAlive(pid)
    }

    /// The parent is either run-session.command (exits after claude) or an interactive shell (stays).
    nonisolated private static func isTerminalShell(_ pid: Int32) -> Bool {
        !(run("/bin/ps", ["-o", "command=", "-p", "\(pid)"]) ?? "").contains("run-session.command")
    }
}
