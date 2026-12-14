import AppKit
import Combine
import UserNotifications

enum RunState: Equatable {
    case idle, running, done, failed(String)

    var label: String {
        switch self {
        case .idle: return "Idle"
        case .running: return "Running"
        case .done: return "Done"
        case .failed: return "Failed"
        }
    }
    var symbol: String {
        switch self {
        case .idle: return "briefcase"
        case .running: return "briefcase.fill"
        case .done: return "checkmark.circle"
        case .failed: return "exclamationmark.triangle"
        }
    }
}

enum Screen: String, CaseIterable, Identifiable {
    case today = "Today", jobs = "Jobs", agent = "Agent", reports = "Reports", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .jobs: return "list.bullet.rectangle"
        case .agent: return "terminal"
        case .reports: return "doc.text"
        case .settings: return "gearshape"
        }
    }
}

struct ReportFile: Identifiable, Hashable {
    let day: String
    let url: URL
    var id: String { day }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var screen: Screen = .today
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var reports: [ReportFile] = []
    @Published private(set) var state: RunState = .idle
    @Published private(set) var day = Lagos.today
    @Published private(set) var startedOutside = false   // a session is running in Terminal, not here
    @Published var notice: String?

    let session = SessionController.shared
    private var timer: Timer?
    private var trackerStamp: Date?
    private var cancelledStamp: Date?
    private var sentByMeStamp: Date?
    private var reportsStamp: Date?
    private var sawRunning = false
    private var bag = Set<AnyCancellable>()

    /// How long the session must be quiet, with today's report written, before the run counts as done.
    static let quietForDone: TimeInterval = Paths.argValue("--quiet-seconds").flatMap(Double.init) ?? 180

    var todayJobs: [Job] { jobs.filter { $0.date == day } }
    /// Today's rows, plus older rows the user marked as sent by hand today.
    var todayCounts: Counts { Counts(jobs.filter { $0.date == day || $0.sentByMeDate == day }) }

