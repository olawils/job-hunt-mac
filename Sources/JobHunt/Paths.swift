import Foundation

/// Where the app reads and writes. Defaults to the live job-hunt folders; tests can point
/// it at a copy with `--data-dir <path>` and `--session-script <path>`.
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static var dataDir: URL = {
        if let v = argValue("--data-dir") { return URL(fileURLWithPath: v, isDirectory: true) }
        return home.appendingPathComponent("Documents/Job Hunt", isDirectory: true)
    }()

    static var sessionScript: URL = {
        if let v = argValue("--session-script") { return URL(fileURLWithPath: v) }
        return home.appendingPathComponent(".claude/skills/job-hunt/run-session.command")
    }()

    static var config: URL { dataDir.appendingPathComponent("config.json") }
    static var answers: URL { dataDir.appendingPathComponent("answers.json") }
    static var tracker: URL { dataDir.appendingPathComponent("applications.csv") }
    static var reports: URL { dataDir.appendingPathComponent("reports", isDirectory: true) }
    static var logs: URL { dataDir.appendingPathComponent("logs", isDirectory: true) }
    /// One job URL per line; the agent skips these. The app appends and removes lines, never edits the CSV.
    static var cancelled: URL { dataDir.appendingPathComponent("cancelled.txt") }
    /// "URL<TAB>YYYY-MM-DD<TAB>note" per line: jobs the user sent by hand. The agent skips these.
    static var sentByMe: URL { dataDir.appendingPathComponent("sent-by-me.txt") }
    static var lock: URL { logs.appendingPathComponent(".running") }
    /// Written by run-daily.sh; the app starts today's session when it sees it.
    static var runRequest: URL { logs.appendingPathComponent(".run-today-request") }

    /// The job hunt's own Chromium (never the user's Chrome), same profile and CDP port as browser/connect.js.
    static var browserApp: URL { dataDir.appendingPathComponent("Job Hunt Browser.app") }
    static var browserProfile: URL { dataDir.appendingPathComponent(".browser-profile") }

    static func report(for day: String) -> URL { reports.appendingPathComponent("\(day).md") }

    static func argValue(_ name: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
}

enum Lagos {
    static let tz = TimeZone(identifier: "Africa/Lagos")!

    static var today: String { dayString(Date()) }

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func longDay(_ day: String) -> String {
        let p = DateFormatter()
        p.locale = Locale(identifier: "en_US_POSIX"); p.timeZone = tz; p.dateFormat = "yyyy-MM-dd"
        guard let d = p.date(from: day) else { return day }
        let f = DateFormatter()
        f.timeZone = tz; f.dateFormat = "EEEE d MMMM"
        return f.string(from: d)
    }
}
