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
        
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = false
        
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
                    if self.isListening {
                        self.restartRecognition()
                    }
                }
            }
        }
        
        isListening = true
        print("[SpeechManager] Started listening")
    }
    
    func stopListening() {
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
        let savedIndex = currentMatchIndex
        
        stopListening()
        
        currentMatchIndex = savedIndex
        lastRecognizedLength = 0
        
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.startListening()
        }
    }
    
    // MARK: - Text Matching Algorithm
    
    /// 核心匹配算法：将语音识别结果与口播稿进行逐字匹配
    private func matchTextToScript(recognizedFullText: String) {
        let recognizedChars = recognizedFullText.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }
        
        let newChars = String(recognizedChars.dropFirst(lastRecognizedLength))
        guard !newChars.isEmpty else { return }
        
        lastRecognizedLength = recognizedChars.count
        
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
    func isCharacterRead(at originalIndex: Int) -> Bool {
        let prefix = String(scriptText.prefix(originalIndex + 1))
        let pureCount = prefix.filter { char in
            !char.isPunctuation && !char.isWhitespace && !char.isNewline &&
            !isChinesePunctuation(char)
        }.count
        
        return pureCount <= currentMatchIndex
    }
}
