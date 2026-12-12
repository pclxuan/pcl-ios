import SwiftUI

/// PCL 的视觉基调：主色相必须为蓝色（见 PCL 存储库合理使用指南第五条）
enum PCLTheme {
    static let accent = Color(red: 0.086, green: 0.455, blue: 0.965)   // #1674F6
    static let accentDark = Color(red: 0.055, green: 0.365, blue: 0.808)
    static let bg = Color(UIColor.systemGroupedBackground)
    static let card = Color(UIColor.secondarySystemGroupedBackground)
    static let textSub = Color.secondary

    static func title(_ s: String) -> Text { Text(s).font(.system(size: 28, weight: .bold)) }
}

struct PCLButtonStyle: ButtonStyle {
    var fill: Color = PCLTheme.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(fill.opacity(configuration.isPressed ? 0.75 : 1))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct PCLCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(PCLTheme.card)
            )
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(PCLTheme.textSub)
            .textCase(.uppercase)
            .padding(.horizontal, 4)
    }
}