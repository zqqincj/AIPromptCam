import Foundation

class StorageService: ObservableObject {
    @Published var scripts: [Script] = []
    
    private let storageKey = "promptcam_scripts"
    private let fileManager = FileManager.default
    
    init() {
        loadScripts()
    }
    
    // MARK: - CRUD Operations
    
    func addScript(_ script: Script) {
        scripts.insert(script, at: 0)
        saveScripts()
    }
    
    func updateScript(_ script: Script) {
        if let index = scripts.firstIndex(where: { $0.id == script.id }) {
            var updated = script
            updated = Script(
                id: script.id,
                title: script.title,
                content: script.content,
                createdAt: script.createdAt,
                updatedAt: Date()
            )
            scripts[index] = updated
            saveScripts()
        }
    }
    
    func deleteScript(_ script: Script) {
        scripts.removeAll { $0.id == script.id }
        saveScripts()
    }
    
    func deleteScripts(_ ids: Set<UUID>) {
        scripts.removeAll { ids.contains($0.id) }
        saveScripts()
    }
    
    // MARK: - Search
    
    func searchScripts(_ query: String) -> [Script] {
        guard !query.isEmpty else { return scripts }
        return scripts.filter {
            $0.content.localizedCaseInsensitiveContains(query) ||
            $0.title.localizedCaseInsensitiveContains(query)
        }
    }
    
    // MARK: - Grouped
    
    func groupedScripts(_ query: String = "") -> [(String, [Script])] {
        let filtered = query.isEmpty ? scripts : searchScripts(query)
        let grouped = Dictionary(grouping: filtered) { $0.relativeTimeGroup }
        
        // Sort groups: 今天 first, then by recency
        let order = ["今天", "1 天前", "2 天前", "3 天前", "4 天前", "5 天前", "6 天前"]
        return grouped.sorted { a, b in
            let ai = order.firstIndex(of: a.key) ?? 100
            let bi = order.firstIndex(of: b.key) ?? 100
            return ai < bi
        }
    }
    
    // MARK: - Persistence
    
    private var storageURL: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("scripts.json")
    }
    
    private func saveScripts() {
        do {
            let data = try JSONEncoder().encode(scripts)
            try data.write(to: storageURL)
        } catch {
            print("Failed to save scripts: \(error)")
        }
    }
    
    private func loadScripts() {
        do {
            let data = try Data(contentsOf: storageURL)
            scripts = try JSONDecoder().decode([Script].self, from: data)
        } catch {
            // First launch or corrupted data
            scripts = []
        }
    }
}
