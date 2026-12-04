# FrameFlow

FrameFlow is a record-first video studio that turns one high-frame-rate capture into four ready-to-use versions. The app launches directly on `RecordScreen` with an in-app high-frame-rate camera (`720p@240`, `1080p@120/240`, and `4K@60`), and also supports importing existing clips from Photos or Files. It probes the real frame rate, automatically derives Slow Motion, Normal, Time-lapse, and Cinematic versions into the `FrameFlow` album, lets you inspect them in an in-app artifact viewer on `SavedScreen`, and opens into a pro mobile NLE `EditScreen`.

The phone UI builds on the FigCraft frames in [`design/ffd`](design/ffd) and adds the record-first camera flow: Record, Pick, Creating, Saved (with in-app artifact viewer), Effects (Lens, Time, Light), Edit (pro mobile NLE), Voice, and Settings. The original product plan lives in [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) and its review is in [`docs/PLAN_REVIEW.md`](docs/PLAN_REVIEW.md).

## Run

Flutter 3.47 and Dart 3.13 or newer. iOS 15 and Android API 26 are the minimums.

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

On a computer, derive a file without the phone UI:

```bash
tools/derive.sh path/to/clip.mp4 --fps 240 --dry-run
tools/derive.sh path/to/clip.mp4 --lapse 8 --out build/derived
```

`--lapse` overrides the automatic time-lapse speed. When it is omitted, the phone planner uses about 15× and keeps the result at least 2 seconds when the source is longer than that. The CLI still defaults to 8× so older commands stay put.

`tools/benchmark_decode.sh` times a full decode. ProRes RAW, BRAW, and CinemaDNG are refused.

## How a version is made

Speed is `stride × output fps / source fps`.

| Source | Version | What happens | Length of 12 s at 240 fps |
| --- | --- | --- | --- |
| 240 fps | Slow motion | `setpts=N/(30*TB)`, every frame, no audio | 96 s (8×) |
| 120 fps | Slow motion | same, tagged “120 fps” | 4× |
| 60 fps | Slow motion | same, with a warning that it is only 2× | 2× |
| 30 fps or less | Slow motion | off, unless smooth mode interpolates a clip of 5 s or less | — |
| any | Normal | `fps=30`, AAC at 48 kHz kept | real time |
| 12 s | Time-lapse | automatic 6×, stride 48, output at least 2 s | 2 s |
| 30 s or more | Time-lapse | 15× | source / 15 |
| any | Cinematic | `tmix` for a 180° shutter, then `fps=24`, no audio | real time at 24 fps |

Slow motion and time-lapse use frame indexes (`N` in `setpts` is ffmpeg’s frame counter). Normal and cinematic use `fps=`. Output is constant frame rate (`-fps_mode cfr`). A variable-rate file is called out on the probe: slow motion and time-lapse still index frames, and the other two follow presentation time.

Photos slo-mo ramps and trims are ignored. If a slo-mo asset probes under 100 fps, nothing is derived and the pick screen says so.

Each version can fail on its own. The queue can pause with “Paused — tap to continue” and a failed tile can be retried. A storage estimate is shown before encoding. Names look like `FrameFlow_skate_slowmo.mp4`. An effects mix is an extra `FrameFlow_skate_slowmo_fx.mp4`. The plain file is kept.

## Effects, edit, voice

Effects run after the version’s own retiming, in this order: time, then lens, then light. All 14 lens effects have a filter: fisheye (`v360`), vignette, grain, color fringe (`chromashift`), bloom, halation, tilt-shift, anamorphic, barrel (`lenscorrection`), light leaks, lens flare, motion blur, soft edges, and background blur. Light leaks and lens flare are drawn with `geq`. No licensed overlay clips are bundled. Background blur uses on-device subject segmentation (Apple Vision on iOS, ML Kit Subject Segmentation on Android) to isolate the foreground subject, and fails clearly when segmentation is unavailable. Lens flare and background blur are marked Slow.

Timeline layers that ffmpeg can window use `enable='between(t,a,b)'`. Fisheye, reverse, minterpolate, and graph filters use split, filter, and `overlay=enable=` instead. Reverse runs after the clip is already at the output rate, in chunks that stay under 512 MB and two seconds.

`EditScreen` is a pro mobile NLE backed by a JSON edit decision list, with a stationary playhead, zoomable time ruler, bracket trim handles, clip/layer tracks, split, reorder, speed, reverse, and unlimited session undo/redo. Only `TimelineEditor` mutates the EDL. Export writes a separate file to the `FrameFlow` album. Play builds a 540p, four-second proxy with the same runner the phone uses and plays it with `video_player` when the source is a real file. Sample clips have no file to play.

The live voice agent uses on-device `speech_to_text` for push-to-talk recognition, `flutter_tts` for spoken confirmations, and OpenRouter at `https://openrouter.ai/api/v1/chat/completions` for tool execution. You type the model name in Settings. The key is stored with `flutter_secure_storage` (iOS keychain `first_unlock_this_device`, Android default RSA-OAEP and AES-GCM). Logs pass through `redactSecrets`. Tool calls stop after 8 rounds. `get_project` returns ids and parameters, never file paths. `export` and `delete` always require explicit tap-to-confirm. Cloud transcription and the monthly spend cap are off until you turn them on.

