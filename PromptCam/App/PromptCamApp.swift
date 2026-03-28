import SwiftUI

@main
struct PromptCamApp: App {
    @StateObject private var storage = StorageService()
    @StateObject private var settings = AppSettings()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(storage)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
        }
    }
}
