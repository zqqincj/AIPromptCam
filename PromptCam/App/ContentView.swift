import SwiftUI

struct ContentView: View {
    @EnvironmentObject var storage: StorageService
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        HomeView()
            .environmentObject(storage)
            .environmentObject(settings)
    }
}
