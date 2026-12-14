import Foundation

enum JSONFileError: LocalizedError {
    case invalid(String), changedOnDisk, verify(String)
    var errorDescription: String? {
        switch self {
        case .invalid(let m): return "Not valid JSON: \(m)"
        case .changedOnDisk: return "The file changed on disk since it was opened. Reload it, then make your change again."
        case .verify(let m): return "Check after writing failed: \(m)"
        }
    }
}

/// Reads and writes the job-hunt JSON files without disturbing anything we don't edit.
enum JSONFiles {
    static func modDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static func validate(_ text: String) -> String? {
        do {
            let obj = try JSONSerialization.jsonObject(with: Data(text.utf8))
            return obj is [String: Any] ? nil : "The top level must be an object { … }."
        } catch {
            let ns = error as NSError
            return (ns.userInfo["NSDebugDescription"] as? String) ?? ns.localizedDescription
        }
    }

    /// Validates, keeps a backup of the previous file in logs/, then writes atomically.
    static func write(_ text: String, to url: URL, expectedModDate: Date?) throws {
        if let m = validate(text) { throw JSONFileError.invalid(m) }
        if let exp = expectedModDate, let now = modDate(url), abs(now.timeIntervalSince(exp)) > 0.001 {
            throw JSONFileError.changedOnDisk
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: Paths.logs, withIntermediateDirectories: true)
            let backup = Paths.logs.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".previous.json")
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: url, to: backup)
        }
        try Data(text.utf8).write(to: url, options: .atomic)
        let back = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if back != text { throw JSONFileError.verify("file content does not match what was saved") }
    }

    // MARK: Editing single top-level values in place

    /// Replaces the value of top-level `key` (a scalar) with `json`, keeping the rest of the
    /// file byte for byte. Adds the key after `{` when it's missing.
    static func setTopLevel(_ text: String, key: String, json: String) -> String {
        if let r = topLevelValueRange(text, key: key) {
            return text.replacingCharacters(in: r, with: json)
        }
        guard let brace = text.firstIndex(of: "{") else { return text }
        let insert = "\n  \"\(key)\": \(json),"
        var out = text
        out.insert(contentsOf: insert, at: text.index(after: brace))
        return out
    }

    /// Range of the scalar value that follows top-level `"key":`.
    static func topLevelValueRange(_ text: String, key: String) -> Range<String.Index>? {
        let s = text
        var i = s.startIndex, depth = 0
        while i < s.endIndex {
            let c = s[i]
            if c == "\"" {
                let start = s.index(after: i)
                var j = start
                while j < s.endIndex && s[j] != "\"" { if s[j] == "\\" { j = s.index(after: j) }; j = s.index(after: j) }
                guard j < s.endIndex else { return nil }
                let token = String(s[start..<j])
                i = s.index(after: j)
                if depth == 1 && token == key {
                    var k = i
                    while k < s.endIndex && s[k].isWhitespace { k = s.index(after: k) }
                    guard k < s.endIndex, s[k] == ":" else { continue }
                    k = s.index(after: k)
                    while k < s.endIndex && s[k].isWhitespace { k = s.index(after: k) }
                    guard k < s.endIndex else { return nil }
                    let vStart = k
                    if s[k] == "\"" {
                        k = s.index(after: k)
                        while k < s.endIndex && s[k] != "\"" { if s[k] == "\\" { k = s.index(after: k) }; k = s.index(after: k) }
                        guard k < s.endIndex else { return nil }
                        return vStart..<s.index(after: k)
                    }
                    if s[k] == "{" || s[k] == "[" { return nil }
                    while k < s.endIndex && !",}\n\r \t".contains(s[k]) { k = s.index(after: k) }
                    return vStart..<k
                }
                continue
            }
            if c == "{" || c == "[" { depth += 1 } else if c == "}" || c == "]" { depth -= 1 }
            i = s.index(after: i)
        }
        return nil
    }
}

/// The parts of config.json the Settings screen edits.
struct ConfigValues: Equatable {
    var submit = false
    var dailyRunEnabled = true
    var startHour = 8
    var dailyTarget = 25
    var maxPerDay = 30
    var linkedinEasyApply = true
    var linkedinMax = 15
    var emailApplyEnabled = true
    var emailMax = 20

    init() {}

    init(json text: String) throws {
        guard let o = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw JSONFileError.invalid("top level is not an object")
        }
        submit = o["submit"] as? Bool ?? false
        dailyRunEnabled = o["daily_run_enabled"] as? Bool ?? true
        if let t = o["daily_start_time"] as? String, let h = Int(t.prefix(2)) { startHour = h }
        dailyTarget = o["daily_target"] as? Int ?? 25
        maxPerDay = o["max_per_day"] as? Int ?? 30
        linkedinEasyApply = o["linkedin_easy_apply"] as? Bool ?? true
        linkedinMax = o["linkedin_max_per_day"] as? Int ?? 15
        emailApplyEnabled = o["email_apply_enabled"] as? Bool ?? true
        emailMax = o["email_max_per_day"] as? Int ?? 20
    }

    var problems: [String] {
        var p: [String] = []
        if !(0...23).contains(startHour) { p.append("Start time must be between 00:00 and 23:00.") }
        if !(1...100).contains(dailyTarget) { p.append("Daily target must be 1 to 100.") }
        if !(1...100).contains(maxPerDay) { p.append("Daily maximum must be 1 to 100.") }
        if dailyTarget > maxPerDay { p.append("Daily target can't be above the daily maximum.") }
        if !(0...100).contains(linkedinMax) { p.append("LinkedIn cap must be 0 to 100.") }
        if !(0...100).contains(emailMax) { p.append("Email cap must be 0 to 100.") }
        return p
    }

    func apply(to text: String) -> String {
        var t = text
        let pairs: [(String, String)] = [
            ("submit", submit ? "true" : "false"),
            ("daily_target", "\(dailyTarget)"),
            ("max_per_day", "\(maxPerDay)"),
            ("linkedin_easy_apply", linkedinEasyApply ? "true" : "false"),
            ("linkedin_max_per_day", "\(linkedinMax)"),
            ("daily_run_enabled", dailyRunEnabled ? "true" : "false"),
            ("daily_start_time", String(format: "\"%02d:00\"", startHour)),
            ("email_apply_enabled", emailApplyEnabled ? "true" : "false"),
            ("email_max_per_day", "\(emailMax)"),
        ]
        for (k, v) in pairs { t = JSONFiles.setTopLevel(t, key: k, json: v) }
        return t
    }
}
