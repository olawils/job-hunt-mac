import SwiftUI

struct TodayView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var session: SessionController
    @State private var config = ConfigValues()

    var body: some View {
        let c = model.todayCounts
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Lagos.longDay(model.day)).font(.title2.weight(.semibold))
                        Text(statusLine).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Job Hunt Browser") { model.openBrowser() }
                        .controlSize(.large)
                        .disabled(!model.hasBrowser)
                        .help("Sign in to job sites here. The job hunt uses this browser, never Google Chrome.")
                    Button { model.runNow() } label: {
                        Text(session.isRunning ? "Show Session" : "Run Now").frame(minWidth: 96)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.startedOutside)
                }

                HStack(spacing: 0) {
                    stat("Sent", c.sent)
                    Divider().frame(height: 44)
                    stat("Needs you", c.needsYou)
                    Divider().frame(height: 44)
                    stat("Skipped", c.skipped)
                    Divider().frame(height: 44)
                    stat("Blocked", c.blocked)
                }
                .padding(.vertical, 16)
                .glassPanel()

                if case .failed(let why) = model.state {
                    Label(why, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }

                let needs = model.todayJobs.filter { $0.category == .needsYou }
                if !needs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Needs you today").font(.headline)
                        ForEach(needs) { j in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(j.company): \(j.role)").fontWeight(.medium)
                                    Spacer()
                                    Button("Open Job") { model.open(j) }.controlSize(.small)
                                    Button("Resume") { model.openResume(j) }.controlSize(.small).disabled(!j.hasResume)
                                }
                                if !j.reason.isEmpty {
                                    Text(j.reason).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                            Divider()
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Schedule").font(.headline)
                    Text(scheduleLine).foregroundStyle(.secondary)
                    Text(config.submit ? "Mode: live. Simple ATS forms are submitted."
                                       : "Mode: dry run. Resumes and notes are prepared; nothing is submitted.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: loadConfig)
        .onChange(of: model.state) { loadConfig() }
    }

    private var statusLine: String {
        let c = model.todayCounts
        switch model.state {
        case .idle: return "No run yet today."
        case .running: return model.startedOutside ? "A session is running in Terminal." : "Running. Watch or talk to it in Agent."
        case .done: return "Done. \(c.total) jobs in the tracker today."
        case .failed: return "The last run stopped early."
        }
    }

    private var scheduleLine: String {
        guard config.dailyRunEnabled else { return "Daily run is off." }
        return String(format: "Runs daily from %02d:00 Nigeria time, once a day.", config.startHour)
    }

    private func stat(_ title: String, _ n: Int) -> some View {
        VStack(spacing: 4) {
            Text("\(n)").font(.system(size: 28, weight: .semibold)).monospacedDigit()
            Text(title).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func loadConfig() {
        if let t = try? String(contentsOf: Paths.config, encoding: .utf8), let v = try? ConfigValues(json: t) { config = v }
    }
}
