import SwiftUI

@main
struct JobHuntApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel.shared
    @StateObject private var session = SessionController.shared

    var body: some Scene {
        Window("Job Hunt", id: "main") {
            MainView()
                .environmentObject(model)
                .environmentObject(session)
                .frame(minWidth: 960, minHeight: 540)
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Run") {
                Button("Run Now") { model.runNow() }.keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                ForEach(Array(Screen.allCases.enumerated()), id: \.element) { i, s in
                    Button(s.rawValue) { model.screen = s }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
        }

        MenuBarExtra {
            MenuBarContent().environmentObject(model).preferredColorScheme(.dark)
        } label: {
            Image(systemName: model.state.symbol)
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let c = model.todayCounts
        Text("Today: \(model.state.label)")
        Text("\(c.sent) sent · \(c.needsYou) need you · \(c.skipped) skipped · \(c.blocked) blocked")
        Divider()
        Button("Run Now") { model.runNow(); show(.agent) }
            .disabled(model.state == .running)
        Button("Open Job Hunt") { show(nil) }
        Button("Open Job Hunt Browser") { model.openBrowser() }
        Divider()
        Button("Quit Job Hunt") { NSApp.terminate(nil) }
    }

    private func show(_ screen: Screen?) {
        if let screen { model.screen = screen }
        openWindow(id: "main")
        NSApp.activate()   // the user asked for the window
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)   // dark always, whatever the system setting
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in AppModel.shared.boot() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let s = MainActor.assumeIsolated { SessionController.shared }
        guard MainActor.assumeIsolated({ s.isRunning }) else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "End the job-hunt session?"
        a.informativeText = "The agent session is still open. Quitting ends it."
        a.addButton(withTitle: "Quit")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        MainActor.assumeIsolated { s.stop() }
        return .terminateNow
    }
}

struct MainView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { model.screen }, set: { if let s = $0 { model.screen = s } })) {
                ForEach(Screen.allCases) { s in
                    Label(s.rawValue, systemImage: s.symbol)
                        .badge(s == .jobs ? model.jobs.filter { $0.category == .needsYou }.count : 0)
                        .tag(s)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: model.state.symbol).foregroundStyle(.secondary)
                    Text(model.state.label).foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.callout)
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        } detail: {
            Group {
                switch model.screen {
                case .today: TodayView()
                case .jobs: JobsView()
                case .agent: AgentView()
                case .reports: ReportsView()
                case .settings: SettingsView()
                }
            }
            .navigationTitle(model.screen.rawValue)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.base.ignoresSafeArea())
        }
        .preferredColorScheme(.dark)
        .alert("Job Hunt", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }
}
