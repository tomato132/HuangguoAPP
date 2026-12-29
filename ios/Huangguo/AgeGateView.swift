import SwiftUI

struct AgeGateView: View {
    let confirm: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text("18+")
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .foregroundStyle(.red)
                .accessibilityAddTraits(.isHeader)
            Text("请确认你的年龄")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Text("本应用展示成人内容，仅供已达到所在地法定年龄的用户使用。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            Button(action: confirm) {
                Text("我已年满 18 周岁")
                    .font(.headline)
                    .frame(maxWidth: 340, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("confirm-age")
            Text("如未达到法定年龄，请关闭本应用。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}

#Preview {
    AgeGateView(confirm: {})
}
