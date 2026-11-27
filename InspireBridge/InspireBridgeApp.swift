import SwiftUI

@main
struct InspireBridgeApp: App {
    @State private var model = RideModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
    }
}
