import Foundation

struct Job: Identifiable, Hashable {
    let id: Int          // row number in applications.csv
    let date: String
    let company: String
    let role: String
    let url: String
    let source: String
    let status: String
    let resumeFile: String
    let notes: String
    /// Set from cancelled.txt, merged over the CSV status.
    var cancelled = false
    /// Set from sent-by-me.txt: the day the user sent it by hand, and their note.
    var sentByMeDate: String?
    var sentByMeNote = ""

    /// Declaration order is the display order: Needs you first.
    enum Category: String, CaseIterable, Identifiable, Comparable {
        case needsYou = "Needs you", blocked = "Blocked", sent = "Sent", prepared = "Prepared",
             waiting = "Waiting", skipped = "Skipped", cancelled = "Cancelled"
        var id: String { rawValue }
        var rank: Int { Self.allCases.firstIndex(of: self)! }
        static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
    }

    /// Human label for the status column, e.g. "deferred (himalayas)" -> "Waiting (Himalayas)".
    var canCancel: Bool { category != .sent && category != .cancelled && !url.isEmpty }

    var canMarkSent: Bool { category != .sent && category != .cancelled && !url.isEmpty }

    var statusLabel: String {
        if sentByMeDate != nil { return "Sent (by you)" }
        if category == .waiting, status.lowercased().contains("himalayas") { return "Waiting (Himalayas)" }
        return category.rawValue
    }

    /// Why the row has this status: the NEEDS YOU note, else the detail inside the raw status.
    var statusReason: String {
        if sentByMeDate != nil { return "" }
        if !reason.isEmpty { return reason }
        let s = status
        if let o = s.firstIndex(of: "("), let c = s.lastIndex(of: ")"), o < c {
            return String(s[s.index(after: o)..<c]).trimmingCharacters(in: .whitespaces)
        }
        if let colon = s.firstIndex(of: ":") {
            return String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        return ""
    }

    /// A "key: value" field from the notes (fields are split by ";" or " | ").
    private func noteField(_ key: String) -> String {
        for part in notes.components(separatedBy: " | ").flatMap({ $0.components(separatedBy: ";") }) {
            let t = part.trimmingCharacters(in: .whitespaces)
            if t.lowercased().hasPrefix(key + ":") {
                return String(t.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    var location: String { noteField("location") }
    var applyLink: String { let a = noteField("apply"); return a.isEmpty ? url : a }

    var category: Category {
        let s = status.lowercased()
        if sentByMeDate != nil { return .sent }
        let sent = s.hasPrefix("submitted") || s.hasPrefix("emailed")
        if cancelled && !sent { return .cancelled }
        if s.hasPrefix("submitted") || s.hasPrefix("emailed") { return .sent }
        if s.hasPrefix("needs you") || s.hasPrefix("waiting on") { return .needsYou }
        if s.hasPrefix("blocked") { return .blocked }
        if s.hasPrefix("deferred") { return .waiting }
        if s.hasPrefix("skipped") { return .skipped }
        return .prepared
    }

    /// The reason a needs-you row is waiting on the user, taken from the tracker notes.
    var reason: String {
        if let r = notes.range(of: "NEEDS YOU:") {
            var tail = notes[r.upperBound...]
            if let end = tail.range(of: " | ") { tail = tail[..<end.lowerBound] }
            return tail.trimmingCharacters(in: .whitespaces)
        }
        switch status.lowercased() {
        case "waiting on login": return "The site needs your login."
        case "waiting on answers.json": return "A form question needs an answer in answers.json."
        default: return ""
        }
    }

    var hasResume: Bool { !resumeFile.isEmpty && FileManager.default.fileExists(atPath: resumeFile) }
}

struct Counts: Equatable {
    var total = 0, sent = 0, needsYou = 0, skipped = 0, blocked = 0, prepared = 0
    init() {}
    init(_ jobs: [Job]) {
        total = jobs.count
        for j in jobs {
            switch j.category {
            case .sent: sent += 1
            case .needsYou: needsYou += 1
            case .skipped, .waiting, .cancelled: skipped += 1
            case .blocked: blocked += 1
            case .prepared: prepared += 1
            }
        }
    }
}

enum CSV {
    /// RFC 4180 parser: quoted fields, doubled quotes, newlines inside quotes.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var inQuotes = false
        var it = Array(text.unicodeScalars), i = 0
        if it.first == "\u{FEFF}" { it.removeFirst() }
        while i < it.count {
            let c = it[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < it.count && it[i + 1] == "\"" { field.unicodeScalars.append("\""); i += 1 }
                    else { inQuotes = false }
                } else { field.unicodeScalars.append(c) }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\r": break
                case "\n": row.append(field); rows.append(row); row = []; field = ""
                default: field.unicodeScalars.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    static func loadJobs(_ url: URL) -> [Job] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let rows = parse(text)
        guard let header = rows.first else { return [] }
        func col(_ n: String) -> Int? { header.firstIndex { $0.trimmingCharacters(in: .whitespaces).lowercased() == n } }
        let idx = ["date", "company", "role", "url", "source", "status", "resume_file", "notes"].map(col)
        return rows.dropFirst().enumerated().compactMap { n, r in
            func v(_ k: Int) -> String { guard let c = idx[k], c < r.count else { return "" }; return r[c] }
            if r.allSatisfy({ $0.isEmpty }) { return nil }
            return Job(id: n + 2, date: v(0), company: v(1), role: v(2), url: v(3), source: v(4),
                       status: v(5), resumeFile: v(6), notes: v(7))
        }
    }
}