## Picture and licensing

SDR is the default. An HDR source is tone-mapped with `zscale` and `tonemap=hable` into BT.709. The Settings switch asks for HDR HLG 10-bit HEVC (`hevc_videotoolbox`, `main10`, `p010le`, `arib-std-b67`, `hvc1`). That path is iOS-only and turns off when any effect is on. Dolby Vision RPU is dropped.

The phone encoder is hardware: `h264_videotoolbox` at about 20 Mbps, `yuv420p`, or `hevc_videotoolbox` for the HDR path. Android uses `h264_mediacodec` or `hevc_mediacodec`. It never selects `libx264`. If the hardware encoder fails, that version retries once with mpeg4. A desktop demo may pass another encoder to the CLI; that encoder is not what the phone ships.

The phone links `ffmpeg_kit_flutter_new_full` (LGPL, zimg, VideoToolbox, MediaCodec, no GPL codecs). The package named `ffmpeg_kit_flutter_new` is the GPL build and includes libx264, so it is not a dependency. iOS encodes with `h264_videotoolbox` or `hevc_videotoolbox`. Android encodes with `h264_mediacodec` or `hevc_mediacodec`. If that fails, the same version retries with mpeg4, which is part of FFmpeg’s LGPL core. libopenh264 is BSD and would be allowed, but this kit does not bundle it. Linux tests keep `ProcessFfmpegRunner`, which shells out to `ffmpeg`, behind the same `FfmpegRunner` interface. LGPL on iOS still expects a way to relink. That is an obligation to decide before an App Store release, not legal advice. FrameFlow’s own source is MIT. See [LICENSE](LICENSE) and the Licenses screen.

## What is implemented

Fully implemented and covered by tests:

- In-app high-frame-rate camera recording on `RecordScreen` (launch screen) supporting `720p@240`, `1080p@120/240`, and `4K@60`, feeding directly into automatic 4-format derivation (Slow Motion, Normal, Time-lapse, Cinematic) and saving to the `FrameFlow` album.
- Derive math, index-based `setpts`, `fps=` for normal and cinematic, cinematic `tmix`, audio policy, hardware encoder arguments, no `libx264`.
- Frame-rate tiers, automatic time-lapse, smooth slow motion (`minterpolate`) via Settings toggles ("Smooth mode (frame interpolation)" and "Allow smooth mode on longer clips"), slo-mo rejection under 100 fps, VFR and HDR probe parsing, storage estimate.
- All 14 lens filters (including on-device Apple Vision / ML Kit subject-segmented background blur), time controls, light controls, chain order, timeline `enable` versus overlay.
- Chunked reverse planner.
- Pro mobile NLE `EditScreen` with stationary playhead, zoomable time ruler, bracket trim handles, JSON edit decision list, undo, redo, split, trim nudge, and edit filter graph.
- Live voice agent using `speech_to_text`, `flutter_tts`, and OpenRouter HTTP tool calling, with tap-to-confirm `export` and `delete`, round cap, secret redaction, and pinned URL.
- `RecordScreen`, `Pick`, `Creating` (with an Effects sheet on every tile), `SavedScreen` (with in-app artifact viewer and mode switcher), `EditScreen`, `Voice`, and `Settings` screens. Sample clips exercise the flow when Photos is empty. A sample is labeled as a plan, not a saved file.
- Photos import asks for the original file (`loadFile(isOrigin: true)`) and re-probes with FFprobeKit on a phone. Files import refuses RAW and plans a 1080p HEVC proxy. Saves go to the `FrameFlow` album when `gal` can create one.
- Golden binary media fixtures (`test/fixtures/golden_hlg_10bit.mp4`, `golden_vfr.mp4`, `golden_30fps_low.mp4`) verified end-to-end with `ffprobe` in `test/export/golden_media_test.dart`.
- FFmpegKit statistics drive the progress on each Creating tile. Cancel stops the session. The queue is written to app support and, after a kill, unfinished versions come back as “Paused — tap to continue”.
- iOS asks for extra background time and, on iOS 26, submits a `BGContinuedProcessingTask`. Android runs a foreground service with a progress notification (`dataSync`, and `mediaProcessing` on API 35).

Intentional limitations:

- The edit preview builds a 540p proxy when a real file is selected. Sample clips have nothing to play.
- No OpenRouter call is made without an API key you save yourself in Settings.

## Defaults you can change

These match the open questions in the plan. They are constants or settings, not buried behavior.

- LGPL kit, no `libx264`.
- Photos ramps are ignored, and the pick screen says so.
- SDR output unless the HDR switch is on.
- iOS 15, Android API 26.
- Cloud speech-to-text off. Spend cap off.
- Lens flare and light leaks are procedural.

## Design frames

- [Pick](design/ffd/frameflow-pick.png)
- [Creating](design/ffd/frameflow-creating.png)
- [Saved](design/ffd/frameflow-saved.png)
- [Lens](design/ffd/frameflow-effects-lens.png)
- [Time](design/ffd/frameflow-effects-time.png)
- [Light](design/ffd/frameflow-effects-light.png)
- [Edit](design/ffd/frameflow-edit-timeline.png)
- [Voice](design/ffd/frameflow-voice-agent.png)
- [Settings](design/ffd/frameflow-settings-ai.png)
