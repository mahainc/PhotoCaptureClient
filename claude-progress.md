# claude-progress.md -- PhotoCaptureClient

## Current Verified State

- Last updated: 2026-12-03
- Repo root: `/Users/thanhhaikhong/Documents/PhotoCaptureClient` (branch `dev`)
- Standard startup path: `./init.sh`
- Standard verification path: `xcodebuild test -scheme PhotoCaptureClient-Package -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PhotoCaptureClientTests`, plus a device build of the consuming app (CAPTUREs) for `PhotoCaptureClientLive` and `Shaders.metal`, which the unit tests do not compile
- Last verified commit: the commit that adds the session-006 entry
- Last verification result: PASS — PhotoCaptureClientTests 14/14 and MultiCamClientTests 22/22 on the iOS simulator; CAPTUREs device build green; clean-code gate CC=PASS with accepted debt
- Features passing: 13 / 14 — every feature except detection-005 (not_started)
- Highest-priority unfinished feature: detection-005
- Blockers: none
- Next best step: confirm movie recording on a device; then whatever the consuming app needs next (picked-photo import); otherwise detection-005
- What must not change while doing it: the two-beat camera flow (preview full-rate, detection throttled ~3 fps); `PreviewFilterUniforms` identical in `PreviewUniforms.swift` and `Shaders.metal`; public API only grows

## Known Issues

<!-- One line each: the symptom, and the input or command that triggers it. An entry is
     deleted only when a verification run proves it fixed -- never because it stopped
     being mentioned. Anything here that blocks work is also named on Blockers above. -->

- v0.5.0 đã tag (annotated, trỏ 3b2fdb9) + push + GitHub Release (Latest) 2026-10-06. BÀI HỌC: publish = tag + release ĐI CÙNG NHAU. Các tag v0.2.1/v0.3.0/v0.3.1/v0.4.0 vẫn là tag-trần thiếu GitHub Release (GH release mới có v0.1.0/v0.2.0/v0.5.0) — bổ sung nếu cần.
- gestures-001 + drop-macOS (commit a7263ff, 79e0aa6 trên dev) nằm SAU v0.5.0 → dành cho 0.6.0 (sau khi gestures validate trên device).
- App tiêu thụ (Lensy) `Features/Package.swift` đang local-path override tạm → cần đổi về `from: "0.5.0"` sau khi đã release.
- clean-code gate đang hoãn tới bước tích hợp.
- Cần trim `DiagnosticLog` + bỏ log DEPTH verbose trước bản release thật.
- 2026-12-02: level-2 unit test NAY chạy được trên iOS simulator: `xcodebuild test -scheme PhotoCaptureClient-Package -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PhotoCaptureClientTests`. Hai thứ từng chặn: (1) pin cũ swift-sharing 2.7.4 không link được với SDK iOS 27 (`SharedReader … SwiftUI.State` undefined khi link ObjectDetectionClientTests) → đã `swift package update` (swift-sharing 2.10.1, TCA 1.26.2, dependencies 1.17.2, …); (2) `.swift-format` thiếu khóa `orderedImports.shouldGroupImports` mà swift-format mới bắt buộc → đã thêm `false`. Wrapper `swift-test` vẫn không route iOS cho gói SPM thuần.
- Gói nay là **iOS-only** (đã bỏ `.macOS` + mọi nhánh macOS/AppKit — xem Decision 2026-10-06). Hệ quả: `swift test` trên host macOS KHÔNG hợp lệ nữa (code iOS-only); SourceKit trong editor (đánh giá theo macOS host) sẽ báo đỏ `AVCaptureDepthDataOutput unavailable in macOS`, `Cannot find 'preferred'/'isRaw'`, `PreviewView has no member 'view'`… — đó là NHIỄU editor theo macOS, KHÔNG phải lỗi iOS. Verification thật = `xcode-build --platform ios` (xanh). Level-2 unit test cần route qua iOS simulator; wrapper `swift-test` hiện không route iOS cho gói SPM thuần (không có scheme) → unit test tự động vẫn chưa chạy được, cần dựng scheme iOS nếu muốn level-2.

- 2026-12-02 · 60 fps unverified — `setFrameRate(60)` is a no-op when the `.photo`-preset format tops out at 30 fps, which is common; no device check yet.
- 2026-12-02 · Sharpness and grain are resolution-dependent — the kernel works per pixel, so on a 12 MP photo (capture-002) they read weaker and finer than on the preview.

## Decisions Made

<!-- What a later session would otherwise re-litigate from scratch. Not a design document.
     Entry shape -- copy, do not edit this block:
     ### 2026-10-06: <the decision, in one line>
     - Reason:
     - Rejected alternative:
     - Constraint it imposes: -->

### 2026-10-06: Gói là iOS-only — bỏ hết khai báo macOS
- Reason: user xác nhận "không build cho mac"; các nhánh AppKit/NSView + stub macOS chỉ là nợ không dùng.
- Rejected alternative: giữ cross-platform và guard depth API bằng `#if os(iOS)` để `swift test` chạy host macOS.
- Constraint it imposes: `Package.swift` chỉ còn `.iOS(.v17)`; đã xoá `import AppKit`, `NSView`, stub `setZoomFactor`/`getPreviewView` macOS, `.noop` liveValue macOS. Giữ nguyên các guard `#if os(iOS)` (và whole-file wrapper trong *Live) — chúng là guard iOS, không phải khai báo macOS. SourceKit editor báo đỏ theo macOS là nhiễu, không phải lỗi iOS. Unit test level-2 phải chạy trên iOS simulator.

