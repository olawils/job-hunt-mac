import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable { case config = "Run settings", answers = "Form answers" }
    @State private var tab: Tab = .config

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().frame(width: 280).padding(.vertical, 12)
            Divider()
            switch tab {
            case .config: ConfigForm()
            case .answers: AnswersEditor()
            }
        }
    }
}

struct ConfigForm: View {
    @State private var original = ConfigValues()
    @State private var values = ConfigValues()
    @State private var text = ""
    @State private var stamp: Date?
    @State private var message: String?
    @State private var error: String?
    @State private var confirmLive = false

    var body: some View {
        Form {
            Section("Daily run") {
                Toggle("Run every day", isOn: $values.dailyRunEnabled)
                Picker("Start at (Nigeria time)", selection: $values.startHour) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                }
                Text("The schedule checks every hour and starts once a day at or after this time.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Submitting") {
                Toggle("Submit applications", isOn: Binding(get: { values.submit }, set: { on in
                    if on && !original.submit { confirmLive = true } else { values.submit = on }
                }))
                Text(values.submit ? "Live: simple ATS forms are filled and sent."
                                   : "Dry run: resumes and cover notes are prepared, nothing is sent.")
                    .font(.callout).foregroundStyle(.secondary)
                Stepper("Daily target: \(values.dailyTarget)", value: $values.dailyTarget, in: 1...100)
                Stepper("Daily maximum: \(values.maxPerDay)", value: $values.maxPerDay, in: 1...100)
            }
            Section("Channels") {
                Toggle("LinkedIn Easy Apply", isOn: $values.linkedinEasyApply)
                Stepper("LinkedIn per day: \(values.linkedinMax)", value: $values.linkedinMax, in: 0...100)
                    .disabled(!values.linkedinEasyApply)
                Toggle("Apply by email", isOn: $values.emailApplyEnabled)
                Stepper("Emails per day: \(values.emailMax)", value: $values.emailMax, in: 0...100)
                    .disabled(!values.emailApplyEnabled)
            }
            Section {
                ForEach(values.problems, id: \.self) { Text($0).foregroundStyle(.red) }
                if let error { Text(error).foregroundStyle(.red) }
                if let message { Text(message).foregroundStyle(.secondary) }
                HStack {
                    Text("Other settings in config.json are kept as they are.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Revert") { load() }.disabled(values == original)
                    Button("Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(values == original || !values.problems.isEmpty)
                        .keyboardShortcut("s", modifiers: .command)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear(perform: load)
        .confirmationDialog("Turn on live submitting?", isPresented: $confirmLive) {
            Button("Submit Applications") { values.submit = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The daily run will fill and send simple application forms in your name.")
        }
    }

    private func load() {
        error = nil; message = nil
        do {
            text = try String(contentsOf: Paths.config, encoding: .utf8)
            stamp = JSONFiles.modDate(Paths.config)
            original = try ConfigValues(json: text)
            values = original
        } catch { self.error = "Couldn't read config.json: \(error.localizedDescription)" }
    }

    private func save() {
        error = nil; message = nil
        let updated = values.apply(to: text)
        do {
            guard try ConfigValues(json: updated) == values else { throw JSONFileError.verify("values didn't round-trip") }
            try JSONFiles.write(updated, to: Paths.config, expectedModDate: stamp)
            load()
            message = "Saved. The previous file is in logs/config.previous.json."
            AppModel.shared.refresh()
        } catch { self.error = error.localizedDescription }
    }
}

struct AnswersEditor: View {
    @State private var text = ""
    @State private var saved = ""
    @State private var stamp: Date?
    @State private var error: String?
    @State private var message: String?

    var body: some View {
        let problem = JSONFiles.validate(text)
        VStack(alignment: .leading, spacing: 8) {
            Text("answers.json: the job hunt uses these for form questions and never guesses the rest. A blank field keeps that job on the needs-you list.")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            HStack {
                if let problem { Text(problem).foregroundStyle(.red).lineLimit(2) }
                else if let error { Text(error).foregroundStyle(.red) }
                else if let message { Text(message).foregroundStyle(.secondary) }
                else { Text("Valid JSON").foregroundStyle(.secondary) }
                Spacer()
                Button("Revert") { load() }.disabled(text == saved)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(text == saved || problem != nil)
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
        .padding(16)
        .onAppear(perform: load)
    }

    private func load() {
        error = nil; message = nil
        text = (try? String(contentsOf: Paths.answers, encoding: .utf8)) ?? ""
        saved = text
        stamp = JSONFiles.modDate(Paths.answers)
    }

    private func save() {
        do {
            try JSONFiles.write(text, to: Paths.answers, expectedModDate: stamp)
            load()
            message = "Saved. The previous file is in logs/answers.previous.json."
        } catch { self.error = error.localizedDescription }
    }
}
