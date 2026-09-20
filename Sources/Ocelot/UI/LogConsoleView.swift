import OcelotKit
import SwiftUI

/// Live openconnect output. This is where you end up when something breaks, so
/// it stays plain: filter, search, copy.
struct LogConsoleView: View {
    @EnvironmentObject private var model: AppModel

    @State private var search = ""
    @State private var minimumLevel: Filter = .all
    @State private var autoScroll = true

    enum Filter: String, CaseIterable {
        case all, info, problems

        var title: String {
            switch self {
            case .all:      return "Everything"
            case .info:     return "Info & up"
            case .problems: return "Problems"
            }
        }

        func admits(_ level: LogEntry.Level) -> Bool {
            switch self {
            case .all:      return true
            case .info:     return level != .debug
            case .problems: return level == .warning || level == .error
            }
        }
    }

    private var entries: [LogEntry] {
        model.logs.filter { entry in
            minimumLevel.admits(entry.level)
                && (search.isEmpty
                    || entry.text.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(Palette.stroke)
            content
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $minimumLevel) {
                ForEach(Filter.allCases, id: \.self) { Text($0.title).font(.ocelotLabel) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 250)

            TextField("Search", text: $search)
                .textFieldStyle(.roundedBorder)
                .font(.ocelotBody)
                .frame(maxWidth: 200)

            Spacer()

            Toggle(isOn: $autoScroll) {
                Text("Follow").font(.ocelotLabel)
            }
            .toggleStyle(.checkbox)

            GhostButton(title: "Copy", icon: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.logText(), forType: .string)
            }
            GhostButton(title: "Save…", icon: "square.and.arrow.down") { exportLog() }
        }
        .padding(10)
    }

    @ViewBuilder
    private var content: some View {
        if entries.isEmpty {
            VStack(spacing: 8) {
                Mascot(mood: .sleepy, size: 74)
                Text(model.logs.isEmpty ? "Nothing logged yet" : "No lines match")
                    .font(.ocelotHeadline)
                    .foregroundStyle(Palette.inkSoft)
                if model.logs.isEmpty {
                    Text("Connect to a profile and openconnect's output shows up here.")
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.inkFaint)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            LogLine(entry: entry)
                                .id(entry.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .background(Palette.surface)
                .onChange(of: model.logs.count) { _, _ in
                    guard autoScroll, let last = entries.last else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func exportLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ocelot-log.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? model.logText().write(to: url, atomically: true, encoding: .utf8)
    }
}

private struct LogLine: View {
    let entry: LogEntry

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var color: Color {
        switch entry.level {
        case .error:   return Palette.coral
        case .warning: return Palette.accent
        case .debug:   return Palette.inkFaint
        case .info:    return Palette.ink
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Self.formatter.string(from: entry.date))
                .font(.ocelotMono)
                .foregroundStyle(Palette.inkFaint)
            Circle()
                .fill(color.opacity(entry.level == .info ? 0.35 : 1))
                .frame(width: 5, height: 5)
                .padding(.top, 4)
            if entry.source == .server {
                Text("server")
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.lavender)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Palette.lavender.opacity(0.15))
                    }
            }
            Text(entry.text)
                .font(.ocelotMono)
                .foregroundStyle(entry.source == .server ? Palette.ink : color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
    }
}
