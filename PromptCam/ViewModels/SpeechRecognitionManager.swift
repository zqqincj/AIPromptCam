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
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    /// 口播稿内容（去除标点后的纯文字）
    private var scriptCharacters: [Character] = []
    /// 原始口播稿
    private var scriptText: String = ""
    /// 上一次识别文本长度，用于算增量
    private var lastRecognizedLength: Int = 0
    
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
        // 将口播稿拆分为字符数组（去除标点和空格，只保留有意义的文字）
        scriptCharacters = text.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }.map { $0 }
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
        
        do {
            // Configure audio session for recording
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            
            try startRecognitionPipeline(recognizer: recognizer)
            isListening = true
        } catch {
            print("Failed to start recognition: \(error)")
        }
    }
    
    func stopListening() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        
        isListening = false
    }
    
    // MARK: - Recognition Pipeline
    
    private func startRecognitionPipeline(recognizer: SFSpeechRecognizer) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = false
        
        // Use on-device recognition if available for lower latency
        if #available(iOS 13, *) {
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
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
                    if self.isListening {
                        self.restartRecognition()
                    }
                }
            }
        }
        
        // Configure audio engine
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [request] buffer, _ in
            request.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
    }
    
    private func restartRecognition() {
        // Save current state
        let savedIndex = currentMatchIndex
        
        stopListening()
        
        // Restore state
        currentMatchIndex = savedIndex
        lastRecognizedLength = 0 // Reset since new session
        
        // Small delay before restart
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.startListening()
        }
    }
    
    // MARK: - Text Matching Algorithm
    
    /// 核心匹配算法：将语音识别结果与口播稿进行逐字匹配
    private func matchTextToScript(recognizedFullText: String) {
        // 提取识别文字的纯字符（去除标点空格）
        let recognizedChars = recognizedFullText.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }
        
        // 只处理新增的部分
        let newChars = String(recognizedChars.dropFirst(lastRecognizedLength))
        guard !newChars.isEmpty else { return }
        
        lastRecognizedLength = recognizedChars.count
        
        // 尝试匹配新增的字符
        var matchIndex = currentMatchIndex
        
        for char in newChars {
            guard matchIndex < scriptCharacters.count else { break }
            
            // 直接匹配
            if char == scriptCharacters[matchIndex] {
                matchIndex += 1
                continue
            }
            
            // 容错匹配：在前方窗口中查找（允许跳过最多2个字）
            let lookAhead = min(matchIndex + 3, scriptCharacters.count)
            for i in (matchIndex + 1)..<lookAhead {
                if char == scriptCharacters[i] {
                    matchIndex = i + 1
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
    
    private func isChinesePunctuation(_ char: Character) -> Bool {
        let punctuations: Set<Character> = [
            "，", "。", "！", "？", "、", "；", "：",
            "\u{201c}", "\u{201d}", "\u{2018}", "\u{2019}",
            "（", "）", "【", "】",
            "《", "》", "\u{2026}", "\u{2014}", "～", "\n"
        ]
        return punctuations.contains(char)
    }
    
    /// 计算口播稿中某个原始字符位置对应的匹配进度
    /// 返回：该位置是否已被读过
    func isCharacterRead(at originalIndex: Int) -> Bool {
        // 将原始索引转换为纯文字索引
        let prefix = String(scriptText.prefix(originalIndex + 1))
        let pureCount = prefix.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }.count
        
        return pureCount <= currentMatchIndex
    }
}
