import SwiftUI
import SharedCore

enum InterfaceStyle {
    static let green = Color(red: 0.08, green: 0.34, blue: 0.21)
    static let paleGreen = Color.green.opacity(0.07)
    static let paleGray = Color.gray.opacity(0.07)
}

struct InfoCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(InterfaceStyle.paleGreen, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ConnectionStatus: View {
    let agent: AgentModel
    var body: some View {
        HStack(spacing: 6) {
            SessionPresenceView(presence: agent.presence, statusText: agent.status)
            Spacer()
        }.padding(.horizontal, 20).padding(.vertical, 10)
            .background(.bar)
    }
}