### 2026-10-06: Model YOLO dùng AGPL-3.0; tách bạch khỏi stack tracker clean-room
- Reason: đã chấp nhận giấy phép AGPL của model Ultralytics YOLO.
- Rejected alternative: tự train/đổi model giấy phép khác.
- Constraint it imposes: `Sources/ObjectTracking` không được chứa code AGPL — xem `Sources/ObjectTracking/Attribution.swift`.

### 2026-10-06: Center-first khi chọn chủ thể cho center-dot
- Reason: người dùng hướng máy vào vật nào là có chủ đích.
- Rejected alternative: chọn theo vật gần nhất (depth-first).
- Constraint it imposes: depth chỉ là tiebreaker trong `centreTieBand`; có hysteresis + hold khi dropout.

### 2026-10-06: Ưu tiên depth phần cứng, monocular chỉ fallback
- Reason: depth cảm biến là mét và chính xác hơn; monocular là tương đối + model inference thứ hai.
- Rejected alternative: luôn chạy monocular `yolo26n-depth`.
- Constraint it imposes: `DepthEstimator` chỉ chạy khi `depthBuffer == nil`.

### 2026-10-06: Flow camera "hai nhịp" là nguyên tắc cốt lõi
- Reason: ML không được đè lên preview; preview phải full-rate và độc lập YOLO.
- Rejected alternative: một nhịp dùng chung cho cả preview lẫn inference.
- Constraint it imposes: preview gọi `onFrame?` mỗi frame; detection throttle ~3fps + `.bufferingNewest(1)`.

### 2026-10-06: "Đo, đừng đoán" cho giả thuyết nhiệt
- Reason: đo trên thiết bị cho thấy pipeline ML/depth/motion của gói KHÔNG phải nguồn nhiệt (CoreML 0,5% · depth 0,1% · motion 0,04% một core); thủ phạm ở phía app tiêu thụ (overlay SwiftUI animate ở display-rate).
- Rejected alternative: tối ưu depth/filtering trong gói để giảm nhiệt (đã đo là gần như vô ích).
- Constraint it imposes: trước khi tối ưu nhiệt phải đo (xctrace Time/Power/Core ML trên device).

## Session Log

<!-- Keep the five most recent sessions. Older blocks are deleted, not moved elsewhere:
     `git log` is already the complete record, and anything worth remembering longer than
     five sessions belongs under Decisions Made or Known Issues, which are never trimmed.
     Every session reads this file at startup, so it is the one artifact whose length has
     to stay bounded. -->

### 2026-12-03 · session-009 · unverified · Open frame shapes; the preview frames them; photos and movies are cut to them; movies now go through AVAssetWriter
**The preview aspect-filled the camera into a ~9:19.5 screen, so in 4:3 it showed about 61% of the photo's width, and `AVCaptureMovieFileOutput` could not cut a movie to any shape.**
- `AspectRatio` (public struct, `long:short`, `.standard` / `.square` / `.fiveByFour` / `.widescreen`) is open: a platform's shape is one more `static let`. It replaces the closed `VideoAspectRatio` enum (`VideoSettings.aspectRatio` changed type) — an API break of a session-007 addition that was never released.
- `setPhotoAspectRatio(AspectRatio)` crops every HEIF/JPEG photo (`PhotoFinisher`: look, then crop, one re-encode, EXIF size updated; RAW untouched).
- New `setPreviewScaling(PreviewScaling)`: `.fit` (default) or `.fill`, which covers the view with the frame's middle (`PreviewFraming.filling`), blended over 0.3 s (`EasedValue`).
- Preview: the frame is fitted full-width and centred (`PreviewFraming`), the rest dimmed to 25% (`AspectFillUniforms.frameSize`, Swift and Metal kept identical), easing 0.3 s between shapes; video mode frames `VideoSettings.aspectRatio`.
- Movies: `AVAssetWriter` replaces the movie file output. Frames come from the preview's `AVCaptureVideoDataOutput`; `MovieFrameRenderer` runs the look kernel (`LookKernel`, shared with photos) and blits the frame shape into the writer's buffer; sound comes from an `AVCaptureAudioDataOutput`. At most 3 frames wait, so held buffers never starve the preview. Stabilization now sits on the video data connection, so the preview is steadied too. Shapes wider than 4:3 record from 16:9 formats, the rest from 4:3.
Evidence: PhotoCaptureClientTests 33/33 on the iOS simulator (FramingTests 9, MovieFramingTests 5 new); CAPTUREs device build installed.
Bound: no movie written through the writer has been played back yet; sound sync, the sideways and front-camera turns and heat at 4K are unchecked. HDR video is 8-bit (the BGRA preview stream). The histogram reads the whole frame.

