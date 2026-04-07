import SwiftUI

enum PromptMode: String, Codable, CaseIterable {
    case aiFollow = "AI跟随语速"
    case uniformScroll = "匀速滚动"
}

enum TextDirection: String, Codable, CaseIterable {
    case vertical = "竖屏"
    case clockwise90 = "顺时针90°"
    case counterClockwise90 = "逆时针90°"
    
    var rotationAngle: Angle {
        switch self {
        case .vertical: return .zero
        case .clockwise90: return .degrees(90)
        case .counterClockwise90: return .degrees(-90)
        }
    }
}

struct TextColorOption: Identifiable, Hashable {
    let id = UUID()
    let color: Color
    let name: String
    
    static let allOptions: [TextColorOption] = [
        TextColorOption(color: .white, name: "白色"),
        TextColorOption(color: Color(red: 1.0, green: 0.84, blue: 0.0), name: "黄色"),
        TextColorOption(color: Color(red: 0.2, green: 0.9, blue: 0.2), name: "绿色"),
        TextColorOption(color: Color(red: 0.0, green: 0.9, blue: 0.95), name: "青色"),
        TextColorOption(color: .black, name: "黑色"),
    ]
    
    // Hashable conformance using name since Color isn't Hashable by default
    func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }
    
    static func == (lhs: TextColorOption, rhs: TextColorOption) -> Bool {
        lhs.name == rhs.name
    }
}

struct BgColorOption: Identifiable, Hashable {
    let id = UUID()
    let color: Color
    let name: String
    
    static let allOptions: [BgColorOption] = [
        BgColorOption(color: .black, name: "深色"),
        BgColorOption(color: .white, name: "浅色"),
    ]
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(name)
    }
    
    static func == (lhs: BgColorOption, rhs: BgColorOption) -> Bool {
        lhs.name == rhs.name
    }
}

class AppSettings: ObservableObject {
    @AppStorage("promptMode") var promptMode: PromptMode = .aiFollow
    @AppStorage("scrollSpeed") var scrollSpeed: Double = 180  // 字/分钟
    @AppStorage("fontSize") var fontSize: Double = 30
    @AppStorage("textColorIndex") var textColorIndex: Int = 0
    @AppStorage("bgColorIndex") var bgColorIndex: Int = 0
    @AppStorage("textDirection") var textDirection: TextDirection = .vertical
    @AppStorage("countdownDuration") var countdownDuration: Double = 3
    @AppStorage("bgOpacity") var bgOpacity: Double = 0.4
    @AppStorage("loopScript") var loopScript: Bool = false
    @AppStorage("showReadingLine") var showReadingLine: Bool = false
    
    var textColor: Color {
        TextColorOption.allOptions[safe: textColorIndex]?.color ?? .white
    }
    
    var bgColor: Color {
        let base = BgColorOption.allOptions[safe: bgColorIndex]?.color ?? .black
        return base.opacity(bgOpacity)
    }
}

// Safe array access
extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// Make enums work with @AppStorage
extension PromptMode: RawRepresentable {
    // Already RawRepresentable via String
}

extension TextDirection: RawRepresentable {
    // Already RawRepresentable via String
}
