import SwiftUI

struct ReportsView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: String?
    @State private var text = ""

    var body: some View {
        HSplitView {
            List(model.reports, selection: $selection) { r in
                Text(r.day == model.day ? "Today" : Lagos.longDay(r.day)).tag(r.day)
            }
            .frame(minWidth: 170, idealWidth: 190, maxWidth: 260)

            Group {
                if text.isEmpty {
                    Text(model.reports.isEmpty ? "No reports yet." : "Select a report.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView { MarkdownView(text: text).padding(24).frame(maxWidth: 820, alignment: .leading) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minWidth: 400)
        }
        .onAppear { if selection == nil { selection = model.reports.first?.day }; load() }
        .onChange(of: selection) { load() }
        .onChange(of: model.reports) { load() }
    }

    private func load() {
        guard let s = selection, let r = model.reports.first(where: { $0.day == s }) else { text = ""; return }
        text = (try? String(contentsOf: r.url, encoding: .utf8)) ?? ""
    }
}

/// Renders the block markdown the job-hunt reports use: headings, bullets, quotes, paragraphs.
struct MarkdownView: View {
    let text: String

    enum Block: Hashable { case h(Int, String), bullet(Int, String), quote(String), para(String), rule }

    var blocks: [Block] {
        var out: [Block] = [], para: [String] = []
        func flush() { if !para.isEmpty { out.append(.para(para.joined(separator: " "))); para = [] } }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if line == "---" || line == "***" { flush(); out.append(.rule); continue }
            if line.hasPrefix("#") {
                let n = line.prefix { $0 == "#" }.count
                flush(); out.append(.h(n, line.dropFirst(n).trimmingCharacters(in: .whitespaces))); continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                let indent = raw.prefix { $0 == " " }.count / 2
                flush(); out.append(.bullet(indent, String(line.dropFirst(2)))); continue
            }
            if line.hasPrefix(">") {
                flush(); out.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces))); continue
            }
            para.append(line)
        }
        flush()
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .h(let n, let s):
                    inline(s).font(n == 1 ? .title.weight(.semibold) : n == 2 ? .title3.weight(.semibold) : .headline)
                        .padding(.top, n == 1 ? 0 : 12)
                case .bullet(let lvl, let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary)
                        inline(s)
                    }.padding(.leading, CGFloat(lvl) * 16)
                case .quote(let s):
                    inline(s).foregroundStyle(.secondary)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 3) }
                case .para(let s): inline(s)
                case .rule: Divider()
                }
            }
        }
        .textSelection(.enabled)
        .lineSpacing(2)
    }

    private func inline(_ s: String) -> Text {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let a = try? AttributedString(markdown: s, options: opts) { return Text(a) }
        return Text(s)
    }
}
