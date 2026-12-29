import SwiftUI

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let payload: JSONObject
    let isFeed: Bool
    let startIndex: Int
}

struct NativePlayerRepresentable: UIViewControllerRepresentable {
    let request: PlaybackRequest
    let repository: SiteRepository
    let store: AppStore

    func makeUIViewController(context: Context) -> NativePlayerViewController {
        NativePlayerViewController(
            repository: repository,
            store: store,
            payload: request.payload,
            isFeed: request.isFeed,
            startIndex: request.startIndex
        )
    }

    func updateUIViewController(_ controller: NativePlayerViewController, context: Context) {}
}
