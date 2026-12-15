import SharedCore
import SwiftUI
import UIKit

extension KeychainIdentityStore {
    /// The single place that names this app's identity in Keychain.
    static let iosClient = KeychainIdentityStore(service: "ai.openonion.OOChatIOS")
}

/// Settings section for F15CCAKE-19: export this iPhone's identity and import one from another device.
struct IdentitySettingsView: View {
    /// Called after a new identity is saved, so agents can reconnect with it.
    let onImported: () -> Void

    @State private var address = ""
    @State private var importText = ""
    @State private var confirmingExport = false
    @State private var confirmingImport = false
    @State private var copied = false
    @State private var errorMessage: String?

    private static let invalidFormat = "That doesn't look like an exported identity. It should start with oo-identity:"

    var body: some View {
        Section {
            if !address.isEmpty {
                Text(address)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
            }
            Button(copied ? "Copied" : "Export identity…") { confirmingExport = true }
            TextField("Paste an exported identity (oo-identity:…)", text: $importText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Import…", action: checkImportText)
                .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let errorMessage { ErrorBanner(message: errorMessage) }
        } header: {
            Text("Your identity")
        } footer: {
            Text("Use the same identity on your iPhone and Mac so agents recognise you on both.")
        }
        .onAppear(perform: loadAddress)
        .confirmationDialog("Export your identity?", isPresented: $confirmingExport, titleVisibility: .visible) {
            Button("Copy to Clipboard") { exportIdentity() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This text works like a password. Anyone who has it can act as you with your agents. Only paste it on your own devices.")
        }
        .confirmationDialog("Replace this iPhone's identity?", isPresented: $confirmingImport, titleVisibility: .visible) {
            Button("Replace Identity", role: .destructive) { importIdentity() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This iPhone will use the imported identity from now on and reconnect to your agents.")
        }
    }

    private func loadAddress() {
        do { address = try KeychainIdentityStore.iosClient.loadOrCreate().address }
        catch { errorMessage = "Couldn't access your saved keys in Keychain." }
    }

    private func exportIdentity() {
        do {
            let text = try KeychainIdentityStore.iosClient.loadOrCreate().exportString()
            // Expires from the clipboard after 2 minutes; never shared to other devices by default.
            UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: text]],
                                          options: [.expirationDate: Date().addingTimeInterval(120)])
            errorMessage = nil
            copied = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                copied = false
            }
        } catch {
            errorMessage = "Couldn't access your saved keys in Keychain."
        }
    }

    /// Check the format first, so the user is only asked to confirm a valid identity.
    private func checkImportText() {
        do {
            _ = try AgentIdentity(exportString: importText)
            errorMessage = nil
            confirmingImport = true
        } catch {
            errorMessage = Self.invalidFormat
        }
    }

    private func importIdentity() {
        do {
            let identity = try AgentIdentity(exportString: importText)
            try KeychainIdentityStore.iosClient.replace(with: identity)
            importText = ""
            errorMessage = nil
            address = identity.address
            onImported()
        } catch AgentIdentityError.invalidExportFormat {
            errorMessage = Self.invalidFormat
        } catch {
            errorMessage = "Couldn't save the identity to Keychain."
        }
    }
}
