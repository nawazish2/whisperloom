# Whisperloom

Native macOS 26+ Apple Silicon voice dictation, meeting notes, and audio file transcription. Zero Electron, zero cloud round-trips, zero subscriptions.

## Architecture

- **Apple Neural Engine ASR (`0% GPU`):** Runs open-source NVIDIA Parakeet TDT 0.6B v3/v2 + Silero VAD on Core ML (`cpuAndNeuralEngine`) via [FluidAudio](https://github.com/FluidInference/FluidAudio), with macOS 26 `SpeechAnalyzer` built in as a zero-download fallback.
- **Live progressive pre-decoding:** Uses `BatchWindowReuseContext` to decode growing windows while you speak so release-to-paste finishes in tens of milliseconds.
- **Zero-`<unk>` guarded cleanup:** Pre-compiled deterministic sanitizer, spoken editing commands (`"scratch that"`, `"new line"`), live Accessibility code-symbol harvesting, Whisper Mode `vDSP` auto-gain, and optional OS-shared `FoundationModels` self-corrections with an anti-hallucination guardrail.
- **Memory Governor:** Automatically evicts Core ML weights when idle (`Zero Idle`, `Balanced`, `Instant`) to keep resting memory around ~40 MB.
- **Hardware HUD:** MacBook Notch Fusion (pure OLED black wing integrated with the camera housing) and native macOS 26 Liquid Glass capsule.
- **Bot-free Meetings & Media Studio:** Dual-channel local meeting notes (`Me` mic + `Them` system audio via `ScreenCaptureKit`) with local summaries and cited Q&A, plus constant-memory (~1.2 MB RAM) disk-backed file transcription exporting `.txt`, `.md`, and `.srt`.

## Requirements

- Apple Silicon Mac (M1 or newer)
- macOS 26.0+
- Xcode 26+ / Swift 6.2+

## Build & Run

```bash
# Run unit & resource regression tests
swift test

# Build signed release Whisperloom.app
./scripts/build-app.sh release
open build/Whisperloom.app
```
