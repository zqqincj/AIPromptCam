# Teleprompter Auto-Scrolling & Speech Recognition Fix Log

**English** | [中文](Teleprompter_Scrolling_And_Recognition_Fixes_CN.md) | [日本語](Teleprompter_Scrolling_And_Recognition_Fixes_JP.md)

This document covers the series of technical challenges encountered during PromptCam's implementation of "AI voice-following teleprompter (line-by-line smooth scrolling)" and the final solutions.

## 1. Auto-Scroll Loss & Rendering Refactor (ZStack Invisible Anchoring)

### Problem

In the early stages, to achieve optimal rendering performance and rich text (highlight matching) display, we adopted a native monolithic `Text(AttributedString)`. However, this turned the text into an atomic component. Apple's native `ScrollViewReader` (via `.scrollTo(id)`) lost all line-level and character-level view IDs, making automatic scrolling completely impossible.

### First Attempt: Force-splitting by Punctuation (Failed)

We tried analyzing Chinese characters and breaking the long text block into arrays using punctuation marks or forced lengths (e.g., 15 characters), rendered via `VStack`'s `ForEach`.
- **Drawback**: This destructive string splitting broke the natural `AttributedString` text flow, introducing excessive extra spaces, unpredictable line breaks, and causing character duplication and omission in certain complex combinations — severely degrading teleprompter readability.

### Final Solution: Dynamic Invisible Baseline Anchoring

The approach shifted to **not breaking the original text**.
- We restored the most primitive, purest monolithic `Text(AttributedString)` rendering layout, ensuring no forced secondary layout operations.
- In the `Text`'s underlying background, we embedded a column of transparent placeholder blocks (`Color.clear`) using `ZStack`.
- We wrote a character-width estimation algorithm (`getLineNumber`) that accurately calculates which physical screen line the speech-recognition-matched character is on, based on the current teleprompter frame width (adapting to any window resize) and font size.
- By having the `ScrollView` scroll at the underlying layer to find the transparent anchor at the corresponding line height (e.g., `line_12`), we achieved perfect visual synchronization and smooth line-by-line scrolling — a clean decoupling of logical positioning and visual rendering.

## 2. Speech Recognition "Soft/Hard Latency" & View Compensation (Look-ahead Offset)

### Problem

Even after achieving smooth "scroll to the line being read," due to the system audio buffer processing time and Apple's recognition engine latency (~0.5–1 second delay), users always felt: the screen highlight lagged by half a beat, and when their eyes tracked along, the next line landed at an awkward position in the lower-center of the screen.

### Solution

To offset this natural physical lag, we added a **"Look-ahead Offset"** when triggering scrolling.
- When the algorithm calculates that the current highlight cursor is on line `X`, we force `proxy.scrollTo` to target line `X + 1`.
- The essence of this "cross-line forward prediction" is to pull the entire canvas up by one line ahead of time, precisely delivering the line the user's eyes are searching for — "not yet recognized but currently being spoken" — into the upper-center focal zone of the screen, achieving a seamless "rider and horse as one" prompting experience.

## 3. Speech Recognition Permanent Freeze on Specific Long Sentences (Sliding Window Deadlock)

### Problem

When users continuously read complex long phrases like "What about those traditional verification methods? Facial recognition? Liveness detection? Voiceprint verification? All forged", the cursor would often freeze completely at words like "detection". No matter how loudly the user continued reading subsequent words like "all forged", nothing would budge — the user could only desperately re-read the stuck section multiple times to get lucky and break through.

### Root Cause

Chinese speech tends to blend when spoken continuously, and Apple's engine frequently mishears short phrases like "voiceprint verification" (4 characters) as "news verification" or simply drops them entirely.
In `SpeechRecognitionManager`, we had been using a "sliding tolerance window" (`lookAhead`) to handle engine misrecognition. But its search radar was **too narrow**:
`let lookAhead = min(matchIndex + 3, scriptCharacters.count)`
It only allowed the algorithm to search forward a maximum of **2 characters**.
If after the cursor position ("detection"), the engine fumbled the first 2 characters of the 4-character phrase "voiceprint verification", by the time the immediately following "all forged" (specifically: "all") was correctly recognized, the character "all" was already **5 characters** away from the stuck "detection" — far beyond the `+3` radar's limit. That precious correct match was permanently rejected and ignored. After being ignored, the radar could no longer advance a single step, and the cursor permanently entered a deadlock/derailment state.

### Solution

Through analysis of long sentence fluency, we significantly expanded the sliding tolerance window's radar range:
`let lookAhead = min(matchIndex + 8, scriptCharacters.count)`
Expanding the tolerance search boundary to **7 characters** (roughly equivalent to half a spoken sentence or even an entire long idiom span). When large word clusters get corrupted or characters get skipped by the engine due to high speaking speed or ambient noise, as long as the user continues reading the correct key characters fluently, the cursor snaps back onto the correct track like a magnet, leaping over all previous noise and gibberish — eliminating the permanent freeze caused by brief misrecognition.

## 4. Speech Recognition Silent Pause Causing Disconnect

### Problem

In previous versions, due to Apple's strict silence timeout limitations for long-duration recognition on the native API, if the user paused for even 3 seconds to think, not only would the highlight freeze, but the entire recognition engine would silently crash internally and stop — subsequent continuous reading would no longer be processed.

### Solution

- Added and hardened an extremely robust `restartRecognition` mechanism with a state lock `shouldBeListening` to the engine, preventing various async deadlock race conditions (Ghost Instances) caused by main-thread recording button clicks and delayed restart timing.
- Relaxed the previously overly strict local on-device-only call rules (removed `requiresOnDeviceRecognition = true`), allowing and enabling iOS's underlying intelligent cloud/on-device hybrid engine for Chinese processing — dramatically improving silence duration tolerance and recovery stability.
