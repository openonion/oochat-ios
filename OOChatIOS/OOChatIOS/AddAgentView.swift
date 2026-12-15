import SwiftUI
import SharedCore

struct AddAgentView: View {
    @Bindable var agent: AgentModel
    let existingAddresses: [String]
    let onAdded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var connectionTask: Task<Void, Never>?
    @State private var added = false
    @State private var validationError: String?

    var body: some View {
        NavigationStack {
//<<<<<<< HEAD
            Section {
                if agent.needsInvite {
                    InviteView(agent: agent)
                } else {
                    Form {
                        Section {
                            TextField("Paste or type the agent address", text: $agent.address)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .disabled(agent.state != .disconnected)
                                .accessibilityIdentifier("agentAddress")
                            QRScanButton { address in
                                agent.address = address
                                connect()
                            } onError: { message in
                                validationError = message
                            }
                            .disabled(agent.state != .disconnected)
                        } header: {
                            Text("Agent")
                        } footer: {
                            VStack(alignment: .leading) {
                                Text("Connect once to add this agent to your list").font(.callout).foregroundStyle(.secondary)
                                if let message = validationError ?? agent.error { ErrorBanner(message: message) }
                                if agent.state != .disconnected {
                                    HStack {
                                        ProgressView()
                                        Text(agent.status)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add Agent").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(agent.needsInvite ? "Back" : "Cancel") {
                        cancel()
                    }
                }
                
                if (!agent.needsInvite) {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Connect") {
                            let address = agent.address.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !existingAddresses.contains(address) else { validationError = "This agent is already in your list."; return }
                            guard address.count == 66, address.hasPrefix("0x"), address.dropFirst(2).allSatisfy({ $0.isHexDigit }) else {
                                validationError = "Enter a valid 0x address with 64 hexadecimal characters."; return
                            }
                            validationError = nil
                            connectionTask = Task { await agent.connect() }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { ConnectionStatus(agent: agent) }
        }
        .interactiveDismissDisabled()
        .onChange(of: agent.state) { _, _ in
            if agent.online && !added { added = true; onAdded() }
        }
        .onDisappear { if !added { connectionTask?.cancel(); Task { await agent.disconnect() } } }
    }
    /// Checks the address and connects. Used by both the Connect button and QR scanning.
    private func connect() {
        let address = agent.address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !existingAddresses.contains(where: { $0.lowercased() == address }) else { validationError = "This agent is already in your list."; return }
        guard address.count == 66, address.hasPrefix("0x"), address.dropFirst(2).allSatisfy({ $0.isHexDigit }) else {
            validationError = "Enter a valid 0x address with 64 hexadecimal characters."; return
        }
        validationError = nil
        agent.address = address
        connectionTask = Task { await agent.connect() }
    }
    private func cancel() { connectionTask?.cancel(); Task { await agent.disconnect() }; dismiss() }
}

struct InviteView: View {
    let agent: AgentModel
    @State private var code = ""
    @State private var submitted = false
    var body: some View {
        Form {
            Section {
                SecureField("Enter invitation code", text: $code)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(submitted)
            } header: {
                Text("Invitation Required")
            } footer: {
                VStack(alignment: .leading) {
                    Text("Ask the agent owner for an invitation code. This device’s identity will be saved in Keychain.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let error = agent.error { ErrorBanner(message: error) }
                }
            }
            .onChange(of: agent.error) { _, error in if error != nil { submitted = false } }
        }.navigationTitle("Add Agent").navigationBarTitleDisplayMode(.inline)
        .toolbar{
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submitted = true
                        Task { await agent.verify(code); code = "" }
                    } label: { Text(submitted ? "Verifying…" : "Submit") }
                }
            }
        
    }
}

#Preview { AddAgentView(agent: AgentModel(), existingAddresses: []) {} }
