import SwiftUI

/// 设置面板（从底部弹出）
struct SettingsPanel: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 0) {
            // Handle bar
            Capsule()
                .fill(Color.white.opacity(0.3))
                .frame(width: 40, height: 4)
                .padding(.top, 12)
                .padding(.bottom, 16)
            
            // Title
            Text("录制时间随语速变化")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.textPrimary)
                .padding(.bottom, 20)
            
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    // 提词方式
                    settingRow(title: "提词方式") {
                        HStack(spacing: 12) {
                            ToggleChip(
                                title: "AI 跟随语速",
                                isSelected: settings.promptMode == .aiFollow
                            ) {
                                settings.promptMode = .aiFollow
                            }
                            
                            ToggleChip(
                                title: "匀速滚动",
                                isSelected: settings.promptMode == .uniformScroll
                            ) {
                                settings.promptMode = .uniformScroll
                            }
                        }
                    }
                    
                    // 滚动速度（仅匀速模式）
                    settingRow(title: "滚动速度") {
                        HStack(spacing: 12) {
                            Slider(value: $settings.scrollSpeed, in: 60...400, step: 10)
                                .accentColor(.brandBlue)
                            Text("\(Int(settings.scrollSpeed)) 字/分钟")
                                .font(.system(size: 13))
                                .foregroundColor(.textSecondary)
                                .frame(width: 90, alignment: .trailing)
                        }
                    }
                    .opacity(settings.promptMode == .uniformScroll ? 1.0 : 0.4)
                    
                    // 字号大小
                    settingRow(title: "字号大小") {
                        HStack(spacing: 12) {
                            Slider(value: $settings.fontSize, in: 16...60, step: 1)
                                .accentColor(.brandBlue)
                            Text("\(Int(settings.fontSize)) 号")
                                .font(.system(size: 13))
                                .foregroundColor(.textSecondary)
                                .frame(width: 50, alignment: .trailing)
                        }
                    }
                    
                    // 文字颜色
                    settingRow(title: "文字颜色") {
                        HStack(spacing: 16) {
                            ForEach(Array(TextColorOption.allOptions.enumerated()), id: \.offset) { index, option in
                                ColorDot(
                                    color: option.color,
                                    isSelected: settings.textColorIndex == index,
                                    hasBorder: option.name == "白色" || option.name == "黑色"
                                ) {
                                    settings.textColorIndex = index
                                }
                            }
                        }
                    }
                    
                    // 背景颜色
                    settingRow(title: "背景颜色") {
                        HStack(spacing: 16) {
                            ForEach(Array(BgColorOption.allOptions.enumerated()), id: \.offset) { index, option in
                                ColorDot(
                                    color: option.color,
                                    isSelected: settings.bgColorIndex == index,
                                    hasBorder: true
                                ) {
                                    settings.bgColorIndex = index
                                }
                            }
                        }
                    }
                    
                    // 背景透明度
                    settingRow(title: "背景透明度") {
                        HStack(spacing: 12) {
                            Slider(value: $settings.bgOpacity, in: 0.0...1.0, step: 0.05)
                                .accentColor(.brandBlue)
                            Text("\(Int(settings.bgOpacity * 100))%")
                                .font(.system(size: 13))
                                .foregroundColor(.textSecondary)
                                .frame(width: 50, alignment: .trailing)
                        }
                    }
                    
                    // 文字方向
                    settingRow(title: "文字方向") {
                        HStack(spacing: 12) {
                            ForEach(TextDirection.allCases, id: \.self) { direction in
                                ToggleChip(
                                    title: direction.rawValue,
                                    isSelected: settings.textDirection == direction
                                ) {
                                    settings.textDirection = direction
                                }
                            }
                        }
                    }
                    
                    // 倒计时长
                    settingRow(title: "倒计时长") {
                        HStack(spacing: 12) {
                            Slider(value: $settings.countdownDuration, in: 0...10, step: 1)
                                .accentColor(.brandBlue)
                            Text("\(Int(settings.countdownDuration)) 秒")
                                .font(.system(size: 13))
                                .foregroundColor(.textSecondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                    
                    // 台词循环
                    settingRow(title: "台词循环") {
                        Toggle("", isOn: $settings.loopScript)
                            .labelsHidden()
                            .tint(.brandBlue)
                    }
                    
                    // 阅读提示线
                    settingRow(title: "阅读提示线") {
                        Toggle("", isOn: $settings.showReadingLine)
                            .labelsHidden()
                            .tint(.brandBlue)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .background(Color.bgSecondary)
    }
    
    private func settingRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(.textSecondary)
                .frame(width: 80, alignment: .leading)
            
            content()
        }
    }
}

// MARK: - Components

struct ToggleChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                .foregroundColor(isSelected ? .white : .textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.brandBlue : Color.bgTertiary)
                )
        }
    }
}

struct ColorDot: View {
    let color: Color
    let isSelected: Bool
    let hasBorder: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 32, height: 32)
                
                if hasBorder {
                    Circle()
                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                        .frame(width: 32, height: 32)
                }
                
                if isSelected {
                    Circle()
                        .stroke(Color.brandBlue, lineWidth: 3)
                        .frame(width: 38, height: 38)
                }
            }
        }
    }
}
