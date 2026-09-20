import OcelotKit
import SwiftUI

/// Editor for one profile. Edits are applied as you type — there is no Save
/// button to forget about — while secrets are written to the keychain only when
/// you commit the field.
struct ProfileEditorView: View {
    @EnvironmentObject private var model: AppModel

    @State private var draft: Profile
    @State private var password: String = ""
    @State private var tokenSecret: String = ""
    @State private var extraArgumentsText: String = ""
    @State private var showDeleteConfirm = false
    @State private var showAdvanced = false

    init(profile: Profile) {
        _draft = State(initialValue: profile)
        _extraArgumentsText = State(initialValue: profile.extraArguments.joined(separator: " "))
    }

    var body: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 13) {
                header
                Divider().overlay(Palette.stroke)
                connectionFields
                Divider().overlay(Palette.stroke)
                credentialFields
                advancedSection
            }
        }
        .onAppear {
            password = Keychain.get(draft.id, kind: .password) ?? ""
            tokenSecret = Keychain.get(draft.id, kind: .tokenSecret) ?? ""
        }
        .onChange(of: draft) { _, updated in model.update(updated) }
        .confirmationDialog("Delete \(draft.displayName)?",
                            isPresented: $showDeleteConfirm) {
            Button("Delete profile", role: .destructive) {
                model.delete(draft)
            }
        } message: {
            Text("Its saved password and token secret are removed from the keychain too.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(Profile.emojiChoices, id: \.self) { emoji in
                    Button(emoji) { draft.emoji = emoji }
                }
            } label: {
                Text(draft.emoji)
                    .font(.system(size: 20))
                    .frame(width: 38, height: 38)
                    .background {
                        RoundedRectangle(cornerRadius: Metrics.radiusSmall)
                            .fill(Palette.accentSoft)
                    }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 44)
            .help("Pick an icon")

            VStack(alignment: .leading, spacing: 2) {
                TextField("Profile name", text: $draft.name)
                    .textFieldStyle(.plain)
                    .font(.ocelot(16, .semibold))
                    .foregroundStyle(Palette.ink)
                Text("Profile settings")
                    .font(.ocelotCaption)
                    .foregroundStyle(Palette.inkFaint)
            }

            Spacer(minLength: 0)

            GhostButton(title: "Duplicate", icon: "plus.square.on.square") {
                model.duplicate(draft)
            }
            GhostButton(title: "Delete", icon: "trash", tint: Palette.coral) {
                showDeleteConfirm = true
            }
        }
    }

    // MARK: - Fields

    private var connectionFields: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: "Server")

            FieldRow(label: "Address", hint: "vpn.example.com") {
                TextField("vpn.example.com", text: $draft.server)
                    .textFieldStyle(.roundedBorder)
                    .font(.ocelotBody)
            }

            FieldRow(label: "Protocol") {
                Picker("", selection: $draft.proto) {
                    ForEach(VPNProtocol.allCases, id: \.self) { proto in
                        Text(proto.displayName).font(.ocelotBody)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            FieldRow(label: "Auth group", hint: "optional") {
                TextField("optional", text: $draft.authgroup)
                    .textFieldStyle(.roundedBorder)
                    .font(.ocelotBody)
            }
        }
    }

    private var credentialFields: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: "Sign-in")

            FieldRow(label: "Username", hint: "optional") {
                TextField("optional", text: $draft.username)
                    .textFieldStyle(.roundedBorder)
                    .font(.ocelotBody)
            }

            FieldRow(label: "Password",
                     hint: draft.hasSavedPassword ? "saved in keychain" : "asked each time") {
                SecureField(draft.hasSavedPassword ? "••••••••" : "leave empty to be asked",
                            text: $password)
                    .textFieldStyle(.roundedBorder)
                    .font(.ocelotBody)
                    .onSubmit(savePassword)
                    .onChange(of: password) { _, _ in savePasswordDebounced() }
            }

            FieldRow(label: "Token") {
                Picker("", selection: $draft.tokenMode) {
                    ForEach(TokenMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).font(.ocelotBody)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            if draft.tokenMode != .none {
                FieldRow(label: "Token secret", hint: "base32 or otpauth:// URI") {
                    SecureField("secret", text: $tokenSecret)
                        .textFieldStyle(.roundedBorder)
                        .font(.ocelotBody)
                        .onSubmit(saveTokenSecret)
                        .onChange(of: tokenSecret) { _, _ in saveTokenSecretDebounced() }
                }
            }
        }
    }

    // MARK: - Advanced

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { showAdvanced.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: showAdvanced ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                    Text("Advanced")
                        .font(.ocelotCaption)
                        .tracking(0.7)
                    Spacer()
                }
                .foregroundStyle(Palette.inkFaint)
            }
            .buttonStyle(.plain)

            if showAdvanced {
                VStack(alignment: .leading, spacing: 9) {
                    Toggle(isOn: $draft.disableDTLS) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Disable UDP (DTLS/ESP)").font(.ocelotBody)
                            Text("Slower, but survives networks that block UDP.")
                                .font(.ocelotCaption)
                                .foregroundStyle(Palette.inkFaint)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    FieldRow(label: "DNS", hint: "name resolution") {
                        VStack(alignment: .leading, spacing: 3) {
                            Picker("", selection: $draft.dnsMode) {
                                ForEach(DNSMode.allCases, id: \.self) { mode in
                                    Text(mode.displayName).font(.ocelotBody)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            Text(draft.dnsMode == .automatic
                                 ? "The VPN resolver only covers the domain the server "
                                 + "pushes; other internal names fall back to your normal DNS."
                                 : "Every lookup goes to the VPN's resolver while connected.")
                                .font(.ocelotCaption)
                                .foregroundStyle(Palette.inkFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    FieldRow(label: "Extra flags", hint: "passed to openconnect") {
                        TextField("--os=mac-intel --no-http-keepalive",
                                  text: $extraArgumentsText)
                            .textFieldStyle(.roundedBorder)
                            .font(.ocelotMono)
                            .onSubmit(commitExtraArguments)
                            .onChange(of: extraArgumentsText) { _, _ in commitExtraArguments() }
                    }

                    if !draft.trustedCerts.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            SectionLabel(text: "Trusted certificates")
                            ForEach(draft.trustedCerts, id: \.self) { pin in
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(Palette.mint)
                                    Text(pin)
                                        .font(.ocelotMono)
                                        .foregroundStyle(Palette.inkSoft)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 4)
                                    GhostButton(icon: "xmark", tint: Palette.inkFaint) {
                                        draft.trustedCerts.removeAll { $0 == pin }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Secrets

    @State private var passwordSaveTask: DispatchWorkItem?

    private func savePasswordDebounced() {
        passwordSaveTask?.cancel()
        let task = DispatchWorkItem { savePassword() }
        passwordSaveTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: task)
    }

    private func savePassword() {
        Keychain.set(password, for: draft.id, kind: .password)
        draft.hasSavedPassword = !password.isEmpty
    }

    @State private var tokenSaveTask: DispatchWorkItem?

    private func saveTokenSecretDebounced() {
        tokenSaveTask?.cancel()
        let task = DispatchWorkItem { saveTokenSecret() }
        tokenSaveTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: task)
    }

    private func saveTokenSecret() {
        Keychain.set(tokenSecret, for: draft.id, kind: .tokenSecret)
        draft.hasSavedTokenSecret = !tokenSecret.isEmpty
    }

    private func commitExtraArguments() {
        draft.extraArguments = extraArgumentsText
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty }
    }
}

/// Label on the left, control on the right — the shape every form row uses.
struct FieldRow<Content: View>: View {
    var label: String
    var hint: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(label)
                    .font(.ocelotLabel)
                    .foregroundStyle(Palette.inkSoft)
                if let hint {
                    Text(hint)
                        .font(.ocelotCaption)
                        .foregroundStyle(Palette.inkFaint)
                }
            }
            .frame(width: 96, alignment: .trailing)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
