import SharedCore
import SwiftUI
import Testing
import UIKit
import WebKit

@MainActor
struct ControlCenterPanelTests {
    @Observable
    final class Dashboard {
        let id = UUID()
        var html: String?
    }

    @Test func rendersDefaultAndInteractiveSnapshotsOnIOS() async throws {
        let dashboard = Dashboard()
        var openedURLs: [URL] = []
        let panel = TestPanel(dashboard: dashboard)
            .environment(\.openURL, OpenURLAction { url in
                openedURLs.append(url)
                return .handled
            })
        let controller = UIHostingController(rootView: panel)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }

        let webView = try await waitForWebView(in: controller.view)
        try await waitForText("Customize your Control Center", in: webView)
        #expect(try await webView.evaluateJavaScript("document.querySelectorAll('.cc-guide li').length") as? Int == 5)

        dashboard.html = try snapshot(.string("""
            <input value="A memo"><button id="add">Add memo entry</button><ul></ul>
            <script>
              const list = document.querySelector('ul');
              document.querySelector('#add').onclick = () => {
                const entry = document.createElement('li');
                entry.textContent = document.querySelector('input').value;
                localStorage.setItem('memo', entry.textContent);
                const remove = document.createElement('button');
                remove.textContent = 'Delete';
                remove.onclick = () => { localStorage.removeItem('memo'); entry.remove(); };
                entry.append(remove);
                list.append(entry);
              };
            </script>
            """), keeping: dashboard.html)
        try await waitForText("Add memo entry", in: webView)
        #expect(try await webView.evaluateJavaScript("""
            document.querySelector('#add').click();
            document.querySelector('li')?.firstChild.textContent;
            """) as? String == "A memo")
        #expect(try await webView.evaluateJavaScript("""
            document.querySelector('li button').click();
            document.querySelectorAll('li').length;
            """) as? Int == 0)

        dashboard.html = try snapshot(.string("""
            <p>External link examples</p>
            <a id="link" href="https://www.unsw.edu.au/">UNSW</a>
            <a id="new-tab" href="https://example.com/new-tab" target="_blank">New tab</a>
            <button id="popup" onclick="window.open('https://example.com/popup', '_blank')">New window</button>
            <iframe srcdoc="<p>Embedded marker</p>"></iframe>
            <script>window.open('https://example.com/automatic', '_blank');</script>
            """), keeping: dashboard.html)
        try await waitForText("External link examples", in: webView)
        let frameDisplay = try await webView.evaluateJavaScript("getComputedStyle(document.querySelector('iframe')).display")
        #expect(frameDisplay as? String == "none")

        for (index, id) in ["link", "new-tab", "popup"].enumerated() {
            _ = try await webView.evaluateJavaScript("document.getElementById('\(id)').click(); true")
            for _ in 0..<60 {
                if openedURLs.count > index { break }
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        #expect(openedURLs.map(\.absoluteString).sorted() == [
            "https://example.com/new-tab", "https://example.com/popup", "https://www.unsw.edu.au/"
        ])
        try await waitForText("External link examples", in: webView)

        dashboard.html = try snapshot(.null, keeping: dashboard.html)
        try await waitForText("Customize your Control Center", in: webView)
    }

    private func snapshot(_ html: JSONValue, keeping current: String?) throws -> String? {
        let frame = try AgentFrame(fields: ["type": .string("DASHBOARD_SNAPSHOT"), "html": html])
        return ControlCenterSnapshot.html(from: frame, keeping: current)
    }

    private struct TestPanel: View {
        let dashboard: Dashboard

        var body: some View {
            ControlCenterPanel(agent: .init(
                id: dashboard.id, name: "Test Agent", status: "Connected",
                address: "0x" + String(repeating: "a", count: 64), ownerLabel: nil,
                balance: nil, sessions: [], currentSessionID: nil, activity: [], html: dashboard.html
            )) { _ in }
        }
    }

    private func waitForWebView(in root: UIView) async throws -> WKWebView {
        for _ in 0..<100 {
            if let view = webView(in: root) { return view }
            try await Task.sleep(for: .milliseconds(50))
        }
        return try #require(webView(in: root))
    }

    private func webView(in view: UIView) -> WKWebView? {
        view as? WKWebView ?? view.subviews.lazy.compactMap { webView(in: $0) }.first
    }

    private func waitForText(_ text: String, in view: WKWebView) async throws {
        var contents: String?
        for _ in 0..<100 {
            contents = (try? await view.evaluateJavaScript("document.body?.innerText")) as? String
            if contents?.contains(text) == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(contents?.contains(text) == true)
    }
}
