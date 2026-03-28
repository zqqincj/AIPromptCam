import SwiftUI
import Combine

class HomeViewModel: ObservableObject {
    @Published var searchText: String = ""
    @Published var selectedScriptIds: Set<UUID> = []
    @Published var isSelectionMode = false
    @Published var showNewScriptEditor = false
    @Published var editingScript: Script?
    @Published var navigateToRecording = false
    @Published var recordingScript: Script?
    
    func createNewScript(storage: StorageService) -> Script {
        let script = Script()
        storage.addScript(script)
        return script
    }
    
    func deleteSelected(storage: StorageService) {
        storage.deleteScripts(selectedScriptIds)
        selectedScriptIds.removeAll()
        isSelectionMode = false
    }
    
    func startRecording(with script: Script) {
        recordingScript = script
        navigateToRecording = true
    }
}
