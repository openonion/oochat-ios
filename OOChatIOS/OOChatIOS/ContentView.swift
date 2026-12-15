import SwiftUI
import SharedCore

enum OOChatStyle {
    static let green = Color(red: 0.08, green: 0.34, blue: 0.21)
    static let paleGreen = Color.green.opacity(0.07)
    
    static let darkBackground = Color(red: 0.0431, green: 0.0627, blue: 0.0510)
    static let lightBackground = Color(red: 0.835, green: 0.890, blue: 0.843)
    
    static let darkPanels = Color(red: 0.0627, green: 0.0941, blue: 0.0745)
    static let lightPanels = Color(red: 0.702, green: 0.8, blue: 0.7098)
    
    static let darkIcons = Color(red: 0.08627, green: 0.16078, blue: 0.11765);
    static let lightIcons = Color(red: 0.4, green: 0.6, blue: 0.4314);
    
    static let titleFont = "Georgia"
    static let numberFont = "Andale Mono"
}

struct ContentView: View {
    private struct AgentDestination: Hashable {
        let id: UUID
        var startsNewChat = false
    }

    @State private var store = AgentStore()
    @State private var pending: AgentModel?
    @State private var deletion: AgentModel?
    @State private var path: [AgentDestination] = []
    @State private var settings = false
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Welcome to oo-Chat").font(.custom(OOChatStyle.titleFont, size: 25))
                            Image("onion").resizable().scaledToFit().frame(width: 30, height: 30)
                        }
                        Text("Press the button below to connect to an agent").foregroundStyle(.secondary)
                    }.padding(.vertical, 12)
                }.listRowSeparator(.hidden)
                ForEach(store.agents) { agent in
                    DisclosureGroup {
                        ForEach (agent.visibleSessions) { session in
                            Button {
                                path.append(AgentDestination(id: agent.id))
                                Task {
                                    await agent.openSession(session.id)
                                }
                            }label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "bubble").foregroundStyle(.secondary)
                                    Text(session.title.isEmpty ? "Untitled Chat" : session.title)
                                        .font(.callout)
                                        .lineLimit(1)
                                    
                                    Spacer()
                                }
                                .padding(.leading, 20)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.plain)
                        }
                    } label : {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(agent.name, systemImage: "infinity").font(.headline)
                            Text(agent.status).font(.caption).foregroundStyle(agent.online ? OOChatStyle.green : .secondary)
                            Text(agent.address).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }.padding(.vertical, 8)
                        .swipeActions() { Button("Delete", role: .destructive) { deletion = agent } }
                        .contextMenu { Button("Delete agent", role: .destructive) { deletion = agent } }
                    }
                    if agent.visibleSessions.isEmpty {
                        Button {
                            path.append(AgentDestination(id: agent.id, startsNewChat: true))
                        } label: {
                            Label("New chat", systemImage: "square.and.pencil")
                                .padding(.leading, 20)
                        }
                        .disabled(agent.state == .working)
                        .accessibilityHint("Starts a conversation with \(agent.name)")
                    }
                }
                Section {
                    Button { pending = AgentModel() } label: {
                        Text("Add agent").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }.buttonStyle(.borderedProminent)
                        .buttonBorderShape(.roundedRectangle(radius: 12))
                }.listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .navigationTitle("oochat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Settings") { settings = true } } }
            .navigationDestination(for: AgentDestination.self) { destination in
                if let agent = store.agents.first(where: { $0.id == destination.id }) {
                    AgentDetailView(agent: agent, startsNewChat: destination.startsNewChat)
                }
            }
        }
        .tint(OOChatStyle.green)
        .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        .task { await store.restoreConnections() }
        .onChange(of: store.agents.map(\.record)) { _, _ in store.save() }
        .sheet(item: $pending) { agent in
            AddAgentView(agent: agent, existingAddresses: store.agents.map(\.address)) {
                store.add(agent); pending = nil; path.append(AgentDestination(id: agent.id))
            }
        }
        .sheet(isPresented: $settings) {
            SettingsView(store: store) {
                // Reconnect every agent so it signs in with the imported identity.
                Task {
                    for agent in store.agents {
                        await agent.disconnect()
                        await agent.connect()
                    }
                }
            }
        }
        .alert("Delete agent?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { agent in
            Button("Delete", role: .destructive) { path.removeAll { $0.id == agent.id }; store.remove(agent); deletion = nil }
            Button("Cancel", role: .cancel) { deletion = nil }
        } message: { agent in Text("Remove \(agent.name) from this device and disconnect it? You can add it again using its address.") }
    }
}

struct SettingsView: View {
    var store: AgentStore
    var onIdentityImported: () -> Void = {}
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.dismiss) private var dismiss
    @State private var isCopied = false
    @State private var qrAgent: AgentModel?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }.pickerStyle(.segmented)
                } header: {
                    Text("Appearance")
                }
                IdentitySettingsView(onImported: onIdentityImported)
                Section {
                    ForEach(store.agents) { agent in
                        InfoCard {
                            Label("Agent: \(agent.name)", systemImage: "square.grid.2x2").font(.headline).foregroundStyle(OOChatStyle.green)
                            LabeledContent("Status: ", value: agent.status).font(.subheadline)
                            LabeledContent("Balance: ", value: agent.balance ?? 0, format: .currency(code: "USD")).font(.subheadline)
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
                                            Image(systemName: "checkmark.rectangle.portrait")
                                        } else {
                                            Image(systemName: "doc.on.doc")
                                        }
                                    }
                                    .controlSize(.mini)
                                    // borderless: each button in the card handles its own taps
                                    .buttonStyle(.borderless)
                                }
                            } header: {
                                Text("Agent Address:").font(.subheadline)
                            }
                            Section {
                                Text(agent.address)
                                    .foregroundStyle(.secondary)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .lineLimit(1).truncationMode(.middle)
                            } header: {
                                Text("Public Key (Hex):").font(.subheadline)
                            }
                            Button { qrAgent = agent } label: {
                                Label("Show QR code", systemImage: "qrcode")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("showAgentQRCode")
                            SessionOwnerView(presence: agent.presence).padding(.top, 4).foregroundStyle(OOChatStyle.green)
                        }
                    }
                } header: {
                    Text("Agent Overviews")
                }.tint(OOChatStyle.green)
                Section {
                    Text("Client identity is stored in Keychain. Your agent list is saved on this device, and each agent keeps your chat history for this identity.")
                        .foregroundStyle(.secondary)
                    Text("The Agent Address is the public address of the agent you are connected to.").foregroundStyle(.secondary)
                    Text("The Public Key is the 32-byte public-key address represented in hexadecimal.").foregroundStyle(.secondary)
                } header: {
                    Text("User Information")
                }
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .sheet(item: $qrAgent) { agent in AgentQRCodeView(name: agent.name, address: agent.address) }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
    }
}

#Preview { ContentView() }
