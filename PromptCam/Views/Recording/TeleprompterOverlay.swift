import SwiftUI

/// 提词器透明覆层 — 核心视图
/// 支持拖动位置、缩放大小、文字滚动、已读高亮
struct TeleprompterOverlay: View {
    let script: Script
    @ObservedObject var speechManager: SpeechRecognitionManager
    @EnvironmentObject var settings: AppSettings
    
    // MARK: - 可调参数
    
    /// 已读部分保留的行数（窗口顶部只显示这么多行已读内容）
    private let keepReadLines = 2
    /// 已读文字颜色（灰色）
    private let readColor = Color(white: 0.6)
    /// 行高估算系数：UIFont lineHeight 一般约 fontSize 的 1.2 倍。
    /// 如果实测发现已读行数漂移，可以微调这个值（中文字体可尝试 1.3 ~ 1.4）
    private let lineHeightFactor: Double = 1.2
    /// 行间距，需与 WrappingHStack 里的 .lineSpacing 保持一致
    private let lineSpacing: Double = 8
    
    // Overlay position & size
    @State private var overlayOffset: CGSize = .zero
    @State private var overlaySize: CGSize = CGSize(width: UIScreen.main.bounds.width - 40, height: 400)
    @State private var isDragging = false
    @State private var isResizing = false
    
    // For drag gesture
    @State private var dragStartOffset: CGSize = .zero
    // For resize gesture
    @State private var resizeStartSize: CGSize = .zero
    
    // Precomputed line number lookup (pureIndex → lineNumber)
    @State private var lineNumberLookup: [Int] = []
    @State private var totalLineCount: Int = 0
    
