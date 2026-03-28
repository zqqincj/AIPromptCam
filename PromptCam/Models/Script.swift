import Foundation

struct Script: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var content: String
    var createdAt: Date
    var updatedAt: Date
    
    init(id: UUID = UUID(), title: String = "", content: String = "", createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    /// 从内容中自动提取标题（取第一行，最多20字）
    var autoTitle: String {
        let firstLine = content.components(separatedBy: .newlines).first ?? ""
        if firstLine.count > 20 {
            return String(firstLine.prefix(20)) + "..."
        }
        return firstLine.isEmpty ? "未命名台词" : firstLine
    }
    
    /// 格式化的更新日期
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        return formatter.string(from: updatedAt)
    }
    
    /// 相对时间描述
    var relativeTimeGroup: String {
        let calendar = Calendar.current
        let now = Date()
        let days = calendar.dateComponents([.day], from: updatedAt, to: now).day ?? 0
        
        if days < 1 { return "今天" }
        if days < 7 { return "\(days) 天前" }
        if days < 30 { return "\(days / 7) 周前" }
        if days < 365 { return "\(days / 30) 个月前" }
        return "\(days / 365) 年前"
    }
}
