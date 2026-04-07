# 認識とスクロールの高速化 — フルパイプライン遅延分析と最適化方案

[English](Speed_Optimization_Full_Pipeline.md) | [中文](Speed_Optimization_Full_Pipeline_CN.md) | **日本語**

ユーザーフィードバック：高速発話時、テレプロンプターのハイライトとスクロールが読み上げ速度に追いつかず、明らかな「遅延感」がある。本ドキュメントは、マイク取得からUIスクロールまでのフルパイプライン遅延分析と、最終的に実装した6項目の最適化を記録します。

## 遅延源分析

データパイプライン全体：**マイク音声 → SFSpeechRecognizer → テキストマッチング → @Published更新 → onChangeトリガー → ScrollViewアニメーションスクロール**。セグメントごとの分析により、**6つのボトルネック** が特定されました：

---

### ボトルネック 1️⃣：認識エンジン — クラウドモードの固有の高遅延（〜0.5–1.5秒）

**場所**：`SpeechRecognitionManager.swift`

```swift
// 最適化前
request.requiresOnDeviceRecognition = false // 意図的にfalseに設定
```

**問題**：クラウド認識を強制使用中。精度はやや高いものの、ネットワーク往復により **追加で0.3〜1秒** の遅延。「音声追従速度」のユースケースでは、精度よりリアルタイム性が遥かに重要。

**最適化**：オンデバイス認識を優先使用（`requiresOnDeviceRecognition = true`）。iPhoneのNeural Engineは中国語の部分認識で十分な性能があり、遅延を **〜0.1〜0.3秒** に削減可能。

```swift
// 最適化後
// オンデバイス認識を優先：遅延 ~0.1–0.3秒（クラウドは ~0.5–1.5秒）
// 「音声追従速度」シナリオでは、リアルタイム性が精度を遥かに上回る
if recognizer.supportsOnDeviceRecognition {
    request.requiresOnDeviceRecognition = true
}
```

---

### ボトルネック 2️⃣：スクロールアニメーション時間が長すぎる — 0.3秒 easeInOut

**場所**：`TeleprompterOverlay.swift`

```swift
// 最適化前
withAnimation(.easeInOut(duration: 0.3)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

**問題**：各スクロールアニメーションに0.3秒かかる。高速で複数行を話すと、前のアニメーションが終わる前に次が来て、アニメーションの積み重ねと視覚的なカクつきが発生。easeInOutカーブの前半の減速フェーズも動きを遅く見せる。

**最適化**：
- アニメーション時間を **0.15秒** に短縮
- カーブを **easeOut** に変更（最初から全速、末端で減速着地）— 視覚的により「追従感」がある

```swift
// 最適化後
withAnimation(.easeOut(duration: 0.15)) {
    proxy.scrollTo("line_\(targetLine)", anchor: .center)
}
```

---

### ボトルネック 3️⃣：`isCharacterRead()` — 文字ごとのO(n)計算、フレームごとのAttributedString再構築

**場所**：`SpeechRecognitionManager.swift`

```swift
// 最適化前 — O(n²) ホットパス
func isCharacterRead(at originalIndex: Int) -> Bool {
    let prefix = String(scriptText.prefix(originalIndex + 1))
    let pureCount = prefix.filter { ... }.count
    return pureCount <= currentMatchIndex
}
```

**問題**：この関数は `WrappingHStack.attributedContent` により各文字に対して1回呼び出される。500文字のスクリプトでは、`currentMatchIndex` の変更ごとに500回の `isCharacterRead` が呼び出され、各回内部で `prefix + filter + count` を実行 — 総計算量は **O(n²)**。長いスクリプト＋高速読み上げでUIスレッドの顕著なカクつきを引き起こす。

**最適化**：`originalIndex → pureIndex` のマッピング配列を事前計算（`setScript` で1回のみ計算）し、`isCharacterRead` を **O(1)** テーブルルックアップに削減。

```swift
// 最適化後 — O(1) テーブルルックアップ
// setScript内で事前計算
var count = 0
pureCountAtIndex = []
pureCountAtIndex.reserveCapacity(text.count)
for char in text {
    let isPure = !char.isPunctuation && !char.isWhitespace && !char.isNewline && !isChinesePunctuation(char)
    if isPure { count += 1 }
    pureCountAtIndex.append(count)
}

