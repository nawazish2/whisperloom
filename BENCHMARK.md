# Whisperloom Real-Audio End-to-End ANE Benchmark

- **Engine:** Parakeet Ultra (0.6B) (`0%` GPU, 16-core Apple Neural Engine)
- **Clips Evaluated:** 10 real 16 kHz audio waveforms
- **Word Error Rate (WER):** `32.14%` raw Parakeet -> **`8.33%` Whisperloom**
- **Target Jargon & Format Hit Rate:** `10/16 (62.5%)` raw -> **`13/16 (81.2%)` Whisperloom**
- **Steady-State ANE Latency:** **`82 ms` median** (`82 ms` mean, **`52x` RTFx** real-time speed)
- **Cold Model Warm-up:** `10938 ms` | **Footprint:** `37.6 MB` warm -> `35.5 MB` post-eviction

| Clip | Audio | ANE + Post | Raw WER | Whisperloom WER | Reference vs Whisperloom |
|---|---:|---:|---:|---:|---|
| `01-kubectl` | 3.2s | 66ms + 10ms | 25.0% | **0.0%** | **Ref:** Run kubectl get pods in the production cluster.<br>**WL:** Run kubectl get pods in the production cluster. |
| `02-postgres-grdb` | 5.1s | 74ms + 9ms | 9.1% | **0.0%** | **Ref:** Migrate the PostgreSQL database schema and sync local cache with GRDB.<br>**WL:** Migrate the PostgreSQL database schema and sync local cache with GRDB. |
| `03-self-repair` | 5.3s | 97ms + 4ms | 140.0% | **0.0%** | **Ref:** Deploy the release to production.<br>**WL:** Deploy the release to production. |
| `04-numbers-percent` | 4.6s | 73ms + 6ms | 0.0% | **0.0%** | **Ref:** Neural Engine latency dropped by 85% on Apple Silicon.<br>**WL:** Neural Engine latency dropped by 85% on Apple Silicon. |
| `05-github-domain` | 3.3s | 77ms + 5ms | 0.0% | **0.0%** | **Ref:** Push the Swift package update to github.com today.<br>**WL:** Push the Swift package update to github.com today. |
| `06-email` | 3.6s | 82ms + 7ms | 66.7% | **50.0%** | **Ref:** Send the benchmark report to dev@whisperloom.app.<br>**WL:** Send the bench amark report to dave@wispaloon.app. |
| `07-indian-grouping` | 4.4s | 82ms + 7ms | 27.3% | **9.1%** | **Ref:** The open source repo crossed 2,00,000 downloads with 0 cloud cost.<br>**WL:** The open source repo crossed 2,00,000 downloads with zero cloud cost. |
| `08-coreml-parakeet` | 3.8s | 73ms + 6ms | 11.1% | **33.3%** | **Ref:** Whisperloom runs Parakeet on Core ML with Silero VAD.<br>**WL:** Whispaloon runs Parakeet on Core ML with Silero V Ad. |
| `09-swiftui-appkit` | 4.4s | 114ms + 6ms | 16.7% | **0.0%** | **Ref:** Keep AppKit for the floating panel and SwiftUI for the settings view.<br>**WL:** Keep AppKit for the floating panel and SwiftUI for the settings view. |
| `10-scratch-that` | 5.1s | 83ms + 4ms | 140.0% | **0.0%** | **Ref:** Schedule the call for Thursday.<br>**WL:** Schedule the call for Thursday. |