    private init() {
        session.onExit = { [weak self] in self?.refresh() }
        session.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }.store(in: &bag)
    }

    func boot() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        refresh()
        if CommandLine.arguments.contains("--run-today") { runToday(reason: "launch") }
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        Snapshot.poll(self)
        if FileManager.default.fileExists(atPath: Paths.runRequest.path) {
            try? FileManager.default.removeItem(at: Paths.runRequest)
            runToday(reason: "schedule")
        }
        refresh()
    }

    // MARK: Data

    func refresh() {
        day = Lagos.today
        let fm = FileManager.default
        let tStamp = (try? fm.attributesOfItem(atPath: Paths.tracker.path))?[.modificationDate] as? Date
        let cStamp = (try? fm.attributesOfItem(atPath: Paths.cancelled.path))?[.modificationDate] as? Date
        let sStamp = (try? fm.attributesOfItem(atPath: Paths.sentByMe.path))?[.modificationDate] as? Date
        if tStamp != trackerStamp || cStamp != cancelledStamp || sStamp != sentByMeStamp || jobs.isEmpty {
            trackerStamp = tStamp; cancelledStamp = cStamp; sentByMeStamp = sStamp
            let c = Set(Self.readCancelled())
            var sent: [String: (date: String, note: String)] = [:]
            for line in Self.readSentByMe() {
                let f = line.components(separatedBy: "\t")
                if f.count >= 2 { sent[f[0]] = (f[1], f.count > 2 ? f[2] : "") }
            }
            jobs = CSV.loadJobs(Paths.tracker).map { var j = $0
                j.cancelled = c.contains(j.url)
                if let s = sent[j.url] { j.sentByMeDate = s.date; j.sentByMeNote = s.note }
                return j
            }
        }
        let rStamp = (try? fm.attributesOfItem(atPath: Paths.reports.path))?[.modificationDate] as? Date
        if rStamp != reportsStamp || reports.isEmpty {
            reportsStamp = rStamp
            let files = (try? fm.contentsOfDirectory(at: Paths.reports, includingPropertiesForKeys: nil)) ?? []
            reports = files.filter { $0.pathExtension == "md" }
                .map { ReportFile(day: $0.deletingPathExtension().lastPathComponent, url: $0) }
                .sorted { $0.day > $1.day }
        }
        updateState()
    }

    var reportFinished: Bool {
        guard let s = try? String(contentsOf: Paths.report(for: day), encoding: .utf8) else { return false }
        return s.contains("Jobs prepared")
    }

    var lockFresh: Bool {
        guard let a = try? FileManager.default.attributesOfItem(atPath: Paths.lock.path),
              let m = a[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(m) < 14400
    }

    private func updateState() {
        let new: RunState
        startedOutside = false
        if session.isRunning {
            let quiet = Date().timeIntervalSince(session.lastOutput) >= Self.quietForDone
            new = (reportFinished && quiet) ? .done : .running
        } else if lockFresh {
            startedOutside = true
            new = .running
        } else if let end = session.endedAt, Lagos.dayString(end) == day {
            new = reportFinished ? .done : .failed(session.exitCode.map { "The session ended (exit \($0)) before today's report was written." }
                                                   ?? "The session ended before today's report was written.")
        } else {
            new = reportFinished ? .done : .idle
        }
        guard new != state else { return }
        let old = state
        state = new
        if new == .running { sawRunning = true }
        if old == .running && sawRunning { announce(new) }
    }

    private func announce(_ s: RunState) {
        let c = todayCounts
        let content = UNMutableNotificationContent()
        switch s {
        case .done:
            content.title = "Job hunt \(day): done"
            content.body = "\(c.sent) sent, \(c.needsYou) need you, \(c.skipped) skipped, \(c.blocked) blocked."
        case .failed(let why):
            content.title = "Job hunt \(day): stopped"
            content.body = why
        default: return
        }
        let req = UNNotificationRequest(identifier: "jobhunt-\(day)-\(s.label)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: Actions

    /// Scheduled or `--run-today` start: quietly does nothing if a run is already going.
    func runToday(reason: String) {
        refresh()
        if session.isRunning || lockFresh { return }
        session.start()
        sawRunning = true
        refresh()
    }

    /// The Run now button.
    func runNow() {
        refresh()
        if session.isRunning { screen = .agent; return }
        if lockFresh {
            notice = "A job-hunt session is already running in Terminal. Finish or close it first."
            return
        }
        session.start()
        sawRunning = true
        screen = .agent
        refresh()
    }

    var hasBrowser: Bool { FileManager.default.fileExists(atPath: Paths.browserApp.path) }

    /// Opens the Job Hunt Browser so the user can sign in to job sites. User-initiated, so it comes forward.
    func openBrowser() {
        guard hasBrowser else { notice = "Job Hunt Browser.app isn't in the Job Hunt folder."; return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = ["--user-data-dir=\(Paths.browserProfile.path)", "--remote-debugging-port=9333",
                         "--no-first-run", "--no-default-browser-check"]
        NSWorkspace.shared.openApplication(at: Paths.browserApp, configuration: cfg) { _, err in
            if let err { Task { @MainActor in self.notice = "Couldn't open the browser: \(err.localizedDescription)" } }
        }
    }

    // MARK: Cancel (cancelled.txt only; applications.csv stays the agent's file)

    static func readCancelled() -> [String] {
        ((try? String(contentsOf: Paths.cancelled, encoding: .utf8)) ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func writeCancelled(_ urls: [String]) {
        do {
            let text = urls.isEmpty ? "" : urls.joined(separator: "\n") + "\n"
            try text.write(to: Paths.cancelled, atomically: true, encoding: .utf8)
        } catch { notice = "Couldn't update cancelled.txt: \(error.localizedDescription)" }
        trackerStamp = nil
        refresh()
    }

    func cancel(_ job: Job) {
        guard job.canCancel else { return }
        var urls = Self.readCancelled()
        if !urls.contains(job.url) { urls.append(job.url) }
        writeCancelled(urls)
    }

    func undoCancel(_ job: Job) {
        writeCancelled(Self.readCancelled().filter { $0 != job.url })
    }

    // MARK: Sent by me (sent-by-me.txt only)

    static func readSentByMe() -> [String] {
        ((try? String(contentsOf: Paths.sentByMe, encoding: .utf8)) ?? "")
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private func writeSentByMe(_ lines: [String]) {
        do {
            let text = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
            try text.write(to: Paths.sentByMe, atomically: true, encoding: .utf8)
        } catch { notice = "Couldn't update sent-by-me.txt: \(error.localizedDescription)" }
        trackerStamp = nil
        refresh()
    }

    func markSent(_ job: Job, on date: Date, note: String) {
        guard job.canMarkSent else { return }
        let clean = note.components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        var lines = Self.readSentByMe().filter { $0.components(separatedBy: "\t").first != job.url }
        lines.append([job.url, Lagos.dayString(date), clean].joined(separator: "\t"))
        writeSentByMe(lines)
    }

    func undoSent(_ job: Job) {
        writeSentByMe(Self.readSentByMe().filter { $0.components(separatedBy: "\t").first != job.url })
    }

    func open(_ job: Job) {
        if let u = URL(string: job.url), !job.url.isEmpty { NSWorkspace.shared.open(u) }
    }
    func openResume(_ job: Job) {
        guard job.hasResume else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: job.resumeFile))
    }
    func revealResume(_ job: Job) {
        guard job.hasResume else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: job.resumeFile)])
    }
}
