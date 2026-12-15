import Foundation
import Observation

struct AgentRecord: Codable, Equatable {
    let id: UUID
    let address: String
    let name: String
}

@MainActor @Observable
final class AgentStore {
    var agents: [AgentModel]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var restored = false
    private static let key = "savedAgents.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let records = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([AgentRecord].self, from: $0) } ?? []
        var addresses = Set<String>(); var ids = Set<UUID>()
        agents = records.filter {
            !$0.address.isEmpty && addresses.insert($0.address.lowercased()).inserted && ids.insert($0.id).inserted
        }.map { AgentModel(id: $0.id, address: $0.address.lowercased(), name: $0.name) }
    }
    func save() {
        guard let data = try? JSONEncoder().encode(agents.map(\.record)) else { return }
        defaults.set(data, forKey: Self.key)
    }
    func add(_ agent: AgentModel) {
        guard !agents.contains(where: { $0.address.lowercased() == agent.address.lowercased() }) else { return }
        agents.append(agent); save()
    }
    func remove(_ agent: AgentModel) {
        agents.removeAll { $0.id == agent.id }; save()
        Task { await agent.disconnectAndForget() }
    }
    func restoreConnections() async {
        guard !restored else { return }; restored = true
        await withTaskGroup(of: Void.self) { group in
            for agent in agents { group.addTask { await agent.connect() } }
        }
    }
}
