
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

    /// 是否应该保持监听
    private var shouldBeListening: Bool = false

    /// 口播稿内容（去除标点后的纯文字）
    private var scriptCharacters: [Character] = []

    /// 原始口播稿
    private var scriptText: String = ""

    /// 上一次识别文本长度，用于计算增量
    private var lastRecognizedLength: Int = 0

    /// 暂存尚未确认的跳跃匹配位置
    private var pendingMatchIndex: Int? = nil

    /// 预计算映射：originalIndex → 该位置处（含）已出现的纯文字数量
    private var pureCountAtIndex: [Int] = []

    /// 任务代次：每次创建新 task 递增，用于忽略已取消 task 的回调
    private var taskGeneration: Int = 0

    /// 看门狗：上次收到识别结果的时间
    private var lastResultTime: Date = Date()

    /// 看门狗定时器
    private var watchdogTimer: Timer?

    /// 连续重启计数
    private var consecutiveRestarts: Int = 0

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

        // 预计算 originalIndex → pureCount 映射表
        var count = 0
        pureCountAtIndex = []
        pureCountAtIndex.reserveCapacity(text.count)

        for char in text {
            let isPure = !char.isPunctuation &&
                !char.isWhitespace &&
                !char.isNewline &&
                !isChinesePunctuation(char)

            if isPure {
                count += 1
            }

            pureCountAtIndex.append(count)
        }

        currentMatchIndex = 0
        lastRecognizedLength = 0
        pendingMatchIndex = nil
    }

    /// 重置匹配位置
    func resetPosition() {
        currentMatchIndex = 0
        lastRecognizedLength = 0
        pendingMatchIndex = nil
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

        stopListening()

        shouldBeListening = true
        consecutiveRestarts = 0

        startRecognitionTask(with: recognizer)
        startWatchdog()

        print("[SpeechManager] Started listening")
    }

    func stopListening() {
        shouldBeListening = false

        watchdogTimer?.invalidate()
        watchdogTimer = nil

        consecutiveRestarts = 0
        taskGeneration += 1

        recognitionTask?.cancel()
        recognitionTask = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        isListening = false
        pendingMatchIndex = nil
    }

    /// 接收来自摄像头的音频数据（由 CameraManager 调用）
    nonisolated func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let request = recognitionRequest else { return }
        request.appendAudioSampleBuffer(sampleBuffer)
    }

    // MARK: - Internal Recognition Task

    /// 创建 request + task 并开始识别
    private func startRecognitionTask(with recognizer: SFSpeechRecognizer) {
        taskGeneration += 1
        let currentGen = taskGeneration

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        // 优先使用端侧识别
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

                // 忽略已取消 task 的回调
                guard currentGen == self.taskGeneration else { return }

                if let text = text {
                    self.recognizedText = text
                    self.matchTextToScript(recognizedFullText: text)

                    self.lastResultTime = Date()
                    self.consecutiveRestarts = 0
                }

                if hasError || isFinal {
                    if self.isListening && self.shouldBeListening {
                        self.restartRecognition()
                    }
                }
            }
        }

        isListening = true
        lastResultTime = Date()
    }

    // MARK: - Restart

    private func restartRecognition() {
        guard shouldBeListening else { return }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else { return }

        consecutiveRestarts += 1

        // 防止重启风暴
        if consecutiveRestarts > 5 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)

                guard let self = self, self.shouldBeListening else { return }

                self.consecutiveRestarts = 0
                self.restartRecognition()
            }

            return
        }

        let savedIndex = currentMatchIndex

        // 清理旧 task
        recognitionTask?.cancel()
        recognitionTask = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        // 恢复匹配状态
        currentMatchIndex = savedIndex
        lastRecognizedLength = 0
        pendingMatchIndex = nil

        // 立即创建新 task
        startRecognitionTask(with: recognizer)

        print("[SpeechManager] Restart #\(consecutiveRestarts), matchIndex=\(savedIndex)")
    }

    // MARK: - Watchdog

    /// 看门狗：兜底识别引擎静默挂掉的情况
    private func startWatchdog() {
        watchdogTimer?.invalidate()

        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self,
                      self.isListening,
                      self.shouldBeListening else {
                    return
                }

                let silenceDuration = Date().timeIntervalSince(self.lastResultTime)

                if silenceDuration > 3.0 {
                    print("[SpeechManager] Watchdog: \(String(format: "%.1f", silenceDuration))s silence, forcing restart")
                    self.restartRecognition()
                }
            }
        }
    }

    // MARK: - Text Matching Algorithm

    /// 核心匹配算法：将语音识别结果与口播稿进行逐字匹配
    private func matchTextToScript(recognizedFullText: String) {
        let recognizedChars = recognizedFullText.filter { char in
            !char.isPunctuation &&
            !char.isWhitespace &&
            !char.isNewline &&
            !isChinesePunctuation(char)
        }

        // 识别引擎撤回或缩短文本时，重新同步长度
        if lastRecognizedLength > recognizedChars.count {
            lastRecognizedLength = recognizedChars.count
            pendingMatchIndex = nil
            return
        }

        let newChars = Array(recognizedChars.dropFirst(lastRecognizedLength))

        guard !newChars.isEmpty else { return }

        lastRecognizedLength = recognizedChars.count

        var matchIndex = currentMatchIndex

        for (idx, char) in newChars.enumerated() {
            guard matchIndex < scriptCharacters.count else {
                pendingMatchIndex = nil
                break
            }

            // 第一优先级：确认上一批识别结果留下的候选位置
            if let pendingIndex = pendingMatchIndex {
                pendingMatchIndex = nil

                let nextScriptIndex = pendingIndex + 1

                if nextScriptIndex < scriptCharacters.count,
                   char == scriptCharacters[nextScriptIndex] {

                    // 候选位置及其后续字符连续匹配，确认跳跃
                    matchIndex = pendingIndex + 2
                    continue
                }
            }

            // 第二优先级：直接匹配当前期望字符
            if char == scriptCharacters[matchIndex] {
                matchIndex += 1
                continue
            }

            // 第三优先级：向前搜索最多 12 个字符
            let searchEnd = min(matchIndex + 13, scriptCharacters.count)

            if matchIndex + 1 < searchEnd {
                for i in (matchIndex + 1)..<searchEnd {
                    if char == scriptCharacters[i] {
                        let jumpDistance = i - matchIndex

                        if jumpDistance <= 2 {
                            // 跳过 1-2 个字，允许直接匹配
                            matchIndex = i + 1
                        } else {
                            // 跳过 3 个字及以上，需要后续字符确认
                            let nextRecIdx = idx + 1
                            let nextScriptIdx = i + 1

                            if nextRecIdx < newChars.count {
                                // 同一批识别结果中已有后续字符
                                if nextScriptIdx < scriptCharacters.count,
                                   newChars[nextRecIdx] == scriptCharacters[nextScriptIdx] {

                                    matchIndex = i + 1
                                }
                            } else {
                                // 当前批次结束，暂存候选位置
                                // 等待下一批识别文字确认
                                pendingMatchIndex = i
                            }
                        }

                        break
                    }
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
        guard originalIndex >= 0,
              originalIndex < pureCountAtIndex.count else {
            return false
        }

        return pureCountAtIndex[originalIndex] <= currentMatchIndex
    }
}
