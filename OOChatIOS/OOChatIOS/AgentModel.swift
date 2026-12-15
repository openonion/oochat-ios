import Foundation
import Observation
import SharedCore

struct Message: Identifiable {
    var id = UUID()
    let isUser: Bool
    let text: String
    var failed = false
}

extension Message {
    init(_ stored: StoredMessage) {
        self.init(id: stored.id, isUser: stored.isUser,
                  text: stored.text, failed: stored.failed)
    }
    var stored: StoredMessage {
        StoredMessage(id: id, isUser: isUser, text: text, failed: failed)
    }
}

@MainActor @Observable
final class AgentModel: Identifiable {
    let id: UUID
    var address: String
    private(set) var name: String
    var draft = ""
    var attachments: [AgentFile] = []
    private(set) var state: AgentSession.State = .disconnected
    private(set) var error: String?
    var balance : Double?
    private(set) var skillsDicts: SharedCore.JSONValue?
    private(set) var needsInvite = false
    private(set) var progress = AgentRunProgress()
    private(set) var workRooms = WorkRoomIndex()
    var workRoomDrafts: [String: String] = [:] {
        didSet {
            for id in Array(workRoomNotices.keys) where oldValue[id] != workRoomDrafts[id] {
                workRoomNotices[id] = nil
            }
        }
    }
    private(set) var workRoomPending: Set<String> = []
    private(set) var workRoomErrors: [String: String] = [:]
    private(set) var workRoomNotices: [String: String] = [:]
    private(set) var sending = false
    private(set) var messages: [Message] = [] { didSet { saveConversation() } }
    private(set) var activity: [String] = []
    private(set) var controlCenterHTML: String?
    private(set) var pendingApproval: ApprovalRequest?
    private(set) var respondingToApproval = false
    private(set) var history = SessionIndex() { didSet { saveConversation() } }
    private(set) var hiddenSessionIDs: Set<String> = [] { didSet { saveConversation() } }
    private(set) var deletedSessionIDs: Set<String> = []
    private(set) var loadingHistory = false
    private(set) var historyError: String?
    private(set) var loadingTranscript = false
    private(set) var route: AgentEndpoint.Route?
    private(set) var ownerAddress: String?
    @ObservationIgnored private var session: AgentSession?
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var restoringConversation = true
    private var sessionID: String? {
        didSet { saveConversation() }
    }
    private static let conversations = ConversationStore.standard(appFolder: "OOChatIOS")
    static let workRoomMessageLimit = 12_000

