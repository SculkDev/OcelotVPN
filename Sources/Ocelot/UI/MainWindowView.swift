import OcelotKit
import SwiftUI

enum MainTab: String, Hashable, CaseIterable {
    case connection, log, settings, about

    var title: String {
        switch self {
        case .connection: return "Connection"
        case .log:        return "Activity log"
        case .settings:   return "Settings"
        case .about:      return "About"
        }
    }

    var icon: String {
        switch self {
        case .connection: return "bolt.horizontal.circle"
        case .log:        return "text.alignleft"
        case .settings:   return "gearshape"
        case .about:      return "heart"
        }
    }
}

/// The full window: profiles on the left, everything else on the right.
struct MainWindowView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)
            Divider().overlay(Palette.stroke)
            detail
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 700, minHeight: 540)
        .background(Palette.surface)
        .sheet(item: $model.pendingPrompt) { prompt in
            PromptSheet(prompt: prompt,
                        onSubmit: { model.answerPrompt(prompt, with: $0) },
                        onTrust: { model.trustCertificate(prompt, remember: $0) },
                        onCancel: model.cancelPrompt)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Mascot(mood: Mascot.Mood(stage: model.stage,
                                         awaitingPrompt: model.pendingPrompt != nil),
                       size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Ocelot")
                        .font(.ocelot(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text(model.stage.label)
                        .font(.ocelotCaption)
                        .foregroundStyle(model.stage.tint)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    SectionLabel(text: "Profiles")
                        .padding(.horizontal, 12)

                    ForEach(model.profiles) { profile in
                        SidebarProfileRow(
                            profile: profile,
                            isSelected: profile.id == model.selectedProfileID
                                && model.requestedTab == .connection,
                            isActive: profile.id == model.activeProfileID,
                            stage: model.stage
                        ) {
                            model.selectedProfileID = profile.id
                            model.requestedTab = .connection
                        }
                        .contextMenu {
                            Button("Connect") { model.connect(profile) }
                                .disabled(model.stage != .idle && model.stage != .failed)
                            Button("Duplicate") { model.duplicate(profile) }
                            Divider()
                            Button("Delete", role: .destructive) { model.delete(profile) }
                        }
                    }

                    GhostButton(title: "New profile", icon: "plus.circle.fill",
                                tint: Palette.accent) {
                        _ = model.addProfile()
                        model.requestedTab = .connection
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                }
                .padding(.vertical, 4)
            }

            Divider().overlay(Palette.stroke)

            VStack(spacing: 2) {
                ForEach([MainTab.log, .settings, .about], id: \.self) { tab in
                    SidebarNavRow(tab: tab, isSelected: model.requestedTab == tab) {
                        model.requestedTab = tab
                    }
                }
            }
            .padding(6)
        }
        .background(Palette.card.opacity(0.6))
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch model.requestedTab {
        case .connection: ConnectionPane()
        case .log:        LogConsoleView()
        case .settings:   SettingsPane()
        case .about:      AboutPane()
        }
    }
}

private struct SidebarProfileRow: View {
    let profile: Profile
    let isSelected: Bool
    let isActive: Bool
    let stage: VPNStage
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(profile.emoji).font(.system(size: 13))
                VStack(alignment: .leading, spacing: 0) {
                    Text(profile.displayName)
                        .font(.ocelot(12.5, isSelected ? .semibold : .regular))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(profile.proto.shortName)
                        .font(.ocelotCaption)
                        .foregroundStyle(Palette.inkFaint)
                }
                Spacer(minLength: 0)
                if isActive {
                    PulseDot(color: stage.tint, active: stage.isBusy, size: 6)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusSmall, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft
                          : (hovering ? Palette.cardHover : .clear))
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .padding(.horizontal, 8)
    }
}

private struct SidebarNavRow: View {
    let tab: MainTab
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14)
                Text(tab.title).font(.ocelotLabel)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Palette.accent : Palette.inkSoft)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusSmall, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft
                          : (hovering ? Palette.cardHover : .clear))
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
