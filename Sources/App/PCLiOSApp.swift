import SwiftUI

@main
struct PCLiOSApp: App {
    @StateObject private var app = AppState.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.store)
                .environmentObject(app.installer)
                .environmentObject(app.lan)
        }
    }
}