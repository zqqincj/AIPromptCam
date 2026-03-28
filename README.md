# AIPromptCam 🎙️📹

**AIPromptCam** 是一款为内容创作者量身定制的 iOS “智能语音跟读”提词器相机应用。它彻底抛弃了传统提词器死板的“固定速度机械滚动”和“遥控器翻页”，通过引入苹果端侧/云端混合驱动的 AI 语音识别引擎，实现了真正的 **“人车合一”：你说到哪，它就绿到哪，并丝滑地为你自动上拉画面**。

---

## ✨ 核心亮点 (Key Features)

- 🧠 **AI 语音实时追踪 (Smart Speech Tracking)** 
  通过 `AVAudioEngine` 实时监听你的口播进度。不再需要你刻意配合冷冰冰的提词器语速，而是**让提词器来配合你**。你快它就快，你停顿思考它绝不乱跑。
  
- 📜 **丝滑按行自动滚动 (Seamless Line-by-Line Auto-Scroll)**
  抛弃了破坏文本段落的“翻页式”跳顿。我们在不改变原来任何中文排版的基础上，于底层埋设了**动态高度隐形锚点 (Dynamic Invisible Anchors)**。视觉效果宛如流水般，精确捕捉你眼球的下一行并顺滑送达平视区。

- 🛡️ **高抗干扰容错算法 (Resilient Sliding Window)**
  就算你偶尔嘴瓢、跳词、或者引擎因为口音出现 4-6 个字的误听（例如把“声纹验证”听成“身份验证”），系统特制的 `+8 滑动容错侦测雷达` 也能让你在读对下一个词汇的瞬间**跨越杂音，极速吸附纠正**，告别死锁卡顿。

- ⏱ **前瞻视图补偿 (Look-ahead Offset)**
  原生解决语音计算 API 大约 0.5 秒的“软延迟”。提词器会“聪明”地提前替你把将要宣读的下一行托举至屏幕最中央的最佳视野范围。

- 🎥 **提词与视频双轨录制 并行不悖**
  解决 `AVCaptureSession` (视频采集) 与 `SFSpeechRecognizer` (语音识别录音) 之间的底层音频抢占冲突。你不仅可以丝滑看词，还能同步录制导出高清带声源的 MP4 口播成品。

---

## 🏗️ 架构流程图 (Architecture Diagram)

整个 AI 跟读与滚动引擎的工作链路如下：

```mermaid
graph TD
    A(["User Speech 🎤"]) -->|"AVAudioNodeBus"| B["Audio Buffer Data"]
    B -->|"Install Tap"| C("SFSpeechRecognizer 🧠")
    C -->|"Partial/Final Result"| D{"Sliding Window Matcher 🔍"}
    
    D -->|"Recognized 错字/漏字?"| E["+8 Fault Tolerance Jump"]
    E --> F(("Updated Match Index"))
    D -->|"Perfect Match"| F
    
    F -->|"Data Binding @Published"| G["SwiftUI View Update"]
    
    G --> H["Character Level Highlight 🟢"]
    G --> I["Line Position Estimator 📏"]
    
    I -->|"Line + 1 Look-ahead Offset"| J["ScrollView Proxy ScrollTo"]
    J --> K(["Teleprompter Overlay 📱"])
    
    %% Colors
    classDef ai fill:#f9f,stroke:#333,stroke-width:2px;
    classDef matcher fill:#bbf,stroke:#333,stroke-width:2px;
    class C ai;
    class D,I matcher;
```

---

## 🛠 技术栈 (Tech Stack)

- **Language:** Swift 6 
- **UI Framework:** SwiftUI 
- **Media Engine:** AVFoundation (`AVCaptureSession` / `AVAudioEngine`)
- **AI Core:** Speech Framework (`SFSpeechRecognizer`)
- **Deployment Target:** iOS 16.0+

---

## 📝 进阶阅读

如果你对我们在项目实现“平滑按行滚动”以及“解决语音识别匹配死锁”方面的心路历程（踩坑记录）感兴趣，请查阅工程内置的文档：
👉 [`docs/Teleprompter_Scrolling_And_Recognition_Fixes.md`](docs/Teleprompter_Scrolling_And_Recognition_Fixes.md)

---

> **Design Objective:** Give creators back the freedom to be expressive. Leave the scrolling to the AI.