### 2026-12-03 · session-008 · unverified · Frame rate reaches video formats; activeCapture reports what runs
**A requested frame rate was silently dropped when the active format could not run it, and video format choice ignored it.**
- `setFrameRate` remembers the rate (`requestedFrameRate`). Video format choice ranks it after height and before HDR, and in video mode an unreachable rate re-selects the format. Photo mode still runs its full-resolution format.
- New `activeCapture() -> ActiveCapture?` (pure API growth): frame size, fps, HDR, video mode, and in video mode stabilization, codec and microphone.
- `VideoSettings.targetHeight` and `VideoAspectRatio.matches(width:height:)` are now public, so the app can compare without copying the numbers.
Evidence: PhotoCaptureClientTests 14 + 5 (AVFoundation codec and stabilization read back) and MultiCamClientTests 22 on the iOS simulator; both Live targets compile.
Bound: not run on a device.

### 2026-12-03 · session-007 · unverified · Video settings: resolution, aspect ratio, codec, stabilization, HDR, sound
**`setVideoSettings(VideoSettings)` says how video mode records; every field is best effort on the hardware at hand.**
- Format: the tallest format of the asked shape (16:9 or 4:3) at or below the target height (720, 1080, 2160 or 3024 rows) that reaches 30 fps, then HDR-capable when asked, then unbinned. With no such format the `.high` preset stays.
- Codec goes on the movie connection when `availableVideoCodecTypes` offers it. Stabilization falls back Cinematic → Standard → Off. HDR is set only on a format that supports it, because setting it elsewhere raises an exception.
- Sound: the microphone is attached or removed to match `recordsAudio`. Settings survive mode switches, camera switches and restarts; a camera switch in video mode re-applies them.
- PhotoCaptureClientTests now links PhotoCaptureClientLive, for 4 new tests (target heights, aspect matching, stabilization fallback, codec mapping).
Evidence: PhotoCaptureClientTests 14 + 4 and MultiCamClientTests 22 on the iOS simulator; both Live targets compile; clean-code CC=PASS.
Bound: format choice is not tested against real `AVCaptureDevice.Format`s (they cannot be built in a test), and nothing has run on a device.

### 2026-12-02 · session-006 · unverified · Movie recording added; MultiCam pause/resume keeps a gap-free timeline
**CAPTUREs' video mode needed real recording; the client can now switch the session to video and record a movie with sound.**
- New endpoints: `setVideoMode(Bool)`, `recordMovie(rotationAngle) -> URL` (returns when the recording ends; the caller owns the file) and `stopRecording()`.
- Video mode uses the `.high` preset (16:9), adds `AVCaptureMovieFileOutput` and the microphone, and drops depth. Photo mode restores `.photo` and depth. `isVideoMode` survives `teardown`, so `configureSession` and `switchCamera` honour it.
- A recording that ends with `AVErrorRecordingSuccessfullyFinishedKey` set still returns its file. Connection rotation and mirroring now share one `orient(_:rotationAngle:mirrored:)`. `BackgroundActivity` keeps a recording and its save alive after the app leaves the foreground.
- MultiCam: `RecordingTimeline` cuts every paused span out of video, audio and composed-frame timestamps. `RecordingPipeline` merges its three writer types into one `Writer`, and `stopRecording` throws `.recordingFailed` when nothing was written. `onRecordingFrame` no longer carries a time.
Evidence: PhotoCaptureClientTests 14/14 and MultiCamClientTests 22/22 on the iOS simulator (9 new `RecordingTimeline` tests); CAPTUREs device build green; CAPTUREs 88/88 unit tests, 4 of them on the recording flow (with mocks). clean-code: the round cap was reset by the user with 9 findings accepted as debt, among them 2 pre-existing `@unchecked Sendable` in `RecordingPipeline`.
Bound: never run on a device. Movie output beside the video data output and the microphone prompt are unproven on hardware. `xcodebuild test` needs to run outside the shell sandbox: inside it, `coremlc` cannot write into `DerivedData`.

### 2026-12-02 · session-005 · verified · Manual controls, preview looks, photo format and look-baked capture added
**Four features added for CAPTUREs: controls-003, adjust-002, capture-001, capture-002.** The app needed every camera control as a placeable element, and needed real photo capture.
- New controls: manual focus with an autofocus return, tint independent of kelvin, AE/AF lock, 24/30/60 fps, and the ultra-wide and telephoto lenses. Readings now carry focus, tint and field of view.
- Preview looks: warmth, vignette, sharpness and grain, in the same kernel as the tone controls.
- `PhotoSettings` gained `format`, `rotationAngle` and `appliesPreviewLook`. `PhotoLookRenderer` re-runs the kernel over a HEIF/JPEG off the main thread.
Evidence: 14/14 unit tests on the iOS simulator; CAPTUREs device build green; clean-code PASS on every commit (b7765f6, 0988492, 880dc2e, 77f31ac); the user accepted each on haikt-vtn-ios.
Bound: RAW is never filtered; 60 fps and the look on a full-resolution photo are not measured on device (see Known Issues).
Next: detection-005.
Next: give RAW+processed capture a look-baked companion if the app asks for it.
