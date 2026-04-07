# 语音识别重启机制修复记录

[English](Speech_Recognition_Restart_Fix.md) | **中文** | [日本語](Speech_Recognition_Restart_Fix_JP.md)

## 问题现象

用户口播过程中，提词器读着读着就停止高亮和滚动，时间不固定（约 20-40 秒）。

## 根因分析

### Apple Speech API 端侧识别超时

`SFSpeechRecognizer` 的端侧识别（`requiresOnDeviceRecognition = true`）有一个不固定的超时限制（实测 15-40 秒），超时后触发 `isFinal = true` 或报错，识别任务自动结束。

### 旧重启机制的缺陷

旧代码在 `restartRecognition()` 中：

```swift
// ❌ 旧代码
stopListening()           // 销毁 recognitionRequest → 设为 nil
shouldBeListening = true
Task {
    try? await Task.sleep(nanoseconds: 100_000_000) // 100ms 延迟
    self.startListening()  // 才创建新 request
}
```

**问题 1：音频丢失**
- `stopListening()` 将 `recognitionRequest` 设为 `nil`
- 但 `CameraManager` 的音频回调从未停止，持续调用 `appendAudioSampleBuffer()`
- `guard let request = recognitionRequest else { return }` — request 为 nil，音频帧被静默丢弃
- 100ms 延迟期间所有音频数据丢失

**问题 2：旧 task cancel 回调触发多余重启**
- 调用 `recognitionTask?.cancel()` 后，Apple 框架会异步回调一次 error
- 该回调中 `hasError == true`，又触发 `restartRecognition()`
- 刚创建的新 task 被立即取消 → 死循环，完全无识别结果

## 修复方案

### 1. 代次计数器（taskGeneration）

每次创建新 recognition task 时递增 `taskGeneration`，回调中检查代次是否匹配。旧 task 的 cancel 回调因代次不匹配被安全忽略，不会触发多余重启。

```swift
private var taskGeneration: Int = 0

private func startRecognitionTask(with recognizer: SFSpeechRecognizer) {
    taskGeneration += 1
    let currentGen = taskGeneration
    
    recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
        Task { @MainActor in
            // 🔑 忽略已取消 task 的回调
            guard currentGen == self.taskGeneration else { return }
            // ... 处理结果 ...
        }
    }
}
```

### 2. 同步重启无延迟

去掉旧代码的 `Task.sleep(100ms)`，cancel 旧 task 后立即创建新的 request 和 task，将音频丢失窗口从 100ms+ 缩短到微秒级。

### 3. 看门狗定时器（Watchdog）

每 1 秒检查一次，如果超过 3 秒没有收到识别结果，自动强制重启。兜底处理识别引擎静默挂掉（既不报错也不报结束）的极端情况。

### 4. 重启风暴保护

连续重启超过 5 次时，延迟 500ms 再试，防止 error → restart → error 的死循环。

## 修改文件

| 文件 | 改动 |
|------|------|
| `SpeechRecognitionManager.swift` | 重写重启机制，新增 taskGeneration / watchdog / storm protection |

## 性能影响

- 看门狗：1 秒间隔的轻量 Timer + 一次时间差比较，开销可忽略
- 重启：无 `sleep` 延迟，同步完成
- 所有逻辑在 `@MainActor` 上，无额外线程开销
