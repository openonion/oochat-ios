import SwiftUI
import SharedCore
import UniformTypeIdentifiers

struct ChatView: View {
    @Bindable var agent: AgentModel
    @State private var showingFilePicker = false
    let showDetails: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if agent.messages.isEmpty && agent.loadingTranscript {
                            ProgressView("Loading chat…").frame(maxWidth: .infinity)
                        } else if agent.messages.isEmpty {
                            Text("How can I help?").font(.system(.title, design: .serif))
                            InfoCard {
                                Text("Start a conversation").font(.headline)
                                Text("Ask a question or describe what you want to work on.").foregroundStyle(.secondary)
                            }
                            Button("View agent details", action: showDetails).frame(maxWidth: .infinity)
                            DisclosureGroup{
                                if let skills = agent.skillsDicts {
                                    Text(String(describing: skills).replacingOccurrences(of: "),", with: "\n").replacingOccurrences(of: #""description": SharedCore.JSONValue.string("#, with: "").replacingOccurrences(of: #""name": SharedCore.JSONValue.string("#, with: "").replacingOccurrences(of: #""location": SharedCore.JSONValue.string("builtin""#, with: "").replacingOccurrences(of: #"SharedCore.JSONValue.object("#, with: "").replacingOccurrences(of: #"["#, with: "").replacingOccurrences(of: #")]"#, with: "\n").replacingOccurrences(of: #"array("#, with: "").replacingOccurrences(of: #")"#, with: ""))
                                }
                            }label:{
                                Text("Available Skills").font(.headline)
                            }
                        }
                        ForEach(agent.messages) { message in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(message.isUser ? "YOU" : agent.name.uppercased())
                                    .font(.caption.bold()).foregroundStyle(.secondary)
                                Group {
                                    if message.isUser {
                                        Text(message.text).textSelection(.enabled)
                                    } else {
                                        MarkdownMessageView(text: message.text)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                if message.failed { Label("Delivery interrupted", systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red) }
                            }.padding(16)
                                .background(message.isUser ? InterfaceStyle.paleGreen : InterfaceStyle.paleGray, in: RoundedRectangle(cornerRadius: 10))
                        }
                        RunProgressView(progress: agent.progress)
                        if let request = agent.pendingApproval {
                                                   ApprovalCardView(
                                                       request: request,
                                                       isResponding: agent.respondingToApproval
                                                   ) { decision in
                                                       Task { await agent.respond(decision) }
                                                   }
                                                   .id(request.id)
                                               }
                        if agent.sending || agent.state == .working {
                            HStack {
                                ProgressView()
                                Text(agent.progress.isActive ? agent.progress.phase : "Agent is working…")
                            }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: agent.progress) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: agent.messages.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: agent.pendingApproval?.id) { _, _ in
                                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                                }
            }
            if let error = agent.error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled).padding(.horizontal, 20).padding(.bottom, 8) }

            if !agent.attachments.isEmpty{
                VStack(alignment: .leading,spacing:8){
                    ForEach(agent.attachments.enumerated(),id: \.offset){
                        index , file in
                        HStack(spacing:8){
                            Image(systemName: "doc")
                                .foregroundStyle(.secondary)
                            Text(file.name)
                                .lineLimit(1)
                            Spacer()
                            Button{
                                agent.attachments.remove(at: index)
                            }label:{
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(file.name)")
                        }
                    }
                }
                .padding(.horizontal,20)
            }

            HStack(alignment: .bottom, spacing: 12) {
                Button{
                    showingFilePicker = true
                } label:{
                    Image(systemName: "paperclip").font(.system(size: 20))
                }
                .accessibilityLabel("Attach Files")
                TextField("Message…", text: $agent.draft, axis: .vertical).lineLimit(1...6)
                    .accessibilityIdentifier("messageInput")
                Button { Task { await agent.send() } } label: { Text("Send").fontWeight(.semibold) }
                    .disabled(!agent.canSend)
            }.padding(14).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 20).padding(.vertical, 12)
            .fileImporter(isPresented: $showingFilePicker,                  allowedContentTypes: [ .item], allowsMultipleSelection: true){
                result in
                switch result{
                case .success(let urls):
                        for url in urls{
                            let hasAccess = url.startAccessingSecurityScopedResource()
                            defer{
                                if hasAccess{
                                    url.stopAccessingSecurityScopedResource()
                                }
                            }
                            do{
                                let data = try Data(contentsOf: url)
                                let mimeType = url.pathExtension.isEmpty ? "application/octet-stream"
                                     :(UTType(filenameExtension: url.pathExtension)? .preferredMIMEType ?? "application/octet-stream")
                               let dataURL = "data:\(mimeType);base64,\(data.base64EncodedString())"

                               let attachment = AgentFile(name: url.lastPathComponent, dataURL: dataURL)

                               agent.attachments.append(attachment)
                        }catch{ print("Failed to read attachments:",error)

                                       }
                        }
                    case .failure(let error):
                        print("File Selection Failed:", error)
                    }

                }
        }
    }
}
