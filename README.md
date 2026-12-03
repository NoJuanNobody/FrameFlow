# FrameFlow

FrameFlow turns one video you already have into four. You pick a clip from Photos. The app reads the original file, probes the real frame rate, and derives slow motion, normal speed, time-lapse, and cinematic versions. It does not open the camera and it does not record.

The phone UI follows the nine FigCraft frames in [`design/ffd`](design/ffd): Pick, Creating, Saved, Effects (Lens, Time, Light), Edit, Voice, and Settings. The product rules live in [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md). The review that those rules absorbed is [`docs/PLAN_REVIEW.md`](docs/PLAN_REVIEW.md).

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

Effects run after the version’s own retiming, in this order: time, then lens, then light. All 14 lens effects have a filter: fisheye (`v360`), vignette, grain, color fringe (`chromashift`), bloom, halation, tilt-shift, anamorphic, barrel (`lenscorrection`), light leaks, lens flare, motion blur, soft edges, and background blur. Light leaks and lens flare are drawn with `geq`. No licensed overlay clips are bundled. Background blur is a center-weighted mask, not on-device subject segmentation. Lens flare and background blur are marked Slow.

Timeline layers that ffmpeg can window use `enable='between(t,a,b)'`. Fisheye, reverse, minterpolate, and graph filters use split, filter, and `overlay=enable=` instead. Reverse runs after the clip is already at the output rate, in chunks that stay under 512 MB and two seconds.

The edit screen is a JSON edit decision list. Only `TimelineEditor` mutates it. Undo and redo restore snapshots. Export is a separate file. Play builds a 540p, four-second proxy with the same runner the phone uses and plays it with `video_player` when the source is a real file. Sample clips have no file to play.

The voice sheet talks to OpenRouter only at `https://openrouter.ai/api/v1/chat/completions`. You type the model name. The key is stored with `flutter_secure_storage` (iOS keychain `first_unlock_this_device`, Android default RSA-OAEP and AES-GCM). Logs pass through `redactSecrets`. Tool calls stop after 8 rounds. `get_project` returns ids and parameters, never file paths. Export and delete always need a tap. Cloud transcription and the monthly spend cap are off until you turn them on.

## Picture and licensing

SDR is the default. An HDR source is tone-mapped with `zscale` and `tonemap=hable` into BT.709. The Settings switch asks for HDR HLG 10-bit HEVC (`hevc_videotoolbox`, `main10`, `p010le`, `arib-std-b67`, `hvc1`). That path is iOS-only and turns off when any effect is on. Dolby Vision RPU is dropped.

The phone encoder is hardware: `h264_videotoolbox` at about 20 Mbps, `yuv420p`, or `hevc_videotoolbox` for the HDR path. Android uses `h264_mediacodec` or `hevc_mediacodec`. It never selects `libx264`. If the hardware encoder fails, that version retries once with mpeg4. A desktop demo may pass another encoder to the CLI; that encoder is not what the phone ships.

The phone links `ffmpeg_kit_flutter_new_full` (LGPL, zimg, VideoToolbox, MediaCodec, no GPL codecs). The package named `ffmpeg_kit_flutter_new` is the GPL build and includes libx264, so it is not a dependency. iOS encodes with `h264_videotoolbox` or `hevc_videotoolbox`. Android encodes with `h264_mediacodec` or `hevc_mediacodec`. If that fails, the same version retries with mpeg4, which is part of FFmpeg’s LGPL core. libopenh264 is BSD and would be allowed, but this kit does not bundle it. Linux tests keep `ProcessFfmpegRunner`, which shells out to `ffmpeg`, behind the same `FfmpegRunner` interface. LGPL on iOS still expects a way to relink. That is an obligation to decide before an App Store release, not legal advice. FrameFlow’s own source is MIT. See [LICENSE](LICENSE) and the Licenses screen.

## What is implemented

Fully implemented and covered by tests:

- Derive math, index-based `setpts`, `fps=` for normal and cinematic, cinematic `tmix`, audio policy, hardware encoder arguments, no `libx264`.
- Frame-rate tiers, automatic time-lapse, slo-mo rejection under 100 fps, VFR and HDR probe parsing, storage estimate.
- All 14 lens filters, time controls, light controls, chain order, timeline `enable` versus overlay.
- Chunked reverse planner.
- Edit decision list, undo, redo, split, trim nudge, edit filter graph.
- Agent tool checks, confirm-before-export-and-delete, round cap, secret redaction, pinned URL.
- Pick, Creating (with an Effects sheet on every tile), Saved, Edit, Voice, and Settings screens. Sample clips exercise the flow when Photos is empty. A sample is labeled as a plan, not a saved file.
- Photos import asks for the original file (`loadFile(isOrigin: true)`) and re-probes it with FFprobeKit on a phone. Files import refuses RAW and plans a 1080p HEVC proxy. Saves go to a FrameFlow album when `gal` can create one.
- FFmpegKit statistics drive the progress on each Creating tile. Cancel stops the session. The queue is written to app support and, after a kill, unfinished versions come back as “Paused — tap to continue”.
- iOS asks for extra background time and, on iOS 26, submits a `BGContinuedProcessingTask`. Android runs a foreground service with a progress notification (`dataSync`, and `mediaProcessing` on API 35).

Fully implemented (previously stubbed):

- iCloud download progress is shown as "Downloading from iCloud… N%" while `loadFile` waits.
- Voice agent: `speech_to_text` for on-device STT, `flutter_tts` for spoken responses, and OpenRouter HTTP calls for tool execution. Microphone permission is requested, and the API key you save is used for chat completions. Push-to-talk activates live recognition.
- Smooth slow motion: Settings toggles for "Smooth mode (frame interpolation)" and "Allow smooth mode on longer clips". The planner uses `minterpolate` when enabled. 30 fps clips can now derive smooth slow motion.

Intentional limitations:

- iCloud download progress is not shown. The import waits on `loadFile`.
- The edit preview builds a 540p proxy when a real file is selected. Sample clips have nothing to play.
- Voice uses a local stand-in utterance. `speech_to_text` and `flutter_tts` are dependencies, and the microphone permission is only for the agent, but live recognition is not connected. No OpenRouter call is made without a key you save yourself.
- Smooth slow motion is a planner warning and a per-effect “fill in frames” switch. It is not applied automatically to the 30 fps version.
- Subject segmentation is not used. Background blur stays a center mask.
- No golden HLG or variable-frame-rate media files are in the repo. Those cases are tested from probe data and filter strings.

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
