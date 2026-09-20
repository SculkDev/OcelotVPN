import OcelotKit
import SwiftUI

/// Shown whenever openconnect asks a question mid-login: a second password, a
/// one-time code, a group choice, or an untrusted server certificate.
struct PromptSheet: View {
    let prompt: PromptRequest
    let onSubmit: (String) -> Void
    let onTrust: (Bool) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @State private var choice = ""
    @State private var rememberCertificate = true
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Mascot(mood: prompt.kind == .certTrust ? .curious : .waving, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.ocelotHeadline)
                        .foregroundStyle(Palette.ink)
                    Text(subtitle)
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if !prompt.context.isEmpty { serverMessage }

            field

            HStack(spacing: 8) {
                GhostButton(title: "Cancel", icon: "xmark") { onCancel() }
                Spacer()
                ChunkyButton(title: primaryTitle,
                             icon: prompt.kind == .certTrust ? "lock.shield" : "arrow.right",
                             tint: prompt.kind == .certTrust ? Palette.accent : Palette.mint) {
                    submit()
                }
                .frame(width: 150)
            }
        }
        .padding(18)
        .frame(width: 400)
        .background(Palette.surface)
        .onAppear {
            choice = prompt.choices.first ?? ""
            fieldFocused = true
        }
    }

    /// Whatever the VPN server said alongside the question — its login banner,
    /// instructions for the token, or why the last attempt was rejected.
    private var serverMessage: some View {
        Card(padding: 10, tint: looksLikeRejection ? Palette.coralSoft : Palette.card) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: looksLikeRejection
                          ? "exclamationmark.bubble.fill" : "bubble.left.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text("FROM THE SERVER")
                        .font(.ocelotCaption)
                        .tracking(0.6)
                }
                .foregroundStyle(looksLikeRejection ? Palette.coral : Palette.inkFaint)

                ForEach(Array(prompt.context.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.ocelotBody)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var looksLikeRejection: Bool {
        let joined = prompt.context.joined(separator: " ").lowercased()
        return ["fail", "invalid", "incorrect", "denied", "wrong", "expired",
                "locked", "rejected"].contains { joined.contains($0) }
    }

    @ViewBuilder
    private var field: some View {
        switch prompt.kind {
        case .secret:
            SecureField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.ocelotBody)
                .focused($fieldFocused)
                .onSubmit(submit)

        case .text:
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.ocelotBody)
                .focused($fieldFocused)
                .onSubmit(submit)

        case .choice:
            Picker("", selection: $choice) {
                ForEach(prompt.choices, id: \.self) { Text($0).font(.ocelotBody) }
            }
            .labelsHidden()
            .pickerStyle(.menu)

        case .certTrust:
            VStack(alignment: .leading, spacing: 8) {
                if let pin = prompt.certPin {
                    Card(padding: 9, tint: Palette.accentSoft) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("CERTIFICATE FINGERPRINT")
                                .font(.ocelotCaption)
                                .foregroundStyle(Palette.inkSoft)
                            Text(pin)
                                .font(.ocelotMono)
                                .foregroundStyle(Palette.ink)
                                .textSelection(.enabled)
                                .lineLimit(3)
                        }
                    }
                }
                Toggle(isOn: $rememberCertificate) {
                    Text("Trust this certificate for this profile from now on")
                        .font(.ocelotBody)
                }
                .toggleStyle(.checkbox)
                Text("Only accept it if the fingerprint matches what your VPN "
                     + "administrator published.")
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var title: String {
        switch prompt.kind {
        case .certTrust: return "Unrecognised server certificate"
        case .choice:    return "Pick a login group"
        case .secret:    return "One more secret, please"
        case .text:      return "The server is asking"
        }
    }

    /// openconnect's raw label, cleaned of the trailing punctuation it uses to
    /// cue a terminal prompt. The certificate prompt is phrased for a terminal
    /// ("enter 'yes' to accept"), which makes no sense next to a button.
    private var subtitle: String {
        if prompt.kind == .certTrust {
            return "This server's certificate isn't one your Mac already trusts. "
                 + "Check the fingerprint before you continue."
        }
        var label = prompt.label
        if prompt.kind == .choice, let bracket = label.lastIndex(of: "[") {
            label = String(label[label.startIndex..<bracket])
        }
        label = label.trimmingCharacters(in: CharacterSet(charactersIn: " :?"))
        return label.isEmpty ? "Enter a value to continue." : label
    }

    private var primaryTitle: String {
        prompt.kind == .certTrust ? "Trust & connect" : "Continue"
    }

    private func submit() {
        switch prompt.kind {
        case .certTrust:
            onTrust(rememberCertificate)
        case .choice:
            onSubmit(choice)
        case .text, .secret:
            onSubmit(text)
        }
    }
}
