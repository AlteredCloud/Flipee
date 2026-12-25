import SwiftUI

@main
struct FlipeeApp: App {
    var body: some Scene {
        WindowGroup { HomeView().environment(Store.shared) }
    }
}