// isCharacterRead を O(1) に削減
func isCharacterRead(at originalIndex: Int) -> Bool {
    guard originalIndex < pureCountAtIndex.count else { return false }
    return pureCountAtIndex[originalIndex] <= currentMatchIndex
}
```

---

### ボトルネック 4️⃣：リスタート間隔が長すぎる — 300ms の聴取不能ウィンドウ

**場所**：`SpeechRecognitionManager.swift`

```swift
// 最適化前
try? await Task.sleep(nanoseconds: 300_000_000) // 300ms
```

**問題**：Appleの `SFSpeechRecognitionTask` は約60秒後に自動的に `isFinal` をトリガーして切断。リスタートプロセス中に300msの「聴取不能ウィンドウ」があり、この間のすべての音声が失われる。

**最適化**：**100ms**（`100_000_000`）に短縮。システムが古いリソースを解放するのに十分。

```swift
// 最適化後
try? await Task.sleep(nanoseconds: 100_000_000) // リスタート聴取不能ウィンドウを短縮
```

---

### ボトルネック 5️⃣：`getLineNumber()` — onChangeごとに全文トラバーサル

**場所**：`TeleprompterOverlay.swift`

```swift
// 最適化前 — onChangeごとにO(n)トラバーサル
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    for char in script.content { ... } // 毎回最初からトラバース
}
```

**問題**：`currentMatchIndex` が変更されるたびに、文字0から現在位置までトラバースして行番号を計算。これは **O(n)** であり、高速読み上げ時に頻繁にトリガーされる。

**最適化**：ビュー表示時に `pureIndex → lineNumber` ルックアップテーブルを1回で事前計算。`onChange` はテーブルルックアップのみで **O(1)** に削減。`overlaySize` または `fontSize` 変更時にルックアップテーブルを自動再構築。

```swift
// 最適化後 — O(1) ルックアップ + オンデマンド再構築
private func getLineNumber(forPureIndex pureIndex: Int) -> Int {
    guard !lineNumberLookup.isEmpty else { return 0 }
    if pureIndex <= 0 { return 0 }
    if pureIndex >= lineNumberLookup.count { return totalLineCount }
    return lineNumberLookup[pureIndex]
}

private func rebuildLineNumberLookup() {
    // 全文をトラバースして pureIndex → lineNumber マッピングを構築
    // .onAppear と .onChange(of: overlaySize/fontSize) 時にトリガー
}
```

---

## 最適化結果サマリー

| 優先度 | 最適化項目 | 変更ファイル | 期待効果 |
|---|---|---|---|
| 🔴 **P0** | スクロールアニメーション 0.3s→0.15s + easeOut | TeleprompterOverlay | **視覚的追従感の大幅改善** |
| 🟡 **P1** | オンデバイス認識に切替 | SpeechRecognitionManager | **ベース遅延 0.3〜1秒削減** |
| 🟡 **P1** | `isCharacterRead` O(n²)→O(1) | SpeechRecognitionManager | **長文スクリプトのUIスレッドカクつき排除** |
| 🟢 **P2** | リスタート間隔 300ms→100ms | SpeechRecognitionManager | **リスタート時の短時間聴取不能を軽減** |
| 🟢 **P2** | `getLineNumber` 事前計算ルックアップ | TeleprompterOverlay | **onChangeの計算オーバーヘッド削減** |

## 変更ファイル

| ファイル | 変更種別 |
|---|---|
| `SpeechRecognitionManager.swift` | オンデバイス認識切替、リスタート間隔、事前計算マッピング、isCharacterRead O(1) |
| `TeleprompterOverlay.swift` | アニメーションパラメータ、行番号事前計算、オンデマンド再構築メカニズム |
