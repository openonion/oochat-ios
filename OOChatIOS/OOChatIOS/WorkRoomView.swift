import SwiftUI
import SharedCore
import UIKit

struct WorkRoomListView: View {
    let agent: AgentModel

    var body: some View {
        List {
            if !agent.workRooms.isConnected {
                Label("Disconnected — showing last received updates.", systemImage: "wifi.slash")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if agent.workRooms.rooms.isEmpty {
                Text("Coding sessions will appear here when your agent starts one.")
                    .foregroundStyle(.secondary)
            }
            ForEach(agent.workRooms.rooms) { room in
                NavigationLink {
                    WorkRoomView(agent: agent, roomID: room.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(room.invocations.last?.taskTitle ?? room.provider.displayName)
                        Text(room.provider.displayName).font(.caption).foregroundStyle(.secondary)
                        if let run = room.invocations.last {
                            Text(run.status.displayTitle).font(.caption)
                        }
                    }
                }
            }
        }
        .navigationTitle("Work Rooms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct WorkRoomView: View {
    let agent: AgentModel
    let roomID: String

    private var room: WorkRoom? { agent.workRooms.rooms.first { $0.id == roomID } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !agent.workRooms.isConnected {
                    Label("Disconnected — showing last received updates.", systemImage: "wifi.slash")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let room {
                    ForEach(room.invocations) { run in
                        WorkRoomRunView(agent: agent, run: run)
                    }
                } else {
                    Text("This Work Room is no longer available. Return to the list to select a session.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle(room?.provider.displayName ?? "Work Room")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WorkRoomRunView: View {
    let agent: AgentModel
    let run: WorkRoomInvocation

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(run.taskTitle ?? run.provider.displayName).font(.headline)
            Text(run.status.displayTitle).font(.subheadline).foregroundStyle(.secondary)
            if let summary = run.status.isTerminal ? (run.resultSummary ?? run.errorSummary) : run.currentSummary {
                Text(summary).textSelection(.enabled)
            }
            ForEach(run.activities) { activity in
                VStack(alignment: .leading, spacing: 4) {
                    Text(activity.title).font(.subheadline.bold())
                    Text(activity.status.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                    if !activity.summary.isEmpty { Text(activity.summary).font(.callout) }
                }
            }
            ForEach(run.messages) { message in
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.role == .user ? "YOU" : run.provider.displayName.uppercased())
                        .font(.caption.bold()).foregroundStyle(.secondary)
                    if message.role == .assistant {
                        MarkdownMessageView(text: message.text)
                    } else {
                        Text(message.text).textSelection(.enabled)
                    }
                }
            }
            if let artifact = run.artifact { WorkRoomImagePreview(artifact: artifact) }
            if run.messages.isEmpty && run.activities.isEmpty && run.artifact == nil {
                Text("No output received yet.").foregroundStyle(.secondary)
            }
            WorkRoomComposer(agent: agent, run: run)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct WorkRoomComposer: View {
    @Bindable var agent: AgentModel
    let run: WorkRoomInvocation

    private var input: Binding<String> {
        Binding(get: { agent.workRoomDrafts[run.id] ?? "" },
                set: { agent.workRoomDrafts[run.id] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            TextField("Follow-up message…", text: input, axis: .vertical)
                .lineLimit(2...6)
                .accessibilityIdentifier("workRoomInput-\(run.id)")
            if input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count > AgentModel.workRoomMessageLimit {
                Text("Message is too long. Use up to \(AgentModel.workRoomMessageLimit) characters.")
                    .font(.caption).foregroundStyle(.red)
            }
            if let error = agent.workRoomErrors[run.id] {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            } else if let notice = agent.workRoomNotices[run.id] {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if agent.workRoomPending.contains(run.id) {
                    ProgressView("Waiting for confirmation…").font(.caption)
                } else if (run.stateRevision ?? 0) <= 0 {
                    Text("Sending is unavailable for this session.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Send") { Task { await agent.sendWorkRoomMessage(run) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!agent.canSendWorkRoomMessage(run))
                    .accessibilityIdentifier("workRoomSend-\(run.id)")
            }
        }
    }
}

private struct WorkRoomImagePreview: View {
    let artifact: WorkRoomArtifact

    private var image: UIImage? {
        guard let comma = artifact.thumbnailDataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(artifact.thumbnailDataURL[artifact.thumbnailDataURL.index(after: comma)...])) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Current preview").font(.headline)
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360)
                    .accessibilityLabel(artifact.alt)
            } else {
                Label("Preview could not be displayed.", systemImage: "photo")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private extension WorkRoomStatus {
    var displayTitle: String {
        switch self {
        case .starting: "Starting"
        case .running: "Running"
        case .completed: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .awaitingApproval: "Awaiting approval"
        }
    }
}

#if DEBUG
private enum WorkRoomPreviewData {
    static func agent() -> AgentModel {
        let agent = AgentModel(name: "Preview agent")
        var index = WorkRoomIndex()
        func apply(_ type: String, _ values: [String: JSONValue]) {
            var fields: [String: JSONValue] = ["type": .string(type), "provider": .string("codex"),
                                               "invocationId": .string("preview-run"), "parentToolCallId": .string("preview-tool")]
            fields.merge(values) { _, value in value }
            if let frame = try? AgentFrame(fields: fields) { index.apply(frame) }
        }
        apply("provider_invocation", ["status": .string("running"), "stateRevision": .number(1),
                                      "taskTitle": .string("Review and test the requested change"),
                                      "currentSummary": .string("Working in the selected workspace")])
        apply("provider_message", ["messageId": .string("preview-user"), "role": .string("user"),
                                   "text": .string("Review the change and report what you find.")])
        apply("provider_message", ["messageId": .string("preview-assistant"), "role": .string("assistant"),
                                   "text": .string("I inspected the workspace.\n\n- **Status:** review in progress.\n- **Next:** verify the requested change.")])
        apply("provider_activity", ["activityId": .string("preview-inspect"), "sequence": .number(1),
                                    "kind": .string("inspect"), "status": .string("completed"),
                                    "title": .string("Inspect the workspace"), "summary": .string("Workspace inspection completed")])
        if let source = UIImage(named: "LightTheme") {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 180, height: 280)).image { _ in
                source.draw(in: CGRect(x: 0, y: 0, width: 180, height: 280))
            }
            if let data = image.pngData() {
                apply("provider_artifact", ["artifactId": .string("preview-image"), "kind": .string("screenshot"),
                                            "stateRevision": .number(1), "alt": .string("Latest provider workspace view"),
                                            "thumbnailDataUrl": .string("data:image/png;base64," + data.base64EncodedString())])
            }
        }
        agent.updateWorkRooms(index)
        agent.workRoomDrafts["preview-run"] = "Please also review the error handling."
        return agent
    }
}

struct WorkRoomPreviewScreen: View {
    @State private var agent = ProcessInfo.processInfo.arguments.contains("--work-room-empty")
        ? AgentModel(name: "Preview agent") : WorkRoomPreviewData.agent()

    var body: some View {
        NavigationStack { AgentDetailView(agent: agent) }
    }
}

#Preview("Empty Work Rooms") {
    NavigationStack { WorkRoomListView(agent: AgentModel()) }
}

#Preview("Work Rooms entry") {
    NavigationStack { AgentDetailView(agent: WorkRoomPreviewData.agent()) }
}

#Preview("Disconnected Work Rooms") {
    NavigationStack { WorkRoomListView(agent: WorkRoomPreviewData.agent()) }
}

#Preview("Messages and artifact") {
    NavigationStack { WorkRoomView(agent: WorkRoomPreviewData.agent(), roomID: "codex:preview-run") }
}
#endif
