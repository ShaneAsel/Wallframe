import Foundation

struct StateStore: Sendable {
    let stateURL: URL

    init(baseURL: URL? = nil) {
        let root = baseURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        stateURL = root.appendingPathComponent("Wallframe/state.json")
    }

    func load() throws -> PersistedState {
        guard FileManager.default.fileExists(atPath: stateURL.path) else {
            return PersistedState()
        }
        let data = try Data(contentsOf: stateURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let state = try decoder.decode(PersistedState.self, from: data)
        guard state.version <= PersistedState.currentVersion else {
            throw StoreError.newerVersion(state.version)
        }
        return state
    }

    func save(_ state: PersistedState) throws {
        let directory = stateURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(state).write(to: stateURL, options: .atomic)
    }

    enum StoreError: LocalizedError {
        case newerVersion(Int)

        var errorDescription: String? {
            switch self {
            case .newerVersion(let version):
                "The Wallframe library was created by a newer data version (\(version))."
            }
        }
    }
}