    // Edit mode
    @State private var showEditor = false
    @Binding var currentScript: Script
    
    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Main content area
            VStack(spacing: 0) {
                // Script text with scroll
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        scriptTextView
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                    }
                    // 顶部留白放在 ScrollView 外面：
                    // 这样 anchor: .top 滚动后，最上面一行不会被窗口边缘裁掉
                    .padding(.top, 12)
                    .onAppear {
                        rebuildLineNumberLookup()
                        scrollToReadPosition(using: proxy, animated: false)
                    }
                    .onChange(of: speechManager.currentMatchIndex) { _ in
                        scrollToReadPosition(using: proxy, animated: true)
                    }
                    .onChange(of: overlaySize) { _ in
                        rebuildLineNumberLookup()
                        DispatchQueue.main.async {
                            scrollToReadPosition(using: proxy, animated: false)
                        }
                    }
                    .onChange(of: settings.fontSize) { _ in
                        rebuildLineNumberLookup()
                        DispatchQueue.main.async {
                            scrollToReadPosition(using: proxy, animated: false)
                        }
                    }
                }
                
                // Bottom controls
                HStack {
                    Spacer()
                    
                    // Move handle (crosshair)
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .gesture(moveGesture)
                    
                    Spacer()
                    
                    // Resize handle
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 16))
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .gesture(resizeGesture)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            
            // Edit button (top-right)
            Button(action: { showEditor = true }) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 18))
                    .foregroundColor(.white.opacity(0.7))
                    .padding(12)
            }
        }
        .frame(width: overlaySize.width, height: overlaySize.height)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(settings.bgColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
        .offset(overlayOffset)
        .sheet(isPresented: $showEditor) {
            ScriptEditorView(script: currentScript, isNew: false)
        }
    }
    
    // MARK: - Scrolling
    
    /// 滚动到当前朗读位置：
    /// 让「当前行 - keepReadLines」对齐窗口顶部，
    /// 这样窗口里只保留 keepReadLines 行已读内容，其余全部是未读。
    private func scrollToReadPosition(using proxy: ScrollViewProxy, animated: Bool) {
        let line = getLineNumber(forPureIndex: speechManager.currentMatchIndex)
        let topLine = max(0, line - keepReadLines)
        
        if animated {
            withAnimation(.easeOut(duration: 0.15)) {
                proxy.scrollTo("line_\(topLine)", anchor: .top)
            }
        } else {
            proxy.scrollTo("line_\(topLine)", anchor: .top)
        }
    }
    
    // MARK: - Script Text View with Character-level Highlighting
    
    private var scriptTextView: some View {
        // ZStack 用于铺设看不见的行锚点，实现与 Text 组件的完美换行滚动映射
        ZStack(alignment: .topLeading) {
            
            // 底层：透明锚点，高度模拟真实的行高
            let totalLines = getLineNumber(forPureIndex: script.content.count) + 5
            VStack(spacing: 0) {
                ForEach(0..<totalLines, id: \.self) { line in
                    Color.clear
                        .frame(width: 10, height: settings.fontSize * lineHeightFactor + lineSpacing)
                        .id("line_\(line)")
                }
            }
            
            // 表层：文字（已读灰色，未读使用设置里的文字颜色）
            let chars = Array(script.content)
            WrappingHStack(
                chars: chars,
                fontSize: settings.fontSize,
                textColor: settings.textColor,
                readColor: readColor,
                lineSpacing: lineSpacing,
                speechManager: speechManager,
                scriptText: script.content
            )
        }
    }
    
    // O(1) 行号查表（由 rebuildLineNumberLookup 预计算）
    private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
        guard !lineNumberLookup.isEmpty else { return 0 }
        if pureIndex <= 0 { return 0 }
        if pureIndex >= lineNumberLookup.count { return totalLineCount }
        return lineNumberLookup[pureIndex]
    }
    
    /// 预计算 pureIndex → lineNumber 映射表
    /// 在 script/overlaySize/fontSize 变化时重新构建
    private func rebuildLineNumberLookup() {
        let availableWidth = max(50, overlaySize.width - 32)
        var lookup: [Int] = [0] // pureIndex 0 → line 0
        var line = 0
        var currentLineWidth: CGFloat = 0
        
        for char in script.content {
            if char == "\n" {
                line += 1
                currentLineWidth = 0
            } else {
                let charWidth = char.isASCII ? (settings.fontSize * 0.5) : settings.fontSize
                if currentLineWidth + charWidth > availableWidth {
                    line += 1
                    currentLineWidth = charWidth
                } else {
                    currentLineWidth += charWidth
                }
            }
            
            let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !speechManager.isChinesePunctuation(char)
            if isPure {
                lookup.append(line)
            }
        }
        
        lineNumberLookup = lookup
        totalLineCount = line
    }
    
    // MARK: - Gestures
    
    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = overlayOffset
                }
                overlayOffset = CGSize(
                    width: dragStartOffset.width + value.translation.width,
                    height: dragStartOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                isDragging = false
            }
    }
    
    private var resizeGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                if !isResizing {
                    isResizing = true
                    resizeStartSize = overlaySize
                }
                let newWidth = max(200, resizeStartSize.width + value.translation.width)
                let newHeight = max(200, resizeStartSize.height + value.translation.height)
                overlaySize = CGSize(width: newWidth, height: newHeight)
            }
            .onEnded { _ in
                isResizing = false
            }
    }
}

// MARK: - Wrapping Text with Per-Character Highlighting

/// 自定义换行文本视图，支持逐字高亮
struct WrappingHStack: View {
    let chars: [Character]
    let fontSize: Double
    let textColor: Color
    /// 已读文字颜色
    let readColor: Color
    let lineSpacing: Double
    @ObservedObject var speechManager: SpeechRecognitionManager
    let scriptText: String
    
    var body: some View {
        // Use Text with AttributedString for efficient rendering
        Text(attributedContent)
            .font(.system(size: fontSize, weight: .medium))
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }
    
    private var attributedContent: AttributedString {
        var result = AttributedString()
        
        for (index, char) in chars.enumerated() {
            var charStr = AttributedString(String(char))
            
            if speechManager.isCharacterRead(at: index) {
                charStr.foregroundColor = readColor
            } else {
                charStr.foregroundColor = textColor
            }
            
            result.append(charStr)
        }
        
        return result
    }
}
