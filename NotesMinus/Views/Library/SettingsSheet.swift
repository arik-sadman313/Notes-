import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var store: LibraryStore
    @ObservedObject var security: SecurityManager

    @Environment(\.dismiss) private var dismiss

    @State private var showingSetPasscode = false
    @State private var showingVerifyPasscode = false
    @State private var verifyPurpose: VerifyPurpose = .change
    @State private var passcodeDraft = ""
    @State private var passcodeConfirm = ""
    @State private var verifyInput = ""
    @State private var statusMessage: String?

    private enum VerifyPurpose {
        case change
        case clear
    }

    var body: some View {
        NavigationStack {
            Form {
                defaultPageSection
                appearanceSection
                canvasInputSection
                securitySection
                aboutSection
            }
            .navigationTitle("Preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Set Passcode", isPresented: $showingSetPasscode) {
                SecureField("New Passcode", text: $passcodeDraft)
                SecureField("Confirm Passcode", text: $passcodeConfirm)
                Button("Save") {
                    let trimmed = passcodeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        statusMessage = "Passcode cannot be empty."
                        return
                    }
                    guard trimmed == passcodeConfirm.trimmingCharacters(in: .whitespacesAndNewlines) else {
                        statusMessage = "Passcodes did not match."
                        return
                    }
                    security.setPasscode(trimmed)
                    statusMessage = "Document passcode updated."
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Verify Current Passcode", isPresented: $showingVerifyPasscode) {
                SecureField("Current Passcode", text: $verifyInput)
                Button("Verify") {
                    guard security.verifyPasscode(verifyInput) else {
                        statusMessage = "Incorrect current passcode."
                        return
                    }
                    switch verifyPurpose {
                    case .change:
                        passcodeDraft = ""
                        passcodeConfirm = ""
                        showingSetPasscode = true
                    case .clear:
                        security.clearPasscode()
                        statusMessage = "Passcode removed."
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Notice", isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private var defaultPageSection: some View {
        Section("Default Page Preferences") {
            Picker("Default Template", selection: $store.preferences.defaultTemplate) {
                ForEach(PaperTemplate.allCases) { tpl in
                    Label(tpl.displayName, systemImage: tpl.systemImage).tag(tpl)
                }
            }

            Picker("Default Paper Theme", selection: $store.preferences.defaultTheme) {
                ForEach(PaperTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }

            Picker("Default Orientation", selection: $store.preferences.defaultOrientation) {
                ForEach(PageOrientation.allCases) { orient in
                    Text(orient.displayName).tag(orient)
                }
            }
        }
    }

    @ViewBuilder
    private var appearanceSection: some View {
        Section("Appearance & Toolbar") {
            Picker("App Accent Theme", selection: $store.preferences.accentTheme) {
                ForEach(AppAccentTheme.allCases) { theme in
                    Label(theme.displayName, systemImage: "paintpalette.fill")
                        .tint(Color(UIColor(hex: theme.colorHex)))
                        .tag(theme)
                }
            }

            Picker("Toolbar Dock Position", selection: $store.preferences.dockPosition) {
                ForEach(DockPosition.allCases) { pos in
                    Label(pos.displayName, systemImage: pos.systemImage).tag(pos)
                }
            }

            Toggle("Show Quick Color & Size Bar", isOn: $store.preferences.showQuickColorBar)

            FavoriteSwatchesEditor(colors: $store.preferences.favoriteColorHexes)
                .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var canvasInputSection: some View {
        Section("Canvas & Input") {
            Picker("Page Scroll Direction", selection: $store.preferences.scrollDirection) {
                ForEach(ScrollDirectionMode.allCases) { mode in
                    Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                }
            }

            Toggle("Allow Finger Drawing by Default", isOn: $store.preferences.defaultAllowsFingerDrawing)
        }
    }

    @ViewBuilder
    private var securitySection: some View {
        Section {
            HStack {
                Label("Document Passcode", systemImage: security.hasPasscode ? "lock.fill" : "lock.open")
                Spacer()
                Text(security.hasPasscode ? "Configured" : "Not Set")
                    .foregroundStyle(.secondary)
            }

            if security.hasPasscode {
                Button("Change Passcode") {
                    verifyPurpose = .change
                    verifyInput = ""
                    showingVerifyPasscode = true
                }

                Button("Remove Passcode", role: .destructive) {
                    verifyPurpose = .clear
                    verifyInput = ""
                    Task {
                        if await security.authenticateWithBiometrics() {
                            security.clearPasscode()
                            statusMessage = "Passcode removed."
                        } else {
                            showingVerifyPasscode = true
                        }
                    }
                }
            } else {
                Button("Set Document Passcode") {
                    passcodeDraft = ""
                    passcodeConfirm = ""
                    showingSetPasscode = true
                }
            }
        } header: {
            Text("Security & Lock")
        } footer: {
            Text("Locked notebooks require Face ID / Touch ID or your document passcode before opening or removing the lock.")
        }
    }

    @ViewBuilder
    private var aboutSection: some View {
        Section("About") {
            HStack {
                Text("App")
                Spacer()
                Text("Notes-")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("Version")
                Spacer()
                Text("2.5.5")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FavoriteSwatchesEditor: View {
    @Binding var colors: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Favorite Ink Swatches")
                    .font(.subheadline)
                Spacer()
                Button("Reset") {
                    colors = AppPreferences.defaultFavoriteColors
                }
                .font(.caption.weight(.medium))
            }

            HStack(spacing: 8) {
                ForEach(colors.indices, id: \.self) { idx in
                    ColorPicker("", selection: colorBinding(at: idx), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 28, height: 28)
                }
            }
        }
    }

    private func colorBinding(at index: Int) -> Binding<Color> {
        Binding(
            get: { Color(UIColor(hex: colors[index])) },
            set: { newColor in
                guard colors.indices.contains(index) else { return }
                colors[index] = UIColor(newColor).hexString
            }
        )
    }
}