    init(id: UUID = UUID(), address: String = "", name: String = "Agent") {
        self.id = id; self.address = address; self.name = name
        let saved = Self.conversations.load(agentID: id)
        sessionID = saved.sessionID
        messages = saved.messages.map(Message.init)
        history = saved.history ?? SessionIndex()
        hiddenSessionIDs = saved.hiddenSessionIDs ?? []
        deletedSessionIDs = saved.deletedSessionIDs ?? []
        restoringConversation = false
    }
    var currentSessionID: String? { sessionID }
    var record: AgentRecord { AgentRecord(id: id, address: address, name: name) }
    var online: Bool { state == .connected || state == .working }
    var presence: SessionPresence {
        SessionPresence(state: state, awaitingApproval: pendingApproval != nil,
                        route: route, ownerAddress: ownerAddress)
    }
    var canSend: Bool { state == .connected && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var status: String {
        switch state {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting…"
        case .reconnecting: "Reconnecting…"
        case .awaitingOnboarding: "Access required"
        case .connected: "Connected"
        case .working: "Working…"
        }
    }

    func connect() async {
        guard state == .disconnected else { return }
        await disconnect()
        let token = UUID(); generation = token
        state = .connecting; error = nil
        do {
            let identity = try KeychainIdentityStore(service: "ai.openonion.OOChatIOS").loadOrCreate()
            ownerAddress = identity.address
            address = address.trimmingCharacters(in: .whitespacesAndNewlines)
            let connection = try AgentSession(address: address, signer: identity)
            session = connection
            eventsTask = Task { [weak self] in
                for await event in connection.events {
                    guard !Task.isCancelled, let self, self.generation == token else { break }
                    let rooms = await connection.workRooms
                    guard !Task.isCancelled, self.generation == token else { break }
                    self.updateWorkRooms(rooms)
                    switch event {
                    case .stateChanged(let value):
                        self.state = value
                        if value == .connected || value == .working { self.needsInvite = false; self.error = nil }
                        if value == .disconnected { self.needsInvite = false; self.pendingApproval = nil }
                    case .failure(let message): self.progress.finish(interrupted: true); self.error = message
                    case .frame(let frame): self.receive(frame)
                    }
                }
            }
            _ = try await connection.connect(sessionID: sessionID)
        } catch {
            guard generation == token else { return }
            let failed = session; session = nil
            eventsTask?.cancel(); eventsTask = nil
            state = .disconnected; needsInvite = false
            workRooms.markDisconnected()
            self.error = String(describing: error)
            await failed?.disconnect()
        }
    }

    private func receive(_ frame: AgentFrame) {
        receiveProgress(frame)
        if let request = ApprovalRequest(frame: frame) {
            pendingApproval = request
            log("Approval requested")
            return
        }
        let rawBalance = frame.fields["balance_usd"]
        let cleanedBalance = String(describing: rawBalance).replacingOccurrences(of: "Optional(SharedCore.JSONValue.number(", with: "").replacingOccurrences(of: "))", with: "")
        if let doubleBalance = Double(cleanedBalance) {
            balance = doubleBalance
        }
        switch frame.type {
        case "CONNECTED":
            let requested = sessionID
            sessionID = frame.fields["session_id"]?.stringValue
            if let requested, requested != sessionID {
                messages = []
                error = "That chat couldn't be reopened, so a new one was started."
            }
            log("Connection verified")
            Task {
                route = await session?.endpoint?.route
                await refreshHistory()
                await loadTranscriptIfEmpty()
            }
        case "SESSION_CHANGED":
            if let page = SessionSyncPage(frame: frame) { history.apply(page) }
        case "ONBOARD_REQUIRED": needsInvite = true
        case "ONBOARD_SUCCESS": log("Access granted")
        case "AGENT_PROFILE":
            if let name = frame.fields["name"]?.stringValue { self.name = name }
            skillsDicts = frame.fields["skills"]
            log("Agent profile received")
        case "DASHBOARD_SNAPSHOT":
            controlCenterHTML = ControlCenterSnapshot.html(from: frame, keeping: controlCenterHTML)
            log("Dashboard snapshot received")
        case "tool_call": log("Agent called a tool")
        case "OUTPUT": pendingApproval = nil; log("Response completed")
        case "ERROR": pendingApproval = nil
        default: break
        }
    }
    private func log(_ text: String) { activity.insert(text, at: 0); activity = Array(activity.prefix(6)) }

    func verify(_ code: String) async {
        guard needsInvite, let session else { return }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        let token = generation; error = nil
        do { try await session.submitInviteCode(code) }
        catch { if generation == token { self.error = String(describing: error) } }
    }

    func send() async {
        guard canSend, let session else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let filesToSend = attachments
        let message = Message(isUser: true, text: text)
        let token = generation
        messages.append(message); draft = ""; attachments = []; sending = true; error = nil
        progress.begin()
        do {
            let result = try await session.sendPrompt(text, files: filesToSend)
            guard generation == token else { return }
            messages.append(Message(isUser: false, text: result.text))
        } catch {
            guard generation == token else { return }
            if let index = messages.firstIndex(where: { $0.id == message.id }) { messages[index].failed = true }
            progress.finish(interrupted: true)
            self.error = "Delivery interrupted. Your message was not resent. \(error)"
            if draft.isEmpty { draft = text }
        }
        if generation == token { sending = false }
    }

    func respond(_ decision: ApprovalDecision) async {
        guard let request = pendingApproval, !respondingToApproval, let session else { return }
        let token = generation
        respondingToApproval = true
        defer { respondingToApproval = false }
        do {
            try await session.sendInteraction(decision.makeResponseFrame())
            guard generation == token else { return }
            messages.append(Message(isUser: true, text: Self.summary(of: decision, for: request)))
            if pendingApproval?.id == request.id { pendingApproval = nil }
        } catch {
            guard generation == token else { return }
            self.error = "Couldn't send your decision. \(error)"
        }
    }

    private static func summary(of decision: ApprovalDecision, for request: ApprovalRequest) -> String {
        switch decision {
        case .approve(.once):
            return "Approved \(request.tool) once"
        case .approve(.session):
            return "Approved \(request.tool) for this session"
        case .reject(.explain, _):
            return "Asked the agent to explain \(request.tool)"
        case .reject(_, let feedback):
            if let feedback, !feedback.isEmpty { return "Rejected \(request.tool): \(feedback)" }
            return "Rejected \(request.tool)"
        }
    }

    var historySessions: [SessionSummary] {
        history.sessions.filter { !deletedSessionIDs.contains($0.id) }
    }

    var visibleSessions: [SessionSummary] {
        historySessions.filter { !hiddenSessionIDs.contains($0.id) }
    }

    func setSessionHidden(_ sessionID: String, hidden: Bool) {
        guard !deletedSessionIDs.contains(sessionID) else { return }
        if hidden {
            hiddenSessionIDs.insert(sessionID)
        } else {
            hiddenSessionIDs.remove(sessionID)
        }
    }

    func deleteSessionLocally(_ id: String) async throws {
        var saved = StoredConversation(sessionID: sessionID, messages: messages.map(\.stored),
                                       history: history, hiddenSessionIDs: hiddenSessionIDs,
                                       deletedSessionIDs: deletedSessionIDs)
        saved.deleteSessionLocally(id)
        try Self.conversations.save(saved, agentID: self.id)
        let deletingCurrent = sessionID == id
        deletedSessionIDs = saved.deletedSessionIDs ?? []
        hiddenSessionIDs = saved.hiddenSessionIDs ?? []
        history = saved.history ?? SessionIndex()
        if deletingCurrent {
            messages = []
            sessionID = nil
            draft = ""
            attachments = []
            loadingTranscript = false
            await disconnect()
        }
    }

    /// Starts a fresh chat. The current one stays in Chat History.
    func startNewChat() async {
        await switchSession(to: nil)
    }

    /// Reopens a past chat from Chat History and loads its messages.
    func openSession(_ id: String) async {
        guard id != sessionID, !deletedSessionIDs.contains(id) else { return }
        await switchSession(to: id)
    }

    private func switchSession(to id: String?) async {
        await disconnect()
        if let id, deletedSessionIDs.contains(id) { return }
        sessionID = id
        messages = []
        await connect()
    }

    /// Fills an empty chat with the agent's saved transcript, e.g. after
    /// reopening a past chat. A brand-new session has none yet.
    private func loadTranscriptIfEmpty() async {
        guard messages.isEmpty, let agent = session, let id = sessionID,
              await agent.supportsSessionSync else { return }
        let token = generation
        loadingTranscript = true
        defer { loadingTranscript = false }
        guard let transcript = try? await agent.fetchTranscript(sessionID: id),
              generation == token, messages.isEmpty else { return }
        messages = transcript.map { Message(isUser: $0.isUser, text: $0.text) }
    }

    /// Loads the chat history list, then asks the agent to push changes to it.
    func refreshHistory() async {
        guard let agent = session, !loadingHistory else { return }
        guard await agent.supportsSessionSync else {
            historyError = "This agent doesn't share chat history."
            return
        }
        let token = generation
        loadingHistory = true
        defer { loadingHistory = false }
        do {
            let page = try await agent.syncSessions(cursor: history.cursor)
            guard generation == token else { return }
            history.apply(page)
            historyError = nil
            if let cursor = history.cursor { try? await agent.watchSessions(cursor: cursor) }
        } catch {
            guard generation == token else { return }
            historyError = "Couldn't load past chats. \(error)"
        }
    }

    func updateWorkRooms(_ snapshot: WorkRoomIndex) {
        for run in snapshot.invocations {
            if let previous = workRooms.invocation(id: run.id),
               previous.stateRevision != run.stateRevision || previous.status != run.status {
                workRoomNotices[run.id] = nil
            }
        }
        workRooms = snapshot
    }

    func canSendWorkRoomMessage(_ run: WorkRoomInvocation) -> Bool {
        let text = (workRoomDrafts[run.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return online && workRooms.isConnected &&
            (run.stateRevision ?? 0) > 0 &&
            workRooms.invocation(id: run.id)?.stateRevision == run.stateRevision &&
            !workRoomPending.contains(run.id) && !text.isEmpty &&
            text.utf16.count <= Self.workRoomMessageLimit
    }

    func sendWorkRoomMessage(_ run: WorkRoomInvocation) async {
        guard canSendWorkRoomMessage(run), let revision = run.stateRevision,
              let agent = session else { return }
        let text = workRoomDrafts[run.id] ?? ""
        let token = generation
        workRoomPending.insert(run.id)
        workRoomErrors[run.id] = nil
        workRoomNotices[run.id] = nil
        do {
            _ = try await agent.sendWorkRoomMessage(invocationID: run.id, text: text,
                                                    stateRevision: revision)
            guard generation == token else { return }
            if workRoomDrafts[run.id] == text {
                workRoomDrafts[run.id] = ""
                workRoomNotices[run.id] = "Message accepted by the task."
            }
        } catch {
            guard generation == token else { return }
            workRoomErrors[run.id] = Self.workRoomErrorMessage(error) + " Your draft is kept here."
        }
        if generation == token { workRoomPending.remove(run.id) }
    }

    static func workRoomErrorMessage(_ error: any Error) -> String {
        if let error = error as? AgentSessionError {
            switch error {
            case .disconnected: return "Connection lost before confirmation."
            case .timeout: return "Confirmation timed out. Delivery is unconfirmed."
            case .busy: return "The agent is busy. Message not confirmed."
            case .invalidFrame, .unsupportedProtocol: return "The agent's response could not be read. Message not confirmed."
            case .server: return "The agent could not accept the request. Message not confirmed."
            case .invalidAddress: return "The agent address is invalid."
            case .keychain: return "Your saved identity could not be accessed."
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return "Confirmation timed out. Delivery is unconfirmed."
            case .notConnectedToInternet, .networkConnectionLost: return "Connection lost before confirmation."
            default: return "The agent could not be reached. Message not confirmed."
            }
        }
        if error is CancellationError { return "Sending was interrupted before confirmation." }
        return "Message could not be confirmed."
    }

    func receiveProgress(_ frame: AgentFrame) {
        if frame.fields["provider"] != nil && frame.fields["invocationId"] != nil { return }
        if frame.type == "CONNECTED", frame.fields["status"] == .string("running") {
            progress.begin()
        }
        progress.consume(frame)
    }

    private func saveConversation() {
        guard !restoringConversation else { return }
        let conversation = StoredConversation(sessionID: sessionID,
                                              messages: messages.map(\.stored),
                                              history: history, hiddenSessionIDs: hiddenSessionIDs,
                                              deletedSessionIDs: deletedSessionIDs)
        try? Self.conversations.save(conversation, agentID: id)
    }

    /// Disconnects and deletes the saved chat. Used when the agent is removed.
    func disconnectAndForget() async {
        await disconnect()
        Self.conversations.delete(agentID: id)
    }

    func disconnect() async {
        workRooms.markDisconnected()
        for id in workRoomPending {
            workRoomErrors[id] = "Disconnected before confirmation. Your draft is kept here."
        }
        workRoomPending.removeAll()
        workRoomNotices.removeAll()
        progress.finish(interrupted: true)
        generation = UUID()
        let old = session; session = nil
        eventsTask?.cancel(); eventsTask = nil
        if sending, let index = messages.lastIndex(where: { $0.isUser }) { messages[index].failed = true }
        state = .disconnected; sending = false; needsInvite = false; error = nil; pendingApproval = nil
        await old?.disconnect()
    }
    deinit {
        eventsTask?.cancel()
        let old = session
        Task { await old?.disconnect() }
    }
}
