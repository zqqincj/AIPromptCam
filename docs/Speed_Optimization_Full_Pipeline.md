# Speeding Up Recognition & Scrolling — Full-Pipeline Latency Analysis & Optimization

**English** | [中文](Speed_Optimization_Full_Pipeline_CN.md) | [日本語](Speed_Optimization_Full_Pipeline_JP.md)

User feedback: during fast-paced speaking, the teleprompter's highlighting and scrolling can't keep up with reading speed, with a noticeable "lag feel." This document records the full-pipeline latency analysis from microphone capture to UI scrolling, along with the 6 optimizations implemented.

## Latency Source Analysis

The full data pipeline is: **Microphone Audio → SFSpeechRecognizer → Text Matching → @Published Update → onChange Trigger → ScrollView Animated Scroll**. After segment-by-segment analysis, **6 bottleneck points** were identified:

---

### Bottleneck 1️⃣: Recognition Engine — Cloud Mode's Inherent High Latency (~0.5–1.5s)

**Location**: `SpeechRecognitionManager.swift`

```swift
// Before optimization
request.requiresOnDeviceRecognition = false // Intentionally set to false
```

**Problem**: Currently forced to use cloud recognition. While accuracy is slightly higher, the network round-trip adds **an extra 0.3–1s** of latency. For the "voice-following speed" use case, real-time responsiveness matters far more than accuracy.

**Optimization**: Prioritize on-device recognition (`requiresOnDeviceRecognition = true`). iPhone's Neural Engine already performs well enough for Chinese partial recognition, with latency reducible to **~0.1–0.3s**.

```swift
// After optimization
// Prioritize on-device recognition: latency ~0.1–0.3s (cloud requires ~0.5–1.5s)
// For the "voice-following speed" scenario, real-time responsiveness far outweighs accuracy
if recognizer.supportsOnDeviceRecognition {
    request.requiresOnDeviceRecognition = true
}
```

---

### Bottleneck 2️⃣: Scroll Animation Duration Too Long — 0.3s easeInOut

**Location**: `TeleprompterOverlay.swift`

```swift
// Before optimization
withAnimation(.easeInOut(duration: 0.3)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

**Problem**: Each scroll animation takes 0.3s. When speaking fast across multiple lines, the previous animation hasn't finished before the next one arrives, causing animation pile-up and visual stuttering. The easeInOut curve's initial deceleration phase also makes movement appear slower.

**Optimization**:
- Reduce animation duration to **0.15s**
- Change curve to **easeOut** (full speed immediately, decelerate at the end to land smoothly) — visually feels more "responsive"

```swift
// After optimization
withAnimation(.easeOut(duration: 0.15)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

---

### Bottleneck 3️⃣: `isCharacterRead()` — Per-character O(n) Computation, AttributedString Rebuilt Every Frame

**Location**: `SpeechRecognitionManager.swift`

```swift
// Before optimization — O(n²) hot path
func isCharacterRead(at originalIndex: Int) -> Bool {
    let prefix = String(scriptText.prefix(originalIndex + 1))
    let pureCount = prefix.filter { ... }.count
    return pureCount <= currentMatchIndex
}
```

**Problem**: This function is called once per character by `WrappingHStack.attributedContent`. For a 500-character script, each `currentMatchIndex` change triggers 500 calls to `isCharacterRead`, each doing `prefix + filter + count` internally — total computation is **O(n²)**. This causes noticeable UI thread stuttering on long scripts + fast reading.

**Optimization**: Pre-compute an `originalIndex → pureIndex` mapping array (computed once in `setScript`), reducing `isCharacterRead` to **O(1)** table lookup.

```swift
// After optimization — O(1) table lookup
// Pre-computed in setScript
var count = 0
pureCountAtIndex = []
pureCountAtIndex.reserveCapacity(text.count)
for char in text {
    let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !isChinesePunctuation(char)
    if isPure { count += 1 }
    pureCountAtIndex.append(count)
}

// isCharacterRead reduced to O(1)
func isCharacterRead(at originalIndex: Int) -> Bool {
    guard originalIndex < pureCountAtIndex.count else { return false }
    return pureCountAtIndex[originalIndex] <= currentMatchIndex
}
```

---

### Bottleneck 4️⃣: Restart Interval Too Long — 300ms Deaf Window

**Location**: `SpeechRecognitionManager.swift`

```swift
// Before optimization
try? await Task.sleep(nanoseconds: 300_000_000) // 300ms
```

**Problem**: Apple's `SFSpeechRecognitionTask` automatically triggers `isFinal` and disconnects after ~60 seconds. During restart, there's a 300ms "deaf window" where all speech is lost.

**Optimization**: Reduce to **100ms** (`100_000_000`), which is sufficient for the system to release old resources.

```swift
// After optimization
try? await Task.sleep(nanoseconds: 100_000_000) // Shortened restart deaf window
```

---

### Bottleneck 5️⃣: `getLineNumber()` — Full Text Traversal on Every onChange

**Location**: `TeleprompterOverlay.swift`

```swift
// Before optimization — O(n) traversal on every onChange
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    for char in script.content { ... } // Traverses from the beginning every time
}
```

**Problem**: Every time `currentMatchIndex` changes, it traverses from character 0 to the current position to calculate line number. This is **O(n)** and triggers frequently during fast reading.

**Optimization**: Pre-compute a `pureIndex → lineNumber` lookup table once when the view appears. `onChange` then performs a direct table lookup, reduced to **O(1)**. The lookup table is automatically rebuilt when `overlaySize` or `fontSize` changes.

```swift
// After optimization — O(1) lookup + rebuild on demand
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    guard !lineNumberLookup.isEmpty else { return 0 }
    if pureIndex <= 0 { return 0 }
    if pureIndex >= lineNumberLookup.count { return totalLineCount }
    return lineNumberLookup[pureIndex]
}

private func rebuildLineNumberLookup() {
    // Traverse full text to build pureIndex → lineNumber mapping
    // Triggered on .onAppear and .onChange(of: overlaySize/fontSize)
}
```

---

## Optimization Results Summary

| Priority | Optimization | Modified File | Expected Effect |
|---|---|---|---|
| 🔴 **P0** | Scroll animation 0.3s→0.15s + easeOut | TeleprompterOverlay | **Dramatically improved visual responsiveness** |
| 🟡 **P1** | Switch to on-device recognition | SpeechRecognitionManager | **Base latency reduced by 0.3–1s** |
| 🟡 **P1** | `isCharacterRead` O(n²)→O(1) | SpeechRecognitionManager | **Eliminates UI thread stuttering on long scripts** |
| 🟢 **P2** | Restart interval 300ms→100ms | SpeechRecognitionManager | **Reduces brief deafness during restart** |
| 🟢 **P2** | `getLineNumber` pre-computed lookup | TeleprompterOverlay | **Reduces onChange computation overhead** |

## Files Modified

| File | Change Type |
|---|---|
| `SpeechRecognitionManager.swift` | On-device recognition toggle, restart interval, pre-computed mapping, isCharacterRead O(1) |
| `TeleprompterOverlay.swift` | Animation parameters, line number pre-computation, on-demand rebuild mechanism |
