import SwiftUI

extension Color {
    // MARK: - Brand Colors
    static let brandBlue = Color(red: 0.25, green: 0.45, blue: 1.0)
    static let brandBlueLight = Color(red: 0.35, green: 0.6, blue: 1.0)
    static let brandPurple = Color(red: 0.45, green: 0.35, blue: 0.95)
    
    // MARK: - Background Colors
    static let bgPrimary = Color(red: 0.08, green: 0.08, blue: 0.12)
    static let bgSecondary = Color(red: 0.12, green: 0.12, blue: 0.18)
    static let bgTertiary = Color(red: 0.16, green: 0.16, blue: 0.22)
    static let bgCard = Color(red: 0.14, green: 0.14, blue: 0.20)
    
    // MARK: - Text Colors
    static let textPrimary = Color.white
    static let textSecondary = Color(white: 0.65)
    static let textTertiary = Color(white: 0.45)
    
    // MARK: - Accent Colors
    static let accentRed = Color(red: 0.95, green: 0.25, blue: 0.25)
    static let highlightGreen = Color(red: 0.2, green: 0.9, blue: 0.4)
    static let highlightYellow = Color(red: 1.0, green: 0.85, blue: 0.2)
    
    // MARK: - Gradients
    static let brandGradient = LinearGradient(
        colors: [brandBlue, brandBlueLight, Color(red: 0.4, green: 0.7, blue: 1.0)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let cardGradient1 = LinearGradient(
        colors: [
            Color(red: 0.2, green: 0.4, blue: 0.9),
            Color(red: 0.35, green: 0.6, blue: 1.0),
            Color(red: 0.5, green: 0.75, blue: 1.0)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let cardGradient2 = LinearGradient(
        colors: [
            Color(red: 0.25, green: 0.35, blue: 0.7),
            Color(red: 0.4, green: 0.55, blue: 0.9)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
    
    static let recordButtonGradient = RadialGradient(
        colors: [
            Color(red: 1.0, green: 0.35, blue: 0.35),
            Color(red: 0.9, green: 0.15, blue: 0.15)
        ],
        center: .center,
        startRadius: 0,
        endRadius: 35
    )
}
