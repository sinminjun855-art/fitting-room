import SwiftUI

@main
struct FittingRoomApp: App {
  @StateObject private var store = AppDataStore.shared

  var body: some Scene {
    WindowGroup {
      HomeView()
        .environmentObject(store)
        .preferredColorScheme(.dark)
    }
  }
}
