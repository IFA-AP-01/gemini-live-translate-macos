# Live Translate Buddy

LiveBuddy is a modern, native macOS application designed to provide real-time audio translation and captioning. It captures system/app audio (using macOS's native **ScreenCaptureKit**) and/or microphone input, streams the downsampled audio to the **Google Gemini Live API** over a bidirectional WebSocket, and displays live subtitles in a floating HUD overlay. It also plays back the translated speech returned by the Gemini model in real time, or shows captions in the original language when a transcription model is selected. With **TinyASR**, captions are made entirely on the Mac, without an API key.

https://github.com/user-attachments/assets/a5f94b11-80bf-4043-bbfc-63426b781863

---

## Key Features

- **Real-time Speech-to-Speech & Speech-to-Text Translation**: Leverages Google Gemini's live translation capability via low-latency bidirectional WebSockets.
- **Choice of Gemini Models**: Translate with Gemini 4 or 3.5, or transcribe without translation. See [Models](#models).
- **On-Device Captions**: Caption speech on this Mac with TinyASR, without an API key. See [TinyASR](#tinyasr-on-this-mac).
- **Long Sessions**: Reopens the Gemini session when it reaches its time limit, without stopping capture.
- **Permissions Check**: Settings > Permissions shows what is allowed and requests what is missing. Pressing Start without the needed access opens this page.
- **App Updates**: Built on [Sparkle](https://sparkle-project.org), with a Settings > Updates page. The updater stays off in builds without a signing key; see [docs/release.md](docs/release.md).
- **Dual-Source Audio Capture**:
  - **Screen Audio**: Captures system/app output audio directly.
  - **Microphone**: Captures local voice input.
  - **Combined Source**: Captures and translates both inputs simultaneously.
- **HUD Caption Window**:
  - Borderless, floating, transparent overlay window that stays on top of other applications.
  - Two buttons above the captions, shown on hover: one opens a popover to pause/play, switch provider and language, adjust volume, or change transparency; the other closes the window and stops capture.
  - Words fade in one by one.
  - Liquid Glass on macOS 26 and later, with a blurred background on earlier versions.
  - Position and window size are automatically saved and restored.
  - Smooth animated text scrolling to match speech timing.
- **Highly Customizable Styles**: Fully customize the caption aesthetics from the Settings window:
  - _Font Family_: Select between Avenir, Georgia, Helvetica Neue, Menlo, Futura, and more.
  - _Font Size_: Adjustable slider from 14pt to 60pt.
  - _Weight/Style_: Underline, Bold, and Italic modifiers.
  - _Colors_: Preset options including White, Yellow, Cyan, Green, Orange, and Pink.
- **Transcript History & Management**:
  - Browse previously recorded sessions.
  - Detailed statistics: Duration, line count, word count, audio source, and translation language.
  - Search transcript contents or copy full transcripts/individual lines directly to the clipboard.
- **Diagnostics & Runtime Logs**: Embedded log view monitoring connection status, audio capture format detection, and WebSocket status in real time.

---

## Models

Choose the model in **Settings > API Provider**.

| Model                                 | Model ID                            | Captions          | Spoken audio |
| :------------------------------------ | :---------------------------------- | :---------------- | :----------- |
| Gemini 3.5 Live Translate (default)   | `gemini-3.5-live-translate-preview` | Translated        | Yes          |
| Gemini 4 Live Translate               | `gemini-4-live-translate`           | Translated        | Yes          |
| Gemini Transcribe Live 1              | `gemini-transcribe-live-1`          | Original language | No           |

- Gemini 4 supports fewer target languages. Settings shows a warning when the selected one is not supported.
- With Transcribe, the target language, echo and volume controls are hidden because they do not apply.

### TinyASR (on this Mac)

[TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) (Apache License 2.0) recognizes speech on the Mac. Audio does not leave the device. It writes captions in the original language only, with no translation and no spoken audio.

1. Choose **TinyASR** in **Settings > API Provider**.
2. Choose the spoken language. TinyASR recognizes one language at a time.
3. Download its speech model (30-40 MB). Models are not part of the app; they are downloaded from Hugging Face on request and can be deleted on the same page.

---

## Architecture & Audio Pipeline

LiveBuddy uses a modular architecture combining modern macOS system APIs and WebSockets:

```
                  ┌────────────────────────┐
                  │   ScreenCaptureKit     │ (System Audio)
                  └───────────┬────────────┘
                              │ Float32 / Int16 (Multi-channel)
                              ▼
┌─────────────────┐     ┌───────────┐     ┌────────────────┐     ┌─────────────────────┐
│  AVAudioEngine  ├────►│Chunky mono├────►│ PCM16          ├────►│   Gemini Live API   │
└─────────────────┘     │downsampler│     │16kHz PCM chunk │     │ (Bidi WebSocket)    │
(Microphone Audio)      └───────────┘     └────────────────┘     └──────────┬──────────┘
                                                                            │
                                                                            │ Translated Audio / Subtitles
                                                                            ▼
┌─────────────────┐     ┌───────────┐     ┌────────────────┐     ┌─────────────────────┐
│ Floating Subtitle│◄────┤  App State├◄────┤  AVAudioPlayer ├◄────┤   UI Updates &      │
│     Overlay     │     │Controller │     │  Playback Node │     │   JSON Parsing      │
└─────────────────┘     └───────────┘     └────────────────┘     └─────────────────────┘
```

### 1. Audio Capture & Processing (`Services/` & `Utilities/`)

- **`MicrophoneCapture`**: Uses `AVAudioEngine` to tap the microphone, requesting permission at runtime.
- **`ScreenAudioCapture`**: Interfaces with `ScreenCaptureKit` (`SCStream`) to capture system audio while excluding LiveBuddy's own output to prevent loopback/feedback.
- **`PCM16Downsampler`**: Converts captured audio (typically multi-channel Float32 at 44.1kHz/48kHz) down to the `audio/pcm;rate=16000` mono format required by Gemini.
- **`PCM16Chunker`**: Pools the downsampled PCM stream and pushes chunks to the WebSocket client in optimal sizes.

### 2. WebSocket Client (`Services/`)

- **`GeminiLiveTranslateClient`**: Manages the bidirectional `URLSessionWebSocketTask` session communicating with `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent`.
- Supports live system instructions, target language codes, and toggling target language audio echo.
- **`GeminiModel`** (`Models/`) defines each model's setup message, supported languages, and session renewal time.
- `AppState` opens a new session when the current one is about to end or drops, while audio capture keeps running.

`SpeechClient` is the protocol shared by `GeminiLiveTranslateClient` and `TinyASRClient`, which runs TinyASR off the main thread. `LocalSpeechPack` lists the available models and `LocalModelStore` downloads them to Application Support.

### 3. Audio Playback (`Utilities/`)

- **`PCM16AudioPlayer`**: Uses `AVAudioEngine` and `AVAudioPlayerNode` to schedule and play the translated incoming `Float32` PCM audio samples generated by Gemini.

---

## Prerequisites & Setup

### Requirements

- **macOS 14.6+**, on Apple silicon or Intel
- **Xcode 26+** to compile the Swift project. Xcode downloads Sparkle through Swift Package Manager on the first build.
- **Rust 1.85+** to build the TinyASR library.

### Setup Instructions

1.  **Clone the Repository**
2.  **Build TinyASR**: run `scripts/build-tinyasr.sh` once. It creates `Vendor/TinyASR.xcframework`, which git ignores. It covers Apple silicon only, unless the Intel Rust target is installed first with `rustup target add x86_64-apple-darwin`.
3.  **Open in Xcode**:
    Open `LiveBuddy.xcodeproj` in Xcode.
4.  **Configure API Key** (not needed for TinyASR):
    - Obtain a Gemini API key from [Google AI Studio](https://aistudio.google.com/).
    - Launch LiveBuddy. On first launch, a setup sheet will prompt you to enter the **Google Gemini API Key**.
5.  **Permissions**:
    Open **Settings > Permissions** and allow what your audio source needs:
    - **Screen Recording**: needed to capture system audio. macOS may ask you to reopen the app after you allow it.
    - **Microphone**: needed for the Microphone and combined sources.

---

## Configuration & Customization

The app provides deep customization parameters through **Settings**:

| Category            | Option                  | Description                                                                              |
| :------------------ | :---------------------- | :--------------------------------------------------------------------------------------- |
| **API Provider**    | API Key & System Prompt | Set up your credentials and custom instructions for translation behavior.                |
| **API Provider**    | Model                   | Choose the Gemini model for translation or transcription.                                |
| **Translation**     | Translate To            | Choose between dozens of target languages (e.g., Vietnamese, Spanish, French, Japanese). |
| **Translation**     | Echo target language    | Toggles voice playback of the translated translation output.                             |
| **Translation**     | Translation volume      | Control or mute the translation playback speaker output.                                 |
| **Caption Overlay** | Background Opacity      | Adjust HUD transparency slider from 15% to 95%.                                          |
| **Subtitle Style**  | Font Family             | Standard and customized typefaces (Helvetica, Georgia, Avenir, Georgia, etc.).           |
| **Subtitle Style**  | Font Size & Modifiers   | Font size (14–60pt), Bold, Italic, and Underline formatting.                             |
| **Subtitle Style**  | Text Color              | Presets for color choices (White, Yellow, Cyan, Green, etc.).                            |

---

## License

This project is licensed under the MIT License - see the LICENSE file for details.
