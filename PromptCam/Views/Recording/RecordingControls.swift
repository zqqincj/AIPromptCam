import SwiftUI

/// 录制控制栏（底部：美颜、录制按钮、镜像）
struct RecordingControls: View {
    @ObservedObject var viewModel: RecordingViewModel
    @EnvironmentObject var settings: AppSettings
    
    var body: some View {
        HStack(spacing: 0) {
            // 美颜
            Button(action: {}) {
                VStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                    Text("美颜")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                }
            }
            .frame(maxWidth: .infinity)
            
            // 录制按钮
            Button(action: {
                viewModel.toggleRecording(settings: settings)
            }) {
                ZStack {
                    // Outer ring
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 72, height: 72)
                    
                    // Inner button
                    if viewModel.recordingStatus.isRecording {
                        // Recording: show stop square
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentRed)
                            .frame(width: 28, height: 28)
                    } else {
                        // Idle: show red circle
                        Circle()
                            .fill(Color.recordButtonGradient)
                            .frame(width: 58, height: 58)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            
            // 画面镜像
            Button(action: {
                viewModel.toggleMirror()
            }) {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                    Text("画面镜像")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 16)
        .padding(.bottom, 8)
    }
}
