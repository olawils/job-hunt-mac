import AppKit

/// Test hook, active only with `--snapshot-dir <dir>`: writing a screen name to
/// `<dir>/request` makes the app show that screen and save its own window as `<dir>/<name>.png`.
@MainActor
enum Snapshot {
    static let selectFirstJob = Notification.Name("JobHuntSnapshotSelectFirstJob")
    static let dir = Paths.argValue("--snapshot-dir").map { URL(fileURLWithPath: $0) }

    static func poll(_ model: AppModel) {
        guard let dir else { return }
        let req = dir.appendingPathComponent("request")
        guard let name = try? String(contentsOf: req, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        try? FileManager.default.removeItem(at: req)
        // "<screen>[-light|-dark]", e.g. "jobs-dark": shows the screen in that appearance with the first job selected.
        let parts = name.lowercased().split(separator: "-").map(String.init)
        if let s = Screen.allCases.first(where: { $0.rawValue.lowercased() == parts.first }) { model.screen = s }
        if parts.contains("dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NotificationCenter.default.post(name: selectFirstJob, object: nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.height > 300 }),
                  let v = w.contentView?.superview ?? w.contentView,
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }
}
