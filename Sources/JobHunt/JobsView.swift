import SwiftUI
import AppKit

struct JobsView: View {
    @EnvironmentObject var model: AppModel
    @State private var search = ""
    @State private var date = "all"
    @State private var category: Job.Category? = nil
    @State private var cancelTarget: Job?
    @State private var sentTarget: Job?
    @State private var selection: Set<Job.ID> = []
    @State private var showInspector = true

    private var dates: [String] { Array(Set(model.jobs.map(\.date))).sorted(by: >) }

    private var rows: [Job] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return model.jobs
            .filter { date == "all" || $0.date == date }
            .filter { category == nil || $0.category == category }
            .filter { q.isEmpty || [$0.company, $0.role, $0.source, $0.status, $0.statusLabel, $0.notes].contains { $0.lowercased().contains(q) } }
            .sorted { a, b in
                if a.category != b.category { return a.category < b.category }
                if a.date != b.date { return a.date > b.date }
                return a.id < b.id
            }
    }

    private var groups: [(category: Job.Category, jobs: [Job])] {
        let r = rows
        return Job.Category.allCases.compactMap { c in
            let js = r.filter { $0.category == c }
            return js.isEmpty ? nil : (c, js)
        }
    }

    private var selected: Job? { job(selection) }
    private func job(_ ids: Set<Job.ID>) -> Job? { ids.first.flatMap { id in model.jobs.first { $0.id == id } } }

    private var countLine: String {
        let n = rows.count, total = model.jobs.count
        return n == total ? "\(total) jobs" : "\(n) of \(total) jobs"
    }

    var body: some View {
        content
            .navigationSubtitle(countLine)
            .searchable(text: $search, placement: .toolbar, prompt: "Company, role, notes")
            .toolbar {
                ToolbarItemGroup {
                    Picker("Status", selection: $category) {
                        Text("All statuses").tag(Job.Category?.none)
                        Divider()
                        ForEach(Job.Category.allCases) { c in
                            Text("\(c.rawValue) (\(model.jobs.filter { $0.category == c }.count))").tag(Job.Category?.some(c))
                        }
                    }
                    .frame(width: 150)
                    Picker("Date", selection: $date) {
                        Text("All dates").tag("all")
                        Divider()
                        ForEach(dates, id: \.self) { Text($0 == model.day ? "Today (\($0))" : $0).tag($0) }
                    }
                    .frame(width: 160)
                    Button { showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.right") }
                        .help(showInspector ? "Hide details" : "Show details")
                }
            }
            .inspector(isPresented: $showInspector) {
                JobDetail(job: selected, onCancel: { cancelTarget = $0 }, onMarkSent: { sentTarget = $0 })
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
                    .background(.ultraThinMaterial)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.hairline).frame(width: 1) }
            }
            .confirmationDialog("Cancel this job?", isPresented: Binding(get: { cancelTarget != nil }, set: { if !$0 { cancelTarget = nil } }),
                                presenting: cancelTarget) { j in
                Button("Cancel Job", role: .destructive) { model.cancel(j) }
                Button("Keep", role: .cancel) {}
            } message: { j in
                Text("\(j.company), \(j.role). The agent will skip it from now on. You can undo this.")
            }
            .sheet(item: $sentTarget) { j in MarkSentSheet(job: j) }
            .onReceive(NotificationCenter.default.publisher(for: Snapshot.selectFirstJob)) { _ in
                if let first = rows.first { selection = [first.id] }
            }
    }

    @ViewBuilder private var content: some View {
        if model.jobs.isEmpty {
            emptyState("No jobs yet", "applications.csv in ~/Documents/Job Hunt has no rows.")
        } else if rows.isEmpty {
            emptyState("No matches", "No jobs match this search and filter.")
        } else {
            table
        }
    }

    private func emptyState(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var table: some View {
        Table(of: Job.self, selection: $selection) {
            TableColumn("Status") { j in StatusLabel(job: j).padding(.vertical, 4) }
                .width(min: 150, ideal: 155, max: 165)
            TableColumn("Date") { j in Text(j.date).monospacedDigit().foregroundStyle(.secondary) }
                .width(min: 92, ideal: 92, max: 92)
            TableColumn("Company") { j in Text(j.company).lineLimit(1).strikethrough(j.category == .cancelled).help(j.company) }
                .width(min: 90, ideal: 130, max: 200)
            TableColumn("Role") { j in
                Text(j.role).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(j.category == .cancelled ? .secondary : .primary).help(j.role)
            }
                .width(min: 90, ideal: 160)
            TableColumn("Reason") { j in
                Text(j.category == .sent ? "" : j.statusReason).lineLimit(1).truncationMode(.tail).foregroundStyle(.secondary).help(j.statusReason)
            }
            .width(min: 100, ideal: 260)
        } rows: {
            ForEach(groups, id: \.category) { g in
                Section {
                    ForEach(g.jobs) { TableRow($0) }
                } header: {
                    Text("\(g.category.rawValue) · \(g.jobs.count)")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.base)
        .contextMenu(forSelectionType: Job.ID.self) { ids in
            if let j = job(ids) {
                Button("Open Job") { model.open(j) }
                Button("Open Tailored Resume") { model.openResume(j) }.disabled(!j.hasResume)
                Button("Reveal Resume in Finder") { model.revealResume(j) }.disabled(!j.hasResume)
                Divider()
                Button("Copy Apply Link") { JobDetail.copy(j.applyLink) }.disabled(j.applyLink.isEmpty)
                Divider()
                if j.canMarkSent { Button("I Sent It…") { sentTarget = j } }
                if j.sentByMeDate != nil { Button("Undo Sent by Me") { model.undoSent(j) } }
                if j.category == .cancelled {
                    Button("Undo Cancel") { model.undoCancel(j) }
                } else if j.category == .sent {
                    Button("Already Sent, Can't Cancel") {}.disabled(true)
                } else {
                    Button("Cancel Job…") { cancelTarget = j }.disabled(!j.canCancel)
                }
            }
        } primaryAction: { ids in
            if let j = job(ids) { model.open(j) }
        }
    }
}

struct StatusLabel: View {
    let job: Job

    var body: some View {
        Label {
            Text(job.statusLabel).lineLimit(1)
        } icon: {
            Image(systemName: job.category.symbol).foregroundStyle(job.category.tint)
        }
        .help(job.status)
    }
}

extension Job.Category {
    var symbol: String {
        switch self {
        case .needsYou: return "exclamationmark.circle.fill"
        case .sent: return "checkmark.circle.fill"
        case .blocked: return "xmark.octagon.fill"
        case .waiting: return "clock"
        case .skipped: return "minus.circle"
        case .prepared: return "doc.text"
        case .cancelled: return "slash.circle"
        }
    }

    var tint: Color {
        switch self {
        case .needsYou: return .orange
        case .sent: return .green
        case .blocked: return .red
        case .waiting, .skipped, .prepared, .cancelled: return .secondary
        }
    }
}

struct JobDetail: View {
    @EnvironmentObject var model: AppModel
    let job: Job?
    var onCancel: (Job) -> Void = { _ in }
    var onMarkSent: (Job) -> Void = { _ in }

    /// Only ever called from an explicit Copy click.
    static func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    var body: some View {
        if let j = job {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(j.company).font(.title3.weight(.semibold))
                        Text(j.role).foregroundStyle(.secondary)
                    }
                    .textSelection(.enabled)

                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
                        field("Date", j.date)
                        field("Source", j.source)
                        field("Location", j.location.isEmpty ? "Not listed" : j.location)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        StatusLabel(job: j).font(.headline)
                        if !j.statusReason.isEmpty {
                            Text(j.statusReason).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Button { model.open(j) } label: { Label("Open Job", systemImage: "safari") }
                            .disabled(j.url.isEmpty)
                        Button { model.openResume(j) } label: { Label("Open Tailored Resume", systemImage: "doc.richtext") }
                            .disabled(!j.hasResume)
                        Button { model.revealResume(j) } label: { Label("Reveal in Finder", systemImage: "folder") }
                            .disabled(!j.hasResume)
                        Button { Self.copy(j.applyLink) } label: { Label("Copy Apply Link", systemImage: "link") }
                            .disabled(j.applyLink.isEmpty)
                    }
                    .buttonStyle(.link)

                    cancelControl(j)

                    if !j.notes.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notes").font(.headline)
                            Text(j.notes).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Select a job to see its details.")
                .foregroundStyle(.secondary)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func cancelControl(_ j: Job) -> some View {
        if let d = j.sentByMeDate {
            VStack(alignment: .leading, spacing: 8) {
                Text("You sent this on \(d).").foregroundStyle(.secondary)
                if !j.sentByMeNote.isEmpty { Text(j.sentByMeNote).textSelection(.enabled) }
                Button("Undo") { model.undoSent(j) }
            }
        } else if j.category == .cancelled {
            VStack(alignment: .leading, spacing: 8) {
                Text("Cancelled. The agent skips this job.").foregroundStyle(.secondary)
                Button("Undo Cancel") { model.undoCancel(j) }
            }
        } else if j.category == .sent {
            Text("Already sent, can't cancel.").foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                if j.canMarkSent { Button("I Sent It…") { onMarkSent(j) } }
                if j.canCancel { Button("Cancel Job…") { onCancel(j) } }
            }
        }
    }

    private func field(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }
    }
}

/// Records a job the user sent by hand. Writes only sent-by-me.txt.
struct MarkSentSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let job: Job
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mark as sent by you").font(.headline)
                Text("\(job.company), \(job.role)").foregroundStyle(.secondary).lineLimit(2)
            }
            Form {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                TextField("Note", text: $note, prompt: Text("Applied on their site, emailed HR…"))
            }
            .formStyle(.columns)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { model.markSent(job, on: date, note: note); dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .preferredColorScheme(.dark)
    }
}
