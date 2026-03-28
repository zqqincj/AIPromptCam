import AVFoundation
import Photos
import SwiftUI

class CameraManager: NSObject, ObservableObject {
    @Published var isSessionRunning = false
    @Published var cameraPosition: CameraPosition = .front
    @Published var isMirrored = false
    
    let session = AVCaptureSession()
    private var videoDeviceInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "com.promptcam.camera.session")
    
    private var currentRecordingURL: URL?
    var onRecordingFinished: ((URL?, Error?) -> Void)?
    
    // MARK: - Setup
    
    func configure() {
        sessionQueue.async { [weak self] in
            self?.setupSession()
        }
    }
    
    private func setupSession() {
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
        
        // Movie output
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            
            if let connection = movieOutput.connection(with: .video) {
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode = .auto
                }
            }
        }
        
        session.commitConfiguration()
    }
    
    // MARK: - Session Control
    
    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            self.session.startRunning()
            DispatchQueue.main.async {
                self.isSessionRunning = true
            }
        }
    }
    
    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async {
                self.isSessionRunning = false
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
                
                // Remove existing video input
                if let currentInput = self.videoDeviceInput {
                    self.session.removeInput(currentInput)
                }
                
                // Add new input
                if self.session.canAddInput(newInput) {
                    self.session.addInput(newInput)
                    self.videoDeviceInput = newInput
                }
                
                // Update mirror for video connection
                if let connection = self.movieOutput.connection(with: .video) {
                    if connection.isVideoMirroringSupported {
                        connection.isVideoMirrored = (newPosition == .front)
                    }
                }
                
                self.session.commitConfiguration()
                
                DispatchQueue.main.async {
                    self.cameraPosition = newPosition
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
            self?.movieOutput.startRecording(to: outputURL, recordingDelegate: self!)
        }
    }
    
    func stopRecording() {
        guard movieOutput.isRecording else { return }
        movieOutput.stopRecording()
    }
    
    func saveToPhotoLibrary(url: URL, completion: @escaping (Bool, Error?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized else {
                completion(false, NSError(domain: "PromptCam", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有相册访问权限"]))
                return
            }
            
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                DispatchQueue.main.async {
                    completion(success, error)
                }
            }
        }
    }
    
    // MARK: - Helpers
    
    private func videoDevice(for position: CameraPosition) -> AVCaptureDevice? {
        let avPosition: AVCaptureDevice.Position = position == .front ? .front : .back
        
        // Prefer dual/wide camera for back, true depth for front
        if avPosition == .back {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        } else {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.onRecordingFinished?(outputFileURL, error)
        }
    }
}
