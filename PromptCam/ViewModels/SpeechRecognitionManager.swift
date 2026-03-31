import Speech
import AVFoundation

/// 管理语音识别和口播稿文字匹配
@MainActor
class SpeechRecognitionManager: ObservableObject {
    // MARK: - Published State
    
    /// 当前匹配到的字符索引（口播稿中已读到的位置）
    @Published var currentMatchIndex: Int = 0
    
    /// 是否正在识别
    @Published var isListening: Bool = false
    
    /// 实时识别到的文字（用于调试显示）
    @Published var recognizedText: String = ""
    
    /// 授权状态
    @Published var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    
    // MARK: - Private Properties
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    nonisolated(unsafe) private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    
    /// 是否应该保持监听（用于防止在延时重启过程中被彻底停止）
    private var shouldBeListening: Bool = false
    
    /// 口播稿内容（去除标点后的纯文字）
    private var scriptCharacters: [Character] = []
    /// 原始口播稿
    private var scriptText: String = ""
    /// 上一次识别文本长度，用于算增量
    private var lastRecognizedLength: Int = 0
    
    /// 预计算映射：originalIndex → 该位置处（含）已出现的纯文字数量，用于 O(1) isCharacterRead
    private var pureCountAtIndex: [Int] = []
    
    // MARK: - Initialization
    
    init() {
        checkAuthorization()
    }
    
    // MARK: - Authorization
    
    nonisolated func checkAuthorization() {
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor [weak self] in
                self?.authorizationStatus = status
            }
        }
    }
    
    // MARK: - Script Setup
    
    /// 设置口播稿内容
    func setScript(_ text: String) {
        scriptText = text
        scriptCharacters = text.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }.map { $0 }
        
        // 预计算 originalIndex → pureCount 映射表，将 isCharacterRead 从 O(n) 降至 O(1)
        var count = 0
        pureCountAtIndex = []
        pureCountAtIndex.reserveCapacity(text.count)
        for char in text {
            let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !isChinesePunctuation(char)
            if isPure { count += 1 }
            pureCountAtIndex.append(count)
        }
        
        currentMatchIndex = 0
        lastRecognizedLength = 0
    }
    
    /// 重置匹配位置
    func resetPosition() {
        currentMatchIndex = 0
        lastRecognizedLength = 0
        recognizedText = ""
    }
    
    // MARK: - Start/Stop Recognition
    
    /// 开始语音识别（使用外部音频源，不自己启动 AVAudioEngine）
    func startListening() {
        guard authorizationStatus == .authorized else {
            print("Speech recognition not authorized")
            return
        }
        
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            print("Speech recognizer not available")
            return
        }
        
        // Stop any existing task
        stopListening()
        
        shouldBeListening = true
        
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        
        // 优先使用端侧识别：延迟 ~0.1-0.3s（云端需 ~0.5-1.5s）
        // 对于"跟读速度"场景，实时性远比准确率重要
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        
        recognitionRequest = request
        
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let isFinal = result?.isFinal ?? false
            let text = result?.bestTranscription.formattedString
            let hasError = error != nil
            
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                
                if let text = text {
                    self.recognizedText = text
                    self.matchTextToScript(recognizedFullText: text)
                }
                
                if hasError || isFinal {
                    if self.isListening && self.shouldBeListening {
                        self.restartRecognition()
                    }
                }
            }
        }
        
        isListening = true
        print("[SpeechManager] Started listening")
    }
    
    func stopListening() {
        shouldBeListening = false
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        isListening = false
    }
    
    /// 接收来自摄像头的音频数据（由 CameraManager 调用）
    nonisolated func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        // Convert CMSampleBuffer to PCMBuffer and append to recognition request
        guard let request = recognitionRequest else { return }
        request.appendAudioSampleBuffer(sampleBuffer)
    }
    
    // MARK: - Restart
    
    private func restartRecognition() {
        guard shouldBeListening else { return }
        let savedIndex = currentMatchIndex
        
        // 这里只是内部重启，不是用户主动停止，所以要手动还原 shouldBeListening
        stopListening()
        shouldBeListening = true
        
        currentMatchIndex = savedIndex
        lastRecognizedLength = 0
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            try? await Task.sleep(nanoseconds: 100_000_000) // 缩短重启空窗期
            if self.shouldBeListening {
                self.startListening()
            }
        }
    }
    
    // MARK: - Text Matching Algorithm
    
    /// 核心匹配算法：将语音识别结果与口播稿进行逐字匹配
    private func matchTextToScript(recognizedFullText: String) {
        let recognizedChars = recognizedFullText.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }
        
        // 当识别引擎撤回/缩短文本时，重新同步长度，跳过本轮
        // 避免已处理字符被重新匹配导致游标误跳
        if lastRecognizedLength > recognizedChars.count {
            lastRecognizedLength = recognizedChars.count
            return
        }
        
        let newChars = Array(recognizedChars.dropFirst(lastRecognizedLength))
        guard !newChars.isEmpty else { return }
        
        lastRecognizedLength = recognizedChars.count
        
        var matchIndex = currentMatchIndex
        
        for (idx, char) in newChars.enumerated() {
            guard matchIndex < scriptCharacters.count else { break }
            
            // 直接匹配（当前期望位置完美命中）
            if char == scriptCharacters[matchIndex] {
                matchIndex += 1
                continue
            }
            
            // 容错匹配：在前方 +8 窗口中查找
            let lookAhead = min(matchIndex + 8, scriptCharacters.count)
            for i in (matchIndex + 1)..<lookAhead {
                if char == scriptCharacters[i] {
                    let jumpDistance = i - matchIndex
                    
                    if jumpDistance <= 2 {
                        // 跳跃 1-2 个字：可能只是一个口误或漏字，允许单字匹配
                        matchIndex = i + 1
                    } else {
                        // 跳跃 3+ 个字：需要后续字符连续匹配确认
                        // 防止"的/是/了/在"等高频字在 +8 窗口内的巧合误跳
                        let nextRecIdx = idx + 1
                        let nextScriptIdx = i + 1
                        if nextRecIdx < newChars.count &&
                           nextScriptIdx < scriptCharacters.count &&
                           newChars[nextRecIdx] == scriptCharacters[nextScriptIdx] {
                            // 确认：后续字符也匹配，这是真正的语句跳跃
                            matchIndex = i + 1
                        }
                        // else: 忽略这个巧合匹配，等待更确定的信号
                    }
                    break
                }
            }
        }
        
        // 只前进不后退
        if matchIndex > currentMatchIndex {
            currentMatchIndex = matchIndex
        }
    }
    
    // MARK: - Helpers
    
    nonisolated func isChinesePunctuation(_ char: Character) -> Bool {
        let punctuations: Set<Character> = [
            "，", "。", "！", "？", "、", "；", "：",
            "\u{201c}", "\u{201d}", "\u{2018}", "\u{2019}",
            "（", "）", "【", "】",
            "《", "》", "\u{2026}", "\u{2014}", "～", "\n"
        ]
        return punctuations.contains(char)
    }
    
    /// 计算口播稿中某个原始字符位置对应的匹配进度（O(1) 查表）
    func isCharacterRead(at originalIndex: Int) -> Bool {
        guard originalIndex < pureCountAtIndex.count else { return false }
        return pureCountAtIndex[originalIndex] <= currentMatchIndex
    }
}
