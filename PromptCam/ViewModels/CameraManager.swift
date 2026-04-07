import AVFoundation
import Photos
import SwiftUI

class CameraManager: NSObject, ObservableObject, @unchecked Sendable {
    @Published var isSessionRunning = false
    @Published var cameraPosition: CameraPosition = .front
    @Published var isMirrored = false
    @Published var permissionGranted = false
    
    let session = AVCaptureSession()
    private var videoDeviceInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.promptcam.camera.session")
    private let audioOutputQueue = DispatchQueue(label: "com.promptcam.audio.output")
    
    private var currentRecordingURL: URL?
    var onRecordingFinished: (@Sendable (URL?, Error?) -> Void)?
    
    /// 音频数据回调，供语音识别使用
    var onAudioBuffer: ((CMSampleBuffer) -> Void)?
    
    // MARK: - Permissions
    
    func requestPermissions() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] videoGranted in
            guard videoGranted else {
                print("Camera permission denied")
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] audioGranted in
                guard audioGranted else {
                    print("Microphone permission denied")
                    return
                }
                Task { @MainActor [weak self] in
                    self?.permissionGranted = true
                }
                self?.setupAudioSession()
                self?.setupSession()
            }
        }
    }
    
    // MARK: - Audio Session
    
    func setupAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try audioSession.setActive(true)
        } catch {
            print("Failed to configure audio session: \(error)")
        }
    }
    
    // MARK: - Setup
    
    func configure() {
        requestPermissions()
    }
    
    private func setupSession() {
        sessionQueue.async { [weak self] in
            self?.configureSession()
        }
    }
    
    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .high
        
        // Video input
        if let device = videoDevice(for: cameraPosition) {
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if session.canAddInput(input) {
                    session.addInput(input)
                    videoDeviceInput = input
                }
            } catch {
                print("Failed to create video input: \(error)")
            }
        }
        
        // Audio input
        if let audioDevice = AVCaptureDevice.default(for: .audio) {
            do {
                let audioInput = try AVCaptureDeviceInput(device: audioDevice)
                if session.canAddInput(audioInput) {
                    session.addInput(audioInput)
                }
            } catch {
                print("Failed to create audio input: \(error)")
            }
        }
        
        // Movie output (for recording)
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            
            if let connection = movieOutput.connection(with: .video) {
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode = .auto
                }
                if connection.isVideoMirroringSupported {
                    connection.isVideoMirrored = (cameraPosition == .front)
                }
            }
        }
        
        // Audio data output (for speech recognition — shares the same mic input)
        audioDataOutput.setSampleBufferDelegate(self, queue: audioOutputQueue)
        if session.canAddOutput(audioDataOutput) {
            session.addOutput(audioDataOutput)
        }
        
        session.commitConfiguration()
    }
    
    // MARK: - Session Control
    
    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            self.session.startRunning()
            Task { @MainActor [weak self] in
                self?.isSessionRunning = true
            }
        }
    }
    
    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
            Task { @MainActor [weak self] in
                self?.isSessionRunning = false
            }
        }
    }
    
    // MARK: - Camera Switch
    
    func switchCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            let newPosition: CameraPosition = self.cameraPosition == .front ? .back : .front
            guard let newDevice = self.videoDevice(for: newPosition) else { return }
            
            do {
                let newInput = try AVCaptureDeviceInput(device: newDevice)
                
                self.session.beginConfiguration()
                
                if let currentInput = self.videoDeviceInput {
                    self.session.removeInput(currentInput)
                }
                
                if self.session.canAddInput(newInput) {
                    self.session.addInput(newInput)
                    self.videoDeviceInput = newInput
                }
                
                if let connection = self.movieOutput.connection(with: .video) {
                    if connection.isVideoMirroringSupported {
                        connection.isVideoMirrored = (newPosition == .front)
                    }
                }
                
                self.session.commitConfiguration()
                
                Task { @MainActor [weak self] in
                    self?.cameraPosition = newPosition
                }
            } catch {
                print("Failed to switch camera: \(error)")
            }
        }
    }
    
    // MARK: - Recording
    
    func startRecording() {
        guard !movieOutput.isRecording else { return }
        
        let tempDir = FileManager.default.temporaryDirectory
        let fileName = "promptcam_\(Date().timeIntervalSince1970).mov"
        let outputURL = tempDir.appendingPathComponent(fileName)
        currentRecordingURL = outputURL
        
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.movieOutput.startRecording(to: outputURL, recordingDelegate: self)
        }
    }
    
    func stopRecording() {
        guard movieOutput.isRecording else { return }
        movieOutput.stopRecording()
    }
    
    func saveToPhotoLibrary(url: URL, completion: @escaping @Sendable (Bool, Error?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized else {
                completion(false, NSError(domain: "PromptCam", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有相册访问权限"]))
                return
            }
            
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                completion(success, error)
            }
        }
    }
    
    // MARK: - Helpers
    
    private func videoDevice(for position: CameraPosition) -> AVCaptureDevice? {
        if position == .back {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        } else {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        onRecordingFinished?(outputFileURL, error)
    }
}

// MARK: - AVCaptureAudioDataOutputSampleBufferDelegate

extension CameraManager: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Forward audio data to speech recognition
        onAudioBuffer?(sampleBuffer)
    }
}
