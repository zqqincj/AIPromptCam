# Speech Recognition Restart Mechanism Fix Log

**English** | [中文](Speech_Recognition_Restart_Fix_CN.md) | [日本語](Speech_Recognition_Restart_Fix_JP.md)

## Problem Symptom

During user speech, the teleprompter would randomly stop highlighting and scrolling at unpredictable intervals (~20–40 seconds).

## Root Cause Analysis

### Apple Speech API On-device Recognition Timeout

`SFSpeechRecognizer`'s on-device recognition (`requiresOnDeviceRecognition = true`) has a variable timeout limit (observed: 15–40 seconds). After timeout, it triggers `isFinal = true` or throws an error, and the recognition task automatically terminates.

### Flaws in the Old Restart Mechanism

The old code in `restartRecognition()`:

```swift
// ❌ Old code
stopListening()           // Destroys recognitionRequest → sets to nil
shouldBeListening = true
Task {
    try? await Task.sleep(nanoseconds: 100_000_000) // 100ms delay
    self.startListening()  // Only then creates new request
}
```

**Issue 1: Audio Loss**
- `stopListening()` sets `recognitionRequest` to `nil`
- But `CameraManager`'s audio callback never stops, continuously calling `appendAudioSampleBuffer()`
- `guard let request = recognitionRequest else { return }` — request is nil, audio frames are silently discarded
- All audio data during the 100ms delay is lost

**Issue 2: Old Task Cancel Callback Triggers Redundant Restarts**
- After calling `recognitionTask?.cancel()`, the Apple framework asynchronously fires one error callback
- In that callback, `hasError == true`, which triggers another `restartRecognition()`
- The newly created task gets immediately cancelled → infinite loop, zero recognition results

## Fix Implementation

### 1. Generation Counter (taskGeneration)

Increment `taskGeneration` each time a new recognition task is created. Callbacks check whether their generation matches. Old task cancel callbacks are safely ignored due to generation mismatch, preventing redundant restarts.

```swift
private var taskGeneration: Int = 0

private func startRecognitionTask(with recognizer: SFSpeechRecognizer) {
    taskGeneration += 1
    let currentGen = taskGeneration
    
    recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
        Task { @MainActor in
            // 🔑 Ignore callbacks from cancelled tasks
            guard currentGen == self.taskGeneration else { return }
            // ... handle results ...
        }
    }
}
```

### 2. Synchronous Restart Without Delay

Removed the old `Task.sleep(100ms)`. After cancelling the old task, immediately create a new request and task, reducing the audio loss window from 100ms+ to microsecond-level.

### 3. Watchdog Timer

Checks every 1 second; if no recognition result is received for more than 3 seconds, forces an automatic restart. Acts as a safety net for the edge case where the recognition engine silently hangs (neither reporting an error nor signaling completion).

### 4. Restart Storm Protection

When consecutive restarts exceed 5 times, adds a 500ms delay before the next retry, preventing the error → restart → error infinite loop.

## Modified Files

| File | Changes |
|------|---------|
| `SpeechRecognitionManager.swift` | Rewrote restart mechanism, added taskGeneration / watchdog / storm protection |

## Performance Impact

- Watchdog: Lightweight Timer at 1-second intervals + single timestamp comparison, negligible overhead
- Restart: No `sleep` delay, completes synchronously
- All logic runs on `@MainActor`, no additional thread overhead
