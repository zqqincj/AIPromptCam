# 音声認識リスタート機構修正ログ

[English](Speech_Recognition_Restart_Fix.md) | [中文](Speech_Recognition_Restart_Fix_CN.md) | **日本語**

## 問題の症状

ユーザーの発話中、テレプロンプターが不定期にハイライトとスクロールを停止（約20〜40秒間隔）。

## 根本原因分析

### Apple Speech API オンデバイス認識タイムアウト

`SFSpeechRecognizer` のオンデバイス認識（`requiresOnDeviceRecognition = true`）には可変のタイムアウト制限があります（実測：15〜40秒）。タイムアウト後、`isFinal = true` をトリガーするかエラーを発生させ、認識タスクは自動的に終了します。

### 旧リスタート機構の欠陥

旧コードの `restartRecognition()`：

```swift
// ❌ 旧コード
stopListening()           // recognitionRequestを破棄 → nilに設定
shouldBeListening = true
Task {
    try? await Task.sleep(nanoseconds: 100_000_000) // 100ms遅延
    self.startListening()  // ここでようやく新しいrequestを作成
}
```

**問題1：オーディオロス**
- `stopListening()` が `recognitionRequest` を `nil` に設定
- しかし `CameraManager` のオーディオコールバックは停止せず、`appendAudioSampleBuffer()` を継続呼び出し
- `guard let request = recognitionRequest else { return }` — requestがnilのため、オーディオフレームが暗黙的に破棄
- 100ms遅延中のすべてのオーディオデータが喪失

**問題2：旧タスクのキャンセルコールバックが冗長なリスタートをトリガー**
- `recognitionTask?.cancel()` 呼び出し後、Appleフレームワークが非同期でエラーコールバックを1回発火
- そのコールバック内で `hasError == true` となり、再び `restartRecognition()` をトリガー
- 新しく作成したタスクが即座にキャンセル → 無限ループ、認識結果ゼロ

## 修正実装

### 1. 世代カウンター（taskGeneration）

新しい認識タスク作成時に `taskGeneration` をインクリメント。コールバック内で世代が一致するかチェック。旧タスクのキャンセルコールバックは世代不一致により安全に無視され、冗長なリスタートを防止。

```swift
private var taskGeneration: Int = 0

private func startRecognitionTask(with recognizer: SFSpeechRecognizer) {
    taskGeneration += 1
    let currentGen = taskGeneration
    
    recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
        Task { @MainActor in
            // 🔑 キャンセル済みタスクのコールバックを無視
            guard currentGen == self.taskGeneration else { return }
            // ... 結果処理 ...
        }
    }
}
```

### 2. 遅延なし同期リスタート

旧コードの `Task.sleep(100ms)` を削除。旧タスクをキャンセル後、即座に新しいrequestとtaskを作成し、オーディオロスウィンドウを100ms以上からマイクロ秒レベルに短縮。

### 3. ウォッチドッグタイマー

1秒ごとにチェック。3秒以上認識結果が受信されない場合、強制的に自動リスタート。認識エンジンが暗黙的にハング（エラーも終了も報告しない）するエッジケースのセーフティネット。

### 4. リスタートストーム保護

連続リスタートが5回を超えた場合、次のリトライ前に500ms遅延を追加。error → restart → error の無限ループを防止。

## 変更ファイル

| ファイル | 変更内容 |
|------|---------|
| `SpeechRecognitionManager.swift` | リスタート機構を書き直し、taskGeneration / ウォッチドッグ / ストーム保護を追加 |

## パフォーマンス影響

- ウォッチドッグ：1秒間隔の軽量Timer + タイムスタンプ比較1回、オーバーヘッド無視可能
- リスタート：`sleep` 遅延なし、同期完了
- すべてのロジックは `@MainActor` 上で実行、追加スレッドオーバーヘッドなし
