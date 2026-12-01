import AppKit
import Observation

@MainActor @Observable
final class ProviderAccess {
    enum State: String {
        case automatic = "Default folder"
        case custom = "Selected folder"
        case paused = "Paused"
    }

    private(set) var paused: Set<ProviderID> = []
    private var bookmarks: [String: Data]

    init() {
        let defaults = UserDefaults.standard
        paused = Set((defaults.stringArray(forKey: "pausedUsageSources") ?? []).compactMap(ProviderID.init(rawValue:)))
        bookmarks = defaults.dictionary(forKey: "usageFolderBookmarks") as? [String: Data] ?? [:]
    }

    func state(for provider: ProviderID) -> State {
        if paused.contains(provider) { return .paused }
        return bookmarks[provider.rawValue] != nil ? .custom : .automatic
    }

    func chooseFolder(for provider: ProviderID) throws -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Use Folder"
        panel.message = switch provider {
        case .codex: "Choose the Codex folder containing sessions or archived_sessions."
        case .claudeCode: "Choose the Claude Code folder containing projects."
        case .antigravity: "Choose the .gemini folder containing your Antigravity directories."
        case .geminiCLI: "Choose the .gemini storage folder containing tmp."
        }
        guard panel.runModal() == .OK, let folder = panel.url else { return false }
        try setFolder(folder, for: provider)
        return true
    }

    func setFolder(_ folder: URL, for provider: ProviderID) throws {
        guard folder.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let accessed = folder.startAccessingSecurityScopedResource()
        defer { if accessed { folder.stopAccessingSecurityScopedResource() } }
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
        let bookmark = try folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                               includingResourceValuesForKeys: nil, relativeTo: nil)
        bookmarks[provider.rawValue] = bookmark
        paused.remove(provider)
        save()
    }

    func pause(_ provider: ProviderID) {
        paused.insert(provider)
        save()
    }

    func revoke(_ provider: ProviderID) {
        paused.insert(provider)
        bookmarks[provider.rawValue] = nil
        save()
    }

    func pauseAll() {
        paused.formUnion(ProviderID.allCases)
        save()
    }

    func resume(_ provider: ProviderID) {
        paused.remove(provider)
        save()
    }

    func useDefault(_ provider: ProviderID) {
        bookmarks[provider.rawValue] = nil
        paused.remove(provider)
        save()
    }

    func importHome(for provider: ProviderID, defaultHome: URL) throws -> (url: URL, scoped: Bool)? {
        guard !paused.contains(provider) else { return nil }
        guard let bookmark = bookmarks[provider.rawValue] else { return (defaultHome, false) }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        return (url, true)
    }

    private func save() {
        UserDefaults.standard.set(paused.map(\.rawValue).sorted(), forKey: "pausedUsageSources")
        UserDefaults.standard.set(bookmarks, forKey: "usageFolderBookmarks")
    }
}
