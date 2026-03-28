import Foundation

enum RecordingStatus: Equatable {
    case idle
    case countdown(remaining: Int)
    case recording(duration: TimeInterval)
    case paused(duration: TimeInterval)
    
    var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }
    
    var isCountingDown: Bool {
        if case .countdown = self { return true }
        return false
    }
    
    var displayTime: String {
        let seconds: TimeInterval
        switch self {
        case .recording(let d), .paused(let d):
            seconds = d
        default:
            return "00:00"
        }
        
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

enum CameraPosition {
    case front
    case back
    
    var toggled: CameraPosition {
        self == .front ? .back : .front
    }
}
