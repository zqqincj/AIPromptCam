import SwiftUI
import AVFoundation

/// 摄像头预览视图（桥接 UIKit 的 AVCaptureVideoPreviewLayer）
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    let isMirrored: Bool
    
    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.session = session
        return view
    }
    
    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        uiView.updateMirror(isMirrored: isMirrored)
    }
}

class CameraPreviewUIView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    
    var session: AVCaptureSession? {
        didSet {
            guard let session = session else { return }
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = bounds
            self.layer.addSublayer(layer)
            previewLayer = layer
        }
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
    
    func updateMirror(isMirrored: Bool) {
        if isMirrored {
            previewLayer?.transform = CATransform3DMakeScale(-1, 1, 1)
        } else {
            previewLayer?.transform = CATransform3DIdentity
        }
    }
}
