import SwiftUI

/// 拍摄提词主视图 — 整合摄像头预览、提词覆层、录制控制
struct RecordingView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var storage: StorageService
    @StateObject private var viewModel = RecordingViewModel()
    
    @State var script: Script
    @State private var selectedMode = 1 // 0=AI对口型, 1=拍摄提词, 2=悬浮提词, 3=全屏提词
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            // Layer 1: Camera Preview (full screen)
            CameraPreviewView(
                session: viewModel.cameraManager.session,
                isMirrored: viewModel.cameraManager.isMirrored
            )
            .ignoresSafeArea()
            
            // Layer 2: Teleprompter Overlay
            TeleprompterOverlay(
                script: script,
                speechManager: viewModel.speechManager,
                currentScript: $script
            )
                .environmentObject(settings)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 60)
            
            // Layer 3: UI Controls
            VStack(spacing: 0) {
                // Top toolbar
                topToolbar
                
                Spacer()
                
                // Countdown display
                if case .countdown(let remaining) = viewModel.recordingStatus {
                    countdownView(remaining: remaining)
                }
                
                // Recording time display
                if viewModel.recordingStatus.isRecording {
                    recordingTimeBar
                }
                
                // Recording controls
                RecordingControls(viewModel: viewModel)
                    .environmentObject(settings)
                
                // Bottom mode tabs
                bottomModeTabs
            }
            
            // Save success toast
            if viewModel.saveSuccess {
                saveSuccessToast
            }
            
            // Saving indicator
            if viewModel.savingVideo {
                savingOverlay
            }
        }
        .navigationBarHidden(true)
        .statusBarHidden(viewModel.recordingStatus.isRecording)
        .onAppear {
            viewModel.cameraManager.configure()
            viewModel.cameraManager.startSession()
            viewModel.speechManager.setScript(script.content)
        }
        .onDisappear {
            viewModel.cameraManager.stopSession()
            viewModel.speechManager.stopListening()
        }
        .sheet(isPresented: $viewModel.showSettings) {
            SettingsPanel()
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
        }
        .onChange(of: script.content) { newContent in
            viewModel.speechManager.setScript(newContent)
        }
    }
    
    // MARK: - Top Toolbar
    
    private var topToolbar: some View {
        HStack {
            // Back button
            Button(action: { dismiss() }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.3)))
            }
            
            Spacer()
            
            // Switch camera
            Button(action: { viewModel.switchCamera() }) {
                Image(systemName: "camera.rotate")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.3)))
            }
            
            // Settings
            Button(action: { viewModel.showSettings = true }) {
                Image(systemName: "gearshape")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.3)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
    
    // MARK: - Countdown
    
    private func countdownView(remaining: Int) -> some View {
        Text("\(remaining)")
            .font(.system(size: 80, weight: .bold, design: .rounded))
            .foregroundColor(.white)
            .shadow(color: .black.opacity(0.5), radius: 10)
            .transition(.scale.combined(with: .opacity))
            .animation(.easeOut(duration: 0.3), value: remaining)
    }
    
    // MARK: - Recording Time Bar
    
    private var recordingTimeBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.accentRed)
                .frame(width: 8, height: 8)
                .modifier(PulsingModifier())
            
            Text(viewModel.recordingStatus.displayTime)
                .font(.system(size: 15, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.5))
        )
        .padding(.bottom, 8)
    }
    
    // MARK: - Bottom Mode Tabs
    
    private var bottomModeTabs: some View {
        HStack(spacing: 0) {
            ModeTab(title: "AI对口型", isSelected: selectedMode == 0) { selectedMode = 0 }
            ModeTab(title: "拍摄提词", isSelected: selectedMode == 1) { selectedMode = 1 }
            ModeTab(title: "悬浮提词", isSelected: selectedMode == 2) { selectedMode = 2 }
            ModeTab(title: "全屏提", isSelected: selectedMode == 3) { selectedMode = 3 }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .background(Color.black.opacity(0.3))
    }
    
    // MARK: - Toast & Overlay
    
    private var saveSuccessToast: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.highlightGreen)
                Text("视频已保存到相册")
                    .font(.system(size: 15))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                Capsule()
                    .fill(Color.bgSecondary.opacity(0.95))
            )
            .padding(.bottom, 180)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(), value: viewModel.saveSuccess)
    }
    
    private var savingOverlay: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            
            VStack(spacing: 12) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.2)
                Text("正在保存...")
                    .font(.system(size: 14))
                    .foregroundColor(.white)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.bgSecondary.opacity(0.95))
            )
        }
    }
}

// MARK: - Mode Tab

struct ModeTab: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .white : .white.opacity(0.5))
                
                if isSelected {
                    Capsule()
                        .fill(Color.brandBlue)
                        .frame(width: 24, height: 3)
                } else {
                    Color.clear
                        .frame(height: 3)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pulsing Animation

struct PulsingModifier: ViewModifier {
    @State private var isPulsing = false
    
    func body(content: Content) -> some View {
        content
            .opacity(isPulsing ? 0.3 : 1.0)
            .animation(
                .easeInOut(duration: 0.8)
                .repeatForever(autoreverses: true),
                value: isPulsing
            )
            .onAppear { isPulsing = true }
    }
}
