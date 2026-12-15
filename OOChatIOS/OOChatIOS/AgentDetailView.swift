import SwiftUI
import SharedCore
import UIKit

struct AgentDetailView: View {
    let agent: AgentModel
    var startsNewChat = false
    @State private var tab = "chat"
    @State private var hasOpenedControlCenter = false
    @State private var started = false
    @State private var connectionTask: Task<Void, Never>?
    @State private var verifying = false
    @State private var showingHistory = false
    @State private var showingWorkRooms = false
    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                Text("Chat").tag("chat"); Text("Control Center").tag("control")
            }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 12)
            ZStack {
                if tab == "control" || hasOpenedControlCenter {
                    ControlView(agent: agent) { id in
                        tab = "chat"
                        started = true
                        Task { await agent.openSession(id) }
                    }
                    .opacity(tab == "control" ? 1 : 0)
                    .allowsHitTesting(tab == "control")
                    .accessibilityHidden(tab != "control")
                }
                if tab == "chat" { chatContent }
            }
            .onChange(of: tab) {
                if tab == "control" { hasOpenedControlCenter = true }
            }
        }
        .navigationTitle(agent.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingWorkRooms = true } label: {
                    Label("Work Rooms", systemImage: "terminal")
                }
                .accessibilityIdentifier("workRoomsButton")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingHistory = true } label: {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("New chat", systemImage: "square.and.pencil") {
                        connectionTask = Task { await startNewChat() }
                    }
                    .disabled(agent.state == .working)
                    if agent.state == .disconnected {
                        Button("Reconnect", systemImage: "arrow.clockwise") { connectionTask = Task { await agent.connect() } }
                    } else {
                        Button("Disconnect", systemImage: "network.slash") { connectionTask?.cancel(); Task { await agent.disconnect() } }
                    }
                    if agent.needsInvite { Button("Verify access", systemImage: "lock.shield") { verifying = true } }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task {
            if startsNewChat && !started { await startNewChat() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { ConnectionStatus(agent: agent) }
        .sheet(isPresented: $showingWorkRooms) {
            NavigationStack {
                WorkRoomListView(agent: agent)
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingWorkRooms = false }
                    } }
            }
        }
        .sheet(isPresented: $showingHistory) {
            NavigationStack {
                ChatHistoryView(sessions: agent.historySessions,
                                hiddenSessionIDs: agent.hiddenSessionIDs,
                                setHidden: { agent.setSessionHidden($0, hidden: $1) },
                                delete: { try await agent.deleteSessionLocally($0) },
                                currentSessionID: agent.currentSessionID,
                                isLoading: agent.loadingHistory,
                                message: agent.historyError,
                                refresh: { await agent.refreshHistory() },
                                open: { session in
                                    showingHistory = false
                                    started = true
                                    Task { await agent.openSession(session.id) }
                                })
                    .navigationTitle("Past chats").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingHistory = false }
                    } }
            }
        }
        .onAppear { verifying = agent.needsInvite }
        .onChange(of: agent.needsInvite) { _, needed in verifying = needed }
        .sheet(isPresented: $verifying) {
            NavigationStack {
                ScrollView { InviteView(agent: agent).padding(24) }
                    .navigationTitle("Verify access").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { connectionTask?.cancel(); Task { await agent.disconnect() }; verifying = false }
                    } }
            }.interactiveDismissDisabled()
        }
    }

    private func startNewChat() async {
        tab = "chat"
        started = true
        await agent.startNewChat()
    }

    @ViewBuilder
    private var chatContent: some View {
        if !started && agent.messages.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(agent.name).font(.custom(OOChatStyle.titleFont, size: 35))
                    if let error = agent.error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
                    Text("Your messages will be sent to this agent.").foregroundStyle(.secondary)
                    Button { started = true } label: { Text("Start conversation").frame(maxWidth: .infinity).padding(.vertical, 6) }
                    .buttonStyle(.borderedProminent).disabled(!agent.online)
                    Button("Open Control Center") { tab = "control" }.frame(maxWidth: .infinity).tint(OOChatStyle.green)
                }.padding(24)
            }
        } else {
            ChatView(agent: agent, showDetails: { tab = "control" })
        }
    }
}

struct ControlView: View {
    let agent: AgentModel
    /// Opens a past chat in the Chat tab.
    var openChat: (String) -> Void = { _ in }
    @State private var showIdentityDetails = false
    @State private var showQRCode = false
    @State private var isCopied = false

    var body: some View {
        ControlCenterPanel(agent: ControlCenterPanel.Agent(
            id: agent.id, name: agent.name, status: agent.status, address: agent.address,
            ownerLabel: agent.presence.ownerLabel, balance: agent.balance, sessions: agent.visibleSessions,
            currentSessionID: agent.currentSessionID, activity: agent.activity, html: agent.controlCenterHTML
        )) { action in
            switch action {
            case .identity: showIdentityDetails = true
            case .qrCode: showQRCode = true
            case .openChat(let id): openChat(id)
            }
        }
        .sheet(isPresented: $showQRCode) {
            AgentQRCodeView(name: agent.name, address: agent.address)
        }
        .sheet(isPresented: $showIdentityDetails, onDismiss: { isCopied = false }) {
            NavigationStack {
                Form {
                    Section {
                        HStack {
                            Text(agent.address)
                                .foregroundStyle(.secondary)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .lineLimit(1).truncationMode(.middle)
                                .padding(.top, 5)
                                .padding(.bottom, 5)
                            Button {
                                UIPasteboard.general.string = agent.address
                                isCopied = true
                            } label: {
                                if (isCopied) {
                                    Image(systemName: "checkmark.rectangle")
                                } else {
                                    Image(systemName: "doc.on.doc")
                                }
                            }
                            .controlSize(.mini)
                        }
                    } header: {
                        Text("Agent Address")
                    } footer: {
                        Text("This is the public address of the agent you are connected to.")
                    }
                    Section {
                        Text(String(agent.address.dropFirst(2)))
                            .foregroundStyle(.secondary)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .lineLimit(1).truncationMode(.middle)
                    } header: {
                        Text("Public Key (Hex)")
                    } footer: {
                        Text("32-byte public-key address represented in hexadecimal.")
                    }
                }.navigationTitle("Agent Identity Details")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            showIdentityDetails = false
                        }
                    }
                }
            }
        }
    }
}
#Preview { NavigationStack { AgentDetailView(agent: AgentModel(address: "0x…")) } }
