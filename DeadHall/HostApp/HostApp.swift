import SwiftUI

// Minimal iPhone companion. It exists only so the watch app has a host to ride
// into on install (Sideloadly installs the iPhone app, then pushes the watch app
// to your paired Apple Watch). You never really need to open it.
@main
struct HostApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Text("DEADHALL")
                    .font(.largeTitle).bold()
                    .foregroundColor(.red)
                Text("This is the companion app.\nOpen the game on your Apple Watch.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                Text("If the watch app didn't install automatically, open the Watch app on your iPhone, scroll to DeadHall, and tap Install.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.top)
            }
            .padding()
        }
    }
}
