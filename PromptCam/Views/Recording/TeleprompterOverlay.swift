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
                    }
                    .onChange(of: speechManager.currentMatchIndex) { newIndex in
                        withAnimation(.easeInOut(duration: 0.3)) {
                            // Scroll to the current reading segment
                            if let targetSegment = scriptSegments.last(where: { $0.id <= newIndex }) {
                                proxy.scrollTo("segment_\(targetSegment.id)", anchor: .center)
                            }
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
    
    // MARK: - Script Text View with Segment-level Highlighting
    
    private var scriptSegments: [(id: Int, text: String)] {
        var segments: [(id: Int, text: String)] = []
        var currentText = ""
        var currentPureCount = 0
        var segmentStartId = 0
        
        for char in script.content {
            currentText.append(char)
            let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !speechManager.isChinesePunctuation(char)
            if isPure {
                currentPureCount += 1
            }
            
            if char == "。" || char == "！" || char == "？" || char == "\n" {
                if !currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    segments.append((id: segmentStartId, text: currentText))
                } else if !currentText.isEmpty && !segments.isEmpty {
                    let lastIndex = segments.count - 1
                    segments[lastIndex].text.append(currentText)
                }
                segmentStartId += currentPureCount
                currentPureCount = 0
                currentText = ""
            }
        }
        
        if !currentText.isEmpty {
            segments.append((id: segmentStartId, text: currentText))
        }
        
        return segments
    }
    
    private var scriptTextView: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(scriptSegments, id: \.id) { segment in
                WrappingHStack(
                    chars: Array(segment.text),
                    fontSize: settings.fontSize,
                    textColor: settings.textColor,
                    speechManager: speechManager,
                    baseIndex: segment.id
                )
                .id("segment_\(segment.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    let baseIndex: Int
    
    var body: some View {
        // Use Text with AttributedString for efficient rendering
        Text(attributedContent)
            .font(.system(size: fontSize, weight: .medium))
            .lineSpacing(8)
            .fixedSize(horizontal: false, vertical: true)
    }
    
    private var attributedContent: AttributedString {
        var result = AttributedString()
        var pureCountInSegment = 0
        
        for (_, char) in chars.enumerated() {
            var charStr = AttributedString(String(char))
            
            let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !speechManager.isChinesePunctuation(char)
            if isPure {
                pureCountInSegment += 1
            }
            
            if (baseIndex + pureCountInSegment) <= speechManager.currentMatchIndex {
                // Already read — highlight color
                charStr.foregroundColor = Color.highlightGreen
            } else {
                // Not yet read — normal color
                charStr.foregroundColor = textColor
            }
            
            result.append(charStr)
        }
        
        return result
    }
}
