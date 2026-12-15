import SharedCore
import SwiftUI

/// Shows an agent's address as a QR code so another device can scan it to add the agent.
struct AgentQRCodeView: View {
    let name: String
    let address: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let image = AgentQRCode.image(for: address) {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 260)
                            .padding(16)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("QR code for \(name)'s address")
                    } else {
                        Text("Couldn't make a QR code for this address.").foregroundStyle(.secondary)
                    }
                    Text("On another device, open oochat, tap Add agent, then Scan QR code.")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Text(address)
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            }
            .navigationTitle("Add \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
