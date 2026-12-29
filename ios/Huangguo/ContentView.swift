import SwiftUI

struct ContentView: View {
    @StateObject private var store = WebViewStore()

    var body: some View {
        VStack(spacing: 0) {
            if store.isLoading {
                ProgressView(value: store.progress)
                    .progressViewStyle(.linear)
            }
            ZStack {
                WebViewRepresentable(store: store)
                if let error = store.loadError {
                    errorView(error)
                }
            }
            HStack {
                Button(action: store.goBack) {
                    Label("后退", systemImage: "chevron.backward")
                }
                .disabled(!store.canGoBack)
                .accessibilityIdentifier("navigate-back")
                .frame(maxWidth: .infinity)

                Button(action: store.goForward) {
                    Label("前进", systemImage: "chevron.forward")
                }
                .disabled(!store.canGoForward)
                .accessibilityIdentifier("navigate-forward")
                .frame(maxWidth: .infinity)

                Button(action: store.home) {
                    Label("首页", systemImage: "house")
                }
                .accessibilityIdentifier("navigate-home")
                .frame(maxWidth: .infinity)

                Button(action: store.isLoading ? store.stop : store.reload) {
                    Label(store.isLoading ? "停止" : "刷新",
                          systemImage: store.isLoading ? "xmark" : "arrow.clockwise")
                }
                .accessibilityIdentifier("reload-or-stop")
                .frame(maxWidth: .infinity)
            }
            .font(.caption)
            .labelStyle(.titleAndIcon)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .background(Color(.systemBackground))
    }

    private func errorView(_ error: WebLoadError) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(error.title)
                .font(.title2.bold())
            Text(error.message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("回到首页", action: store.home)
                Button("重试", action: store.reload)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("retry-load")
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}
