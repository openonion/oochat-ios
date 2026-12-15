import SwiftUI
import SharedCore

/// A tool call the agent is waiting on, with approve / reject controls.
struct ApprovalCardView: View {
    let request: ApprovalRequest
    let isResponding: Bool
    let onDecision: (ApprovalDecision) -> Void
    @State private var feedback = ""
    @Environment(\.colorScheme) private var colorScheme

    /// Dark brand green on light backgrounds, brand-500 (#22c55e) on dark.
    private var accent: Color {
        colorScheme == .dark
            ? Color(red: 0.13, green: 0.77, blue: 0.37)
            : InterfaceStyle.green
    }

    private var title: String {
        request.description.isEmpty
            ? "The agent wants to use \(request.tool)."
            : request.description
    }

    private var sortedArguments: [(key: String, value: JSONValue)] {
        request.arguments.sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Approval needed", systemImage: "hand.raised")
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)

            Text(title).font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text(request.tool)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(sortedArguments, id: \.key) { argument in
                    Text("\(argument.key): \(Self.display(argument.value))")
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(6)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: 6))

            if request.batchRemainingCount > 0 {
                Text("+\(request.batchRemainingCount) more queued after this")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            TextField("Optional feedback", text: $feedback, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button { onDecision(.approve(.once)) } label: {
                        Text("Approve once").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                }
                HStack(spacing: 8) {
                    Button { onDecision(.approve(.session)) } label: {
                        Text("For Session").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                    .accessibilityLabel("Approve for this session")
                    
                    Button {
                        onDecision(.reject(.explain, feedback: feedback))
                    } label: {
                        Text("Explain Decision").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                    .tint(Color.gray)
                    
                    Button(role: .destructive) {
                        onDecision(.reject(.hard, feedback: feedback))
                    } label: {
                        Text("Reject Once").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.red)
                    .buttonBorderShape(.roundedRectangle(radius: 10))
                }
            }
            .controlSize(.regular)
            .tint(accent)
            .disabled(isResponding)

            if isResponding {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Sending…").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(InterfaceStyle.paleGreen,
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(accent.opacity(0.4)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Approval needed for \(request.tool)")
    }

    private static func display(_ value: JSONValue) -> String {
        switch value {
        case .string(let text): return text
        case .number(let number): return number.formatted()
        case .bool(let flag): return flag ? "true" : "false"
        case .null: return "null"
        case .array, .object:
            let data = (try? JSONEncoder().encode(value)) ?? Data()
            return String(decoding: data, as: UTF8.self)
        }
    }
}

private extension ApprovalRequest {
    /// Fake request for previews only, shaped like a real approval_needed frame.
    static var preview: ApprovalRequest {
        let frame = try! AgentFrame(fields: [
            "type": .string("approval_needed"),
            "tool_call_id": .string("call_1"),
            "tool": .string("bash"),
            "arguments": .object([
                "command": .string("npm install --save express"),
            ]),
            "description": .string("Install the express package"),
            "batch_remaining": .array([.object([:]), .object([:])]),
        ])
        return ApprovalRequest(frame: frame)!
    }
}

#Preview("Light") {
    ApprovalCardView(request: .preview, isResponding: false) { _ in }
        .padding()
        .background(Color(uiColor: .systemBackground))
        .environment(\.colorScheme, .light)
}

#Preview("Dark") {
    ApprovalCardView(request: .preview, isResponding: false) { _ in }
        .padding()
        .background(Color(uiColor: .systemBackground))
        .environment(\.colorScheme, .dark)
}

#Preview("Dark, sending") {
    ApprovalCardView(request: .preview, isResponding: true) { _ in }
        .padding()
        .background(Color(uiColor: .systemBackground))
        .environment(\.colorScheme, .dark)
}

