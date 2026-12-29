import Foundation
#if canImport(WatchKit)
import WatchKit
#endif

/// Thin wrapper around the Taptic engine so the game code reads cleanly
/// and so the project still compiles if built somewhere without WatchKit.
enum Haptics {
    static func hit() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.click)
        #endif
    }
    static func kill() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.success)
        #endif
    }
    static func playerHurt() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.directionDown)
        #endif
    }
    static func gameOver() {
        #if canImport(WatchKit)
        WKInterfaceDevice.current().play(.failure)
        #endif
    }
}
