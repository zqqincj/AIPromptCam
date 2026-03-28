import SwiftUI

/// 渐变卡片组件
struct GradientCard<Content: View>: View {
    let gradient: LinearGradient
    let cornerRadius: CGFloat
    let content: Content
    
    init(
        gradient: LinearGradient = Color.cardGradient1,
        cornerRadius: CGFloat = 16,
        @ViewBuilder content: () -> Content
    ) {
        self.gradient = gradient
        self.cornerRadius = cornerRadius
        self.content = content()
    }
    
    var body: some View {
        content
            .background(gradient)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// 功能图标按钮
struct FeatureIconButton: View {
    let icon: String
    let title: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.bgTertiary)
                        .frame(width: 52, height: 52)
                    
                    Image(systemName: icon)
                        .font(.system(size: 22))
                        .foregroundColor(.brandBlueLight)
                }
                
                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(.textSecondary)
            }
        }
    }
}

/// 台词卡片
struct ScriptCard: View {
    let script: Script
    let isSelected: Bool
    let isSelectionMode: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                if isSelectionMode {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(isSelected ? .brandBlue : .textTertiary)
                        .font(.system(size: 22))
                        .padding(.top, 4)
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Spacer()
                        Text(script.formattedDate)
                            .font(.system(size: 13))
                            .foregroundColor(.textTertiary)
                    }
                    
                    Text(script.content.isEmpty ? "空台词" : script.content)
                        .font(.system(size: 15))
                        .foregroundColor(.textPrimary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(16)
            .background(Color.bgCard)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in onLongPress() }
        )
    }
}
