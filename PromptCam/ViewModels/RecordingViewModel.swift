import SwiftUI
import Combine

@MainActor
class RecordingViewModel: ObservableObject {
    @Published var recordingStatus: RecordingStatus = .idle
    @Published var showSettings = false
    @Published var showScriptEditor = false
    @Published var savingVideo = false
    @Published var saveSuccess = false
    @Published var errorMessage: String?
    
    let cameraManager = CameraManager()
    let speechManager = SpeechRecognitionManager()
    
    private var recordingTimer: Timer?
    private var recordingStartTime: Date?
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        cameraManager.onRecordingFinished = { [weak self] url, error in
            Task { @MainActor [weak self] in
                if let url = url {
                    self?.handleRecordingFinished(url: url)
                } else if let error = error {
                    self?.errorMessage = "录制失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    // MARK: - Recording Control
    
    func toggleRecording(settings: AppSettings) {
        switch recordingStatus {
        case .idle:
            if settings.countdownDuration > 0 {
                startCountdown(from: Int(settings.countdownDuration), settings: settings)
            } else {
                startRecording(settings: settings)
            }
        case .recording:
            stopRecording()
        case .countdown:
            cancelCountdown()
        case .paused:
            break
        }
    }
    
    private var countdownTask: Task<Void, Never>?
    
    private func startCountdown(from count: Int, settings: AppSettings) {
        recordingStatus = .countdown(remaining: count)
        
        countdownTask = Task { [weak self] in
            var remaining = count
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                remaining -= 1
                if remaining <= 0 {
                    self?.startRecording(settings: settings)
                } else {
                    self?.recordingStatus = .countdown(remaining: remaining)
                }
            }
        }
    }
    
    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        recordingStatus = .idle
    }
    
    private func startRecording(settings: AppSettings) {
        cameraManager.startRecording()
        recordingStartTime = Date()
        recordingStatus = .recording(duration: 0)
        
        // Start duration timer
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, let startTime = self.recordingStartTime else { return }
                let duration = Date().timeIntervalSince(startTime)
                self.recordingStatus = .recording(duration: duration)
            }
        }
        
        // Start speech recognition if AI follow mode
        if settings.promptMode == .aiFollow {
            speechManager.startListening()
        }
    }
    
    private func stopRecording() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingStartTime = nil
        
        cameraManager.stopRecording()
        speechManager.stopListening()
        
        recordingStatus = .idle
    }
    
    private func handleRecordingFinished(url: URL) {
        savingVideo = true
        cameraManager.saveToPhotoLibrary(url: url) { [weak self] success, error in
            Task { @MainActor [weak self] in
                self?.savingVideo = false
                if success {
                    self?.saveSuccess = true
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    self?.saveSuccess = false
                } else {
                    self?.errorMessage = error?.localizedDescription ?? "保存失败"
                }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
    
    // MARK: - Camera Control
    
    func switchCamera() {
        cameraManager.switchCamera()
    }
    
    func toggleMirror() {
        cameraManager.isMirrored.toggle()
    }
}
