import Foundation
import Testing
@testable import OOChatIOS

@MainActor
struct OOChatIOSTests {
    @Test func savesRestoresAndDeletesAgents() throws {
        let suite = "AgentStoreTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AgentStore(defaults: defaults)
        let first = AgentModel(address: "0xfirst", name: "First")
        let second = AgentModel(address: "0xsecond", name: "Second")
        store.add(first); store.add(second)
        store.add(AgentModel(address: "0xfirst"))
        let restored = AgentStore(defaults: defaults)
        #expect(restored.agents.map(\.record) == [first.record, second.record])
        #expect(restored.agents.allSatisfy { !$0.online && $0.messages.isEmpty })
        restored.remove(restored.agents[0])
        #expect(AgentStore(defaults: defaults).agents.map(\.record) == [second.record])
        restored.remove(restored.agents[0])
        #expect(AgentStore(defaults: defaults).agents.isEmpty)
    }

    @Test func corruptSavedDataDoesNotCrashStartup() throws {
        let suite = "AgentStoreTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("invalid".utf8), forKey: "savedAgents.v1")
        #expect(AgentStore(defaults: defaults).agents.isEmpty)
    }
}
