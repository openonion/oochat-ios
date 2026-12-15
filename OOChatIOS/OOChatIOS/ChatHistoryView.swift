import SwiftUI
import SharedCore

/// Past chats with one agent, newest first.
struct ChatHistoryView: View {
    let sessions: [SessionSummary]
    let hiddenSessionIDs: Set<String>
    let setHidden: (String, Bool) -> Void
    let delete: (String) async throws -> Void
    @State private var pendingDeletion: SessionSummary?
    @State private var confirmingDeletion = false
    @State private var deleting = false
    @State private var deletionError: String?
    @State private var showingHidden = false
    let currentSessionID: String?
    let isLoading: Bool
    /// Shown instead of the list, e.g. when loading failed.
    let message: String?
    let refresh: () async -> Void
    let open: (SessionSummary) -> Void

    private var displayedSessions: [SessionSummary] {
        sessions.filter { hiddenSessionIDs.contains($0.id) == showingHidden }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Chats", selection: $showingHidden) {
                Text("Chats").tag(false)
                Text("Hidden").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)
            Text("Hidden chats are saved on this device.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.bottom, 12)
            List {
                Section {
                    if let message {
                        Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                    }
                    ForEach(displayedSessions) { session in
                        let isCurrent = session.id == currentSessionID
                        HStack {
                            Button { open(session) } label: {
                                ChatHistoryRow(session: session, isCurrent: isCurrent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isCurrent)
                            .accessibilityHint(isCurrent ? "" : "Opens this chat")
                            Button {
                                setHidden(session.id, !showingHidden)
                            } label: {
                                Label(showingHidden ? "Restore" : "Hide",
                                      systemImage: showingHidden ? "eye" : "eye.slash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("\(showingHidden ? "Restore" : "Hide") \(session.title.isEmpty ? "Untitled chat" : session.title)")
                            Button(role: .destructive) {
                                pendingDeletion = session
                                confirmingDeletion = true
                            } label: {
                                Label("Delete from this device", systemImage: "trash")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete \(session.title.isEmpty ? "Untitled chat" : session.title) from this device")
                            .help("Delete from this device")
                        }
                    }
                } header: {
                    Text("Chat List").foregroundStyle(.primary)
                } footer: {
                    if !displayedSessions.isEmpty {
                        Text("Tap one of the chat history previews above to return to that conversation").foregroundStyle(.primary)
                    }
                }
            }
            .overlay(alignment: .top) {
                if displayedSessions.isEmpty && message == nil {
                    if isLoading {
                        ProgressView("Loading past chats…")
                            .padding(.top, 44)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: showingHidden ? "eye.slash" : "clock")
                                .font(.system(size: 28))
                                .foregroundStyle(.secondary)
                                .padding(.bottom, 4)
                            Text(showingHidden ? "No hidden chats" : "No past chats")
                                .font(.headline)
                            Text(showingHidden
                                 ? "Chats you hide will appear here."
                                 : "Your conversations will appear here.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.top, 44)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .task { await refresh() }
            .refreshable { await refresh() }
        }
        .disabled(deleting)
        .confirmationDialog("Delete chat from this device?", isPresented: $confirmingDeletion,
                            titleVisibility: .visible, presenting: pendingDeletion) { session in
            Button("Delete from this device", role: .destructive) {
                deleting = true
                Task { @MainActor in
                    defer { deleting = false; pendingDeletion = nil }
                    do {
                        try await delete(session.id)
                    } catch {
                        deletionError = "The chat was not deleted. Please try again. \(error.localizedDescription)"
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: { session in
            Text("\(session.title.isEmpty ? "Untitled chat" : session.title) will be removed from this device and cannot be restored here.")
        }
        .alert("Couldn't delete chat", isPresented: Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )) {
            Button("OK") { deletionError = nil }
        } message: {
            Text(deletionError ?? "")
        }
    }
}

/// One past chat: title, preview, and status with how long ago.
struct ChatHistoryRow: View {
    let session: SessionSummary
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(session.title.isEmpty ? "Untitled chat" : session.title)
                    .font(.headline).lineLimit(1)
                if isCurrent {
                    Text("Current").font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
            }
            if !session.preview.isEmpty {
                Text(session.preview).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        let activity = switch session.activity {
        case .idle: "Idle"
        case .running: "Running"
        case .waiting: "Waiting for you"
        }
        guard let date = session.updatedAt else { return activity }
        return "\(activity) · \(date.formatted(.relative(presentation: .named)))"
    }
}
