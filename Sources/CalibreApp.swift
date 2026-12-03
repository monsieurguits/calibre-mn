import SwiftUI
import UIKit

@main
struct CalibreApp: App {
    @StateObject private var meter = CameraMeter()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(meter)
                .preferredColorScheme(.dark)
                .tint(Color(red: 0.78, green: 0.06, blue: 0.18))
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    meter.start()
                }
        }
    }
}
