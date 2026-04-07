# 加快识别与滚动速度 — 全链路延迟分析与优化方案

[English](Speed_Optimization_Full_Pipeline.md) | **中文** | [日本語](Speed_Optimization_Full_Pipeline_JP.md)

用户反馈：快速口播时，提词器的高亮和滚动跟不上阅读速度，存在明显的"滞后感"。本文档记录了从麦克风采集到 UI 滚动的全链路延迟分析，以及最终落地的 6 项优化。

## 延迟来源分析

整条数据链路为：**麦克风音频 → SFSpeechRecognizer → 文本匹配 → @Published 更新 → onChange 触发 → ScrollView 动画滚动**。逐段分析后发现了 **6 个瓶颈点**：

---

### 瓶颈 1️⃣：识别引擎 — 云端模式天然高延迟（~0.5-1.5s）

**位置**：`SpeechRecognitionManager.swift`

```swift
// 优化前
request.requiresOnDeviceRecognition = false // 故意设为 false
```

**问题**：当前强制使用云端识别。虽然准确率稍高，但网络往返延迟**额外增加 0.3-1s**。对于"跟读速度"这个场景，实时性比准确率更重要。

**优化**：优先使用端侧识别（`requiresOnDeviceRecognition = true`）。iPhone 的 Neural Engine 在中文部分识别上已经足够好，且延迟可降至 **~0.1-0.3s**。

```swift
// 优化后
// 优先使用端侧识别：延迟 ~0.1-0.3s（云端需 ~0.5-1.5s）
// 对于"跟读速度"场景，实时性远比准确率重要
if recognizer.supportsOnDeviceRecognition {
    request.requiresOnDeviceRecognition = true
}
```

---

### 瓶颈 2️⃣：滚动动画时长过长 — 0.3s easeInOut

**位置**：`TeleprompterOverlay.swift`

```swift
// 优化前
withAnimation(.easeInOut(duration: 0.3)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

**问题**：每次滚动的动画耗时 0.3s。当快速连续说多行时，上一个动画还没结束下一个就来了，造成动画堆积和视觉卡顿。easeInOut 曲线的前半段减速也让移动看起来更慢。

**优化**：
- 将动画时长缩短到 **0.15s**
- 将曲线改为 **easeOut**（一开始就全速，末端减速着陆），视觉上更"跟手"

```swift
// 优化后
withAnimation(.easeOut(duration: 0.15)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

---

### 瓶颈 3️⃣：`isCharacterRead()` — 逐字 O(n) 计算，每帧重建 AttributedString

**位置**：`SpeechRecognitionManager.swift`

```swift
// 优化前 — O(n²) 热点
func isCharacterRead(at originalIndex: Int) -> Bool {
    let prefix = String(scriptText.prefix(originalIndex + 1))
    let pureCount = prefix.filter { ... }.count
    return pureCount <= currentMatchIndex
}
```

**问题**：这个函数被 `WrappingHStack.attributedContent` 对每个字符调用一次。对于 500 字的口播稿，`currentMatchIndex` 每次变化都会调用 500 次 `isCharacterRead`，每次内部做 `prefix + filter + count`，总计算量是 **O(n²)**。这在长稿件 + 快速朗读时会造成 UI 线程明显卡顿。

**优化**：预计算一个 `originalIndex → pureIndex` 的映射数组（仅在 `setScript` 时计算一次），将 `isCharacterRead` 降为 **O(1)** 查表。

```swift
// 优化后 — O(1) 查表
// setScript 中预计算
var count = 0
pureCountAtIndex = []
pureCountAtIndex.reserveCapacity(text.count)
for char in text {
    let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !isChinesePunctuation(char)
    if isPure { count += 1 }
    pureCountAtIndex.append(count)
}

// isCharacterRead 降为 O(1)
func isCharacterRead(at originalIndex: Int) -> Bool {
    guard originalIndex < pureCountAtIndex.count else { return false }
    return pureCountAtIndex[originalIndex] <= currentMatchIndex
}
```

---

### 瓶颈 4️⃣：重启间隔过长 — 300ms 空窗期

**位置**：`SpeechRecognitionManager.swift`

```swift
// 优化前
try? await Task.sleep(nanoseconds: 300_000_000) // 300ms
```

**问题**：Apple 的 `SFSpeechRecognitionTask` 会在约 60 秒后自动触发 `isFinal` 并断开。在重启过程中有 300ms 的"失聪"空窗期，此间的语音全部丢失。

**优化**：缩短到 **100ms**（`100_000_000`），这已经足够让系统释放旧资源。

```swift
// 优化后
try? await Task.sleep(nanoseconds: 100_000_000) // 缩短重启空窗期
```

---

### 瓶颈 5️⃣：`getLineNumber()` — 每次 onChange 都从头遍历全文

**位置**：`TeleprompterOverlay.swift`

```swift
// 优化前 — 每次 onChange 都 O(n) 遍历
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    for char in script.content { ... } // 每次从头遍历
}
```

**问题**：每次 `currentMatchIndex` 变化时，都从第 0 个字符开始遍历到当前位置来计算行号。这是 **O(n)**，且在快速朗读时会频繁触发。

**优化**：在视图出现时一次性预计算 `pureIndex → lineNumber` 查找表，onChange 中直接查表，降为 **O(1)**。当 `overlaySize` 或 `fontSize` 变化时自动重建查找表。

```swift
// 优化后 — O(1) 查表 + 按需重建
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    guard !lineNumberLookup.isEmpty else { return 0 }
    if pureIndex <= 0 { return 0 }
    if pureIndex >= lineNumberLookup.count { return totalLineCount }
    return lineNumberLookup[pureIndex]
}

private func rebuildLineNumberLookup() {
    // 遍历全文构建 pureIndex → lineNumber 映射
    // 在 .onAppear 和 .onChange(of: overlaySize/fontSize) 时触发
}
```

---

## 优化效果汇总

| 优先级 | 优化项 | 改动文件 | 预期效果 |
|---|---|---|---|
| 🔴 **P0** | 滚动动画 0.3s→0.15s + easeOut | TeleprompterOverlay | **视觉跟手感大幅提升** |
| 🟡 **P1** | 切换端侧识别 | SpeechRecognitionManager | **底层延迟减少 0.3-1s** |
| 🟡 **P1** | `isCharacterRead` O(n²)→O(1) | SpeechRecognitionManager | **消除长稿件 UI 线程卡顿** |
| 🟢 **P2** | 重启间隔 300ms→100ms | SpeechRecognitionManager | **减少重启时的短暂失聪** |
| 🟢 **P2** | `getLineNumber` 预计算查表 | TeleprompterOverlay | **减少 onChange 计算开销** |

## 涉及文件

| 文件 | 改动类型 |
|---|---|
| `SpeechRecognitionManager.swift` | 端侧识别开关、重启间隔、预计算映射表、isCharacterRead O(1) |
| `TeleprompterOverlay.swift` | 动画参数、行号预计算查表、按需重建机制 |
