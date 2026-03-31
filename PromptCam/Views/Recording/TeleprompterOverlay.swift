import SwiftUI

/// 提词器透明覆层 — 核心视图
/// 支持拖动位置、缩放大小、文字滚动、已读高亮
struct TeleprompterOverlay: View {
    let script: Script
    @ObservedObject var speechManager: SpeechRecognitionManager
    @EnvironmentObject var settings: AppSettings
    
    // Overlay position & size
    @State private var overlayOffset: CGSize = .zero
    @State private var overlaySize: CGSize = CGSize(width: UIScreen.main.bounds.width - 40, height: 400)
    @State private var isDragging = false
    @State private var isResizing = false
    
    // For drag gesture
    @State private var dragStartOffset: CGSize = .zero
    // For resize gesture
    @State private var resizeStartSize: CGSize = .zero
    
    // Scroll state
    @State private var scrollProxy: ScrollViewProxy?
    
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
                            .padding(16)
                    }
                    .onAppear {
                        scrollProxy = proxy
                        rebuildLineNumberLookup()
                    }
                    .onChange(of: speechManager.currentMatchIndex) { newIndex in
                        withAnimation(.easeOut(duration: 0.15)) {
                            let line = getLineNumber(forPureIndex: newIndex)
                            
                            // 补偿语音识别延迟：提前 3 行，快速口播时下一行始终在最佳视野区
                            let lookAheadOffset = 0
                            let targetLine = line + lookAheadOffset
                            
                            proxy.scrollTo("line_\(targetLine)", anchor: .center)
                        }
                    }
                    .onChange(of: overlaySize) { _ in rebuildLineNumberLookup() }
                    .onChange(of: settings.fontSize) { _ in rebuildLineNumberLookup() }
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
    
    // MARK: - Script Text View with Character-level Highlighting
    
    private var scriptTextView: some View {
        // ZStack 用于铺设看不见的行锚点，实现与 Text 组件的完美换行滚动映射
        ZStack(alignment: .topLeading) {
            
            // 底层：透明锚点，高度模拟真实的行高
            let totalLines = getLineNumber(forPureIndex: script.content.count) + 5
            VStack(spacing: 0) {
                ForEach(0..<totalLines, id: \.self) { line in
                    Color.clear
                        // UIFont lineHeight 一般是 fontSize 的 1.2 倍，加上 lineSpacing=8
                        .frame(width: 10, height: settings.fontSize * 1.2 + 8)
                        .id("line_\(line)")
                }
            }
            
            // 表层：原封不动的完美换行文字
            let chars = Array(script.content)
            WrappingHStack(chars: chars, fontSize: settings.fontSize, textColor: settings.textColor, speechManager: speechManager, scriptText: script.content)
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
    @ObservedObject var speechManager: SpeechRecognitionManager
    let scriptText: String
    
    var body: some View {
        // Use Text with AttributedString for efficient rendering
        Text(attributedContent)
            .font(.system(size: fontSize, weight: .medium))
            .lineSpacing(8)
            .fixedSize(horizontal: false, vertical: true)
    }
    
    private var attributedContent: AttributedString {
        var result = AttributedString()
        
        for (index, char) in chars.enumerated() {
            var charStr = AttributedString(String(char))
            
            if speechManager.isCharacterRead(at: index) {
                charStr.foregroundColor = Color.highlightGreen
            } else {
                charStr.foregroundColor = textColor
            }
            
            result.append(charStr)
        }
        
        return result
    }
}
