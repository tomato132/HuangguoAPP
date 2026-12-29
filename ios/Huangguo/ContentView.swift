import SwiftUI

struct ContentView: View {
    @StateObject private var store = WebViewStore()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            WebViewRepresentable(store: store)
            if store.isLoading {
                VStack {
                    ProgressView(value: store.progress)
                        .progressViewStyle(.linear)
                    Spacer()
                }
            }
            if let error = store.loadError { errorView(error) }
            if store.detailMode && store.backEnabled {
                VStack {
                    HStack {
                        Button(action: store.goBack) {
                            Image(systemName: "chevron.backward")
                                .font(.headline)
                                .frame(width: 44, height: 44)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .accessibilityLabel("返回")
                        .padding(.leading, 12)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.top, store.windowInset + 4)
            }
        }
        .background(store.isDark ? Color(red: 0.09, green: 0.11, blue: 0.11) : Color(red: 0.96, green: 0.95, blue: 0.91))
        .onAppear { store.isDark = colorScheme == .dark }
        .onChange(of: colorScheme) { value in
            store.isDark = value == .dark
            store.webView?.evaluateJavaScript("window.hgTheme && window.hgTheme(\(value == .dark))") { _, _ in }
        }
        .fullScreenCover(item: $store.playbackRequest) { request in
            NativePlayerRepresentable(request: request, repository: store.repository, store: store.appStore)
        }
    }

    private func errorView(_ error: WebLoadError) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(error.title).font(.title2.bold())
            Text(error.message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("回到首页", action: store.home)
                Button("重试", action: store.reload).buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
