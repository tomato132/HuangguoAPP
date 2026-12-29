import SwiftUI

@main
struct HuangguoApp: App {
    @StateObject private var ageStore = AgeConfirmationStore()

    var body: some Scene {
        WindowGroup {
            if ageStore.isConfirmed {
                ContentView()
            } else {
                AgeGateView(confirm: ageStore.confirm)
            }
        }
    }
}
