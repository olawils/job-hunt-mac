import SwiftUI

struct TerminalHost: NSViewRepresentable {
    let session: SessionController
    func makeNSView(context: Context) -> NSView {
        let wrap = NSView()
        session.container.frame = wrap.bounds
        session.container.autoresizingMask = [.width, .height]
        wrap.addSubview(session.container)
        DispatchQueue.main.async { session.focus() }
        return wrap
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        nsView.subviews.forEach { $0.removeFromSuperview() }
    }
}

struct AgentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var session: SessionController
    @ObservedObject private var outside = OutsideSession.shared
    @State private var confirmTakeover = false
    @State private var takingOver = false

    private var showOutside: Bool { !session.isRunning && outside.pid != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(headline).foregroundStyle(.secondary)
                Spacer()
                if showOutside {
                    Button(takingOver ? "Moving…" : "Continue in App") { confirmTakeover = true }
                        .disabled(takingOver || outside.sessionID == nil)
                } else if !session.isRunning {
                    Button("Run Now") { model.runNow() }.disabled(model.startedOutside)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            Divider()
            if showOutside {
                OutsideTranscript(entries: outside.entries)
            } else if session.startedAt == nil {
                VStack(spacing: 8) {
                    Text(model.startedOutside ? "Today's session is running in a Terminal window."
                                              : "No session yet.")
                    Text("Run now starts today's job hunt here. You can type to it while it works.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TerminalHost(session: session)
                    .padding(8)
                    .background(Theme.base)
            }
        }
        .onAppear { outside.startWatching() }
        .onDisappear { outside.stopWatching() }
        .confirmationDialog("Continue today's session in the app?", isPresented: $confirmTakeover) {
            Button("Continue in App") { takeOver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This stops the session in Terminal and resumes the same conversation here. Nothing is lost.")
        }
    }

    private func takeOver() {
        guard let id = outside.sessionID else { return }
        takingOver = true
        Task {
            let stopped = await outside.stopTerminalSession()
            takingOver = false
            outside.refresh()
            if stopped { session.resume(sessionID: id) }
            else { model.notice = "The Terminal session didn't stop, so nothing was moved." }
        }
    }

    private var headline: String {
        if showOutside { return "Running in Terminal. Live view, read only." }
        if session.isRunning, let s = session.startedAt {
            return "Session started \(s.formatted(date: .omitted, time: .shortened)). It stays open after the run."
        }
        if let e = session.endedAt { return "Session ended \(e.formatted(date: .omitted, time: .shortened))." }
        return "Interactive job-hunt session"
    }
}

struct OutsideTranscript: View {
    let entries: [OutsideSession.Entry]

    var body: some View {
        if entries.isEmpty {
            Text("Waiting for the session's first message.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(entries) { row($0).id($0.id) }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo(entries.last?.id, anchor: .bottom) }
                }
                .onChange(of: entries.last?.id) { _, id in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            .background(Theme.base)
        }
    }

    private static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    @ViewBuilder private func row(_ e: OutsideSession.Entry) -> some View {
        switch e.kind {
        case .user:
            VStack(alignment: .leading, spacing: 4) {
                Text("You").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(e.text).lineLimit(6).textSelection(.enabled)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .padding(.top, 8)
        case .text:
            Text(Self.markdown(e.text)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        case .tool:
            Label(e.text, systemImage: "chevron.right")
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.tail)
                .help(e.text)
        }
    }
}
