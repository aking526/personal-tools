import Foundation

/// Reads and writes the whole store as one JSON file. The dataset is a few hundred KB
/// after years of use, so whole-file rewrites are cheaper than any alternative.
nonisolated struct Storage {
    let url: URL

    /// Under the app sandbox this resolves inside
    /// ~/Library/Containers/com.alistair.TimeJournal/Data/...
    ///
    /// History written before the TimeLogger -> TimeJournal rename lived in a separate
    /// com.alistair.TimeLogger container that the sandbox kept out of reach. It was
    /// copied across by hand and that container has since been deleted, so there is
    /// nothing left to migrate and the app carries no migration code.
    static func appSupport() -> Storage {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Storage(url: base.appendingPathComponent("TimeJournal/store.json"))
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A missing file is a first launch, not an error. Malformed contents ARE an error —
    /// returning an empty store would let the next save destroy the real history.
    func load() throws -> Store {
        guard FileManager.default.fileExists(atPath: url.path) else { return Store() }
        return try Self.decoder.decode(Store.self, from: Data(contentsOf: url))
    }

    func save(_ store: Store) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try Self.encoder.encode(store)
        try keepPreGoalsCopy()
        try keepPreBreaksCopy(before: store)
        try data.write(to: url, options: .atomic)
    }

    /// Where the last file written before goals existed is kept.
    var preGoalsCopy: URL { url.appendingPathExtension("pre-goals") }

    /// Copies a file from before goals aside, once, before it is first written over. An earlier
    /// build drops the keys it doesn't know when it saves, so this is the way back to it. A copy
    /// that fails stops the save: the old file is then still the only one of its kind.
    private func keepPreGoalsCopy() throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: preGoalsCopy.path),
              files.fileExists(atPath: url.path) else { return }
        let existing = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        guard (existing as? [String: Any])?["goals"] == nil else { return }
        try files.copyItem(at: url, to: preGoalsCopy)
    }

    /// Where the last file written before the first pause is kept.
    var preBreaksCopy: URL { url.appendingPathExtension("pre-breaks") }

    /// As above: an earlier build would drop breaks and count them as work.
    private func keepPreBreaksCopy(before store: Store) throws {
        let files = FileManager.default
        guard store.running?.pausedAt != nil || store.running?.breaks != nil
                || store.sessions.contains(where: { $0.breaks != nil }),
              !files.fileExists(atPath: preBreaksCopy.path),
              files.fileExists(atPath: url.path) else { return }
        try files.copyItem(at: url, to: preBreaksCopy)
    }
}
