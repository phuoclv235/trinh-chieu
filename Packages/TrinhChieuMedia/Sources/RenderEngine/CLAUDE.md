# RenderEngine: lõi dựng hình Metal

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `render` (vòng vẽ, chữ, ảnh), `media` (video, `VideoPlayerPool`), `input` (bắt màn hình, cửa sổ).

## Việc

Thiết bị Metal, bộ trộn lớp, dựng chữ Core Text, ảnh, video AVFoundation, chuyển cảnh, cửa sổ đầu ra và Cửa sổ phát, Sân khấu Zoom (`StageRenderer`), bắt cửa sổ (ScreenCaptureKit), giám sát khung đứng.

## Kiểu chính

`RenderEngine`, `RenderLoop`, `FrameLoop`, `LayerCompositor`, `TextRenderer`, `TextureCache`, `VideoPlayerPool`, `VideoSource`, `StageRenderer`, `InputFrameHub`, `SourceHealth`, `RenderStallMonitor`, `OutputWindow`, `BroadcastWindow`, `VideoPlaybackState`

## Tệp nguy hiểm

`RenderLoop.swift`, `FrameLoop.swift` (luồng vẽ riêng: không chặn, không cấp phát lớn mỗi khung), `Shaders/Compose.metal`.

## Test

`Packages/TrinhChieuMedia/Tests/RenderEngineTests/` (chỉ Mac, có ảnh chuẩn: `scripts/update-golden.sh`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BroadcastWindow.swift` | `OutputSurface`, `OutputWindow` (mở rộng), `BroadcastHealth`, `BroadcastWindow`, `BroadcastNSWindow`: Cửa sổ phát: một cửa sổ 16:9 có thanh tiêu đề mang hình của đầu ra chính, để Zoom hay phần mềm họp khác chia sẻ bằng "Chia sẻ, Cửa sổ" (TZ.1). |
| `CameraCaptureSource.swift` | `CameraCaptureSource`, `CameraCaptureError`, `CameraCall`: Bắt hình một camera bằng AVFoundation làm Nguồn vào (TV.1 PR 2). |
| `CameraCaptureSupervisor.swift` | `CameraCaptureSupervisor`: Chạy các camera (TV.1 PR 2) theo ``CaptureSupervisor``, giống ``ScreenCaptureSupervisor`` cho Nguồn bắt hình: chỉ chạy camera đang được cần, nhận lại đúng thiết bị theo ``CameraMatcher``, thử lại 1, 2 |
| `CameraDevices.swift` | `CameraDeviceProviding`, `CameraDevices`: Camera thật qua phiên dò của AVFoundation: ngoài (USB, card thu), sẵn trong máy, iPhone qua Camera Liền mạch. |
| `Compositor.swift` | `QuadParams`, `MaskParams`, `ShapeParams`, `QuadFit`, `CanvasLayout`, `Compositor`: Các pipeline của `Compose.metal`: vẽ một texture, hoà tan hai texture, vẽ có mặt nạ bo góc, vẽ viền và bóng; khoá màu `drawChroma` (TV.7, `ChromaParams`). |
| `FrameLoop.swift` | `UncheckedSendableBox`, `FrameContext`, `FrameOutcome`, `FrameRenderer`, `FrameLoop`: Vòng vẽ của một đầu ra: một `CAMetalDisplayLink` chạy trên luồng riêng ưu tiên cao. |
| `FramePacer.swift` | `FramePacer`: Vẽ theo nhu cầu, dạng giữ ấm (T0.6, biện pháp B1 được giữ |
| `FrameStats.swift` | `FrameStats`, `Percentile`: Số đo của một đầu ra. |
| `GPUContext.swift` | `RenderEngineError`, `GPUContext`: Thiết bị Metal dùng chung cho toàn ứng dụng. |
| `GeneratedBackgroundPool.swift` | `GeneratedParams`, `GeneratedBackgroundPool`: Nền chuyển động `.tcbg` (N7.2): `VideoPlayerPool` giao media đuôi `.tcbg` cho bể này, vẽ `generated_fragment` (Compose.metal) vào một texture 1280x720 mỗi media, tối đa 30 lần/giây, không mở `AVPlayer`. Tệp hỏng: lớp trống, báo `SourceHealth`. |
| `GeneratedBackgroundPreview.swift` | `GeneratedBackgroundPreview`, `RenderEngine` (mở rộng): Ô xem sống của trình sửa Nền chuyển động (N7.3): vẽ bằng đúng `generated_fragment` của bộ trộn, 30 khung/giây, nên hình trong hộp sửa giống hình lên LED. |
| `ImageLoader.swift` | `ImageLoader`: Giải mã ảnh bằng `CGImageSource` ở đúng kích thước cần vẽ, không giải mã cả ảnh gốc. |
| `InputFrames.swift` | `InputFrame`, `InputFrameProvider`, `InputFrameSource`, `NoInputFrames`, `CroppedPlacement`: Một khung mới nhất của nguồn vào (cửa sổ chụp, sau này camera, NDI). |
| `LayerBlurrer.swift` | `LayerBlurrer`: Làm mờ một lớp (TB.3): lớp đã dựng ở cỡ thật trong texture phụ được thu nhỏ còn 1/``downsample`` mỗi chiều, làm mờ Gaussian bằng MPS, rồi bộ trộn phóng lên khi vẽ (lấy mẫu tuyến tính). |
| `LayerCompositor.swift` | `LayerTarget`, `DrawCommand`, `ResolvedLayer`, `SlotKey`, `BlurredContent`, `LayerCompositor`, `FinishedFrames`: Bộ trộn lớp của một đầu ra: mỗi khe (``SlotKey``) một `LayerSlot`, vẽ dưới lên trên, hoà tan theo khe; lớp có `motion` (TB.5) vẽ thẳng theo `LayerMotionPose` (`drawPosed`). Tài nguyên khung giữ cho GPU nhả trên luồng vẽ qua `FinishedFrames` (văng 24/12). |
| `LayerSlot.swift` | `LayerSource`, `LayerSlot`: Trạng thái hiển thị của một `LayerKind`: một lớp đang hiện và (khi đang chuyển cảnh) một lớp đang tới; nguồn có `motion` thì chuyển động riêng thay chuyển cảnh (`Plan.motion`). |
| `ModuleLogger.swift` | `Logger` (mở rộng): `Logger(.zoom, "Tên")` ghi subsystem `app.trinhchieu`, mục `<mã>.<tên>` (`docs/ban-do-ma.md` mục 3). |
| `OutputFrameTap.swift` | `OutputFrameTap`: Nhận bản chụp khung của một đầu ra màn hình, cho Màn chắn giữ hình khi Hệ thống sập (TR.3 mục 1.3). |
| `OutputWindow.swift` | `OutputWindow`, `OutputNSWindow`, `OutputContentView`: Cửa sổ đầu ra: không viền, phủ kín một màn hình, nằm trên mọi cửa sổ khác, ẩn con trỏ khi rê vào. |
| `PersonMatte.swift` | `CameraPixelFrame`, `PixelBufferFrameSource`, `MatteMath`, `PersonMatteEngine`, `PersonMatteWorker`, `Duration` (mở rộng): Bộ tách người (TV.5 PR 2): mỗi camera xin tách một hàng đợi, Vision person segmentation trên khung mới nhất theo bậc của `CutoutGovernor`, mặt nạ trộn theo thời gian, vòng ba texture một kênh; luồng vẽ đọc qua `InputFrameHub.latestMatte`. |
| `RenderEngine.swift` | `RenderEngine`, `OffscreenRenderer`: Lõi dựng hình: nhận cảnh cho từng vai, vẽ ra các đầu ra trên màn và các bản xem trước. |
| `RenderEngineModule.swift` | `RenderEngineModule`: Tên mô-đun, dùng làm điểm giữ chỗ cho tới khi task thật thêm mã vào. |
| `RenderLoop.swift` | `RenderLoop`: Vòng vẽ của một đầu ra (hoặc một bản xem trước) của `RenderEngine`. |
| `RenderStallMonitor.swift` | `RenderStallEvent`, `RenderStallMonitor`: Canh vòng vẽ của các đầu ra màn hình (LED, màn hình nhắc, cửa sổ phát): một lần vẽ chạy quá `limits.renderStall` (0,5 giây) là đứng hình, kể cả khi giao diện vẫn chạy bình thường; `stuckSeconds(role:)` cho nhịp tim máy dự phòng. |
| `RenderStatistics.swift` | `OutputStatistics`, `RenderStatistics`: Thống kê phát ra mỗi giây qua `RenderEngine.statistics`. |
| `RenderSupport.swift` | `OutputID`, `OutputRole`, `VideoPlaybackState`, `NoMediaLocator`, `PixelRect` (mở rộng), `PixelSize` (mở rộng), `RGBA` (mở rộng): Mã của một đầu ra, do bên gắn đặt (ví dụ mã màn hình). |
| `SceneMailbox.swift` | `MailboxEntry`, `SceneMailbox`: Hộp thư giữ cảnh mới nhất. |
| `ScreenCaptureAccess.swift` | `ScreenCaptureAccess`: Quyền Ghi màn hình, đọc đúng cả khi bạn vừa bật công tắc trong Cài đặt hệ thống lúc app đang chạy. |
| `ScreenCaptureSupervisor.swift` | `ScreenCaptureSupervisor`, `CaptureTarget`: Chạy các Nguồn bắt hình (TZ.4 PR 2) theo ``CaptureSupervisor``: chỉ chụp nguồn đang được cần, nhận lại cửa sổ theo ``WindowMatcher``, thử lại 1, 2, 5 giây khi hỏng, dừng sau 2 giây khi thôi cần, mọi l |
| `Shaders/Compose.metal` | `QuadParams`, `QuadOut`, `quad_vertex`, `quad_fragment`, `dissolve_fragment`, `MaskParams`, ... |
| `SourceHealth.swift` | `RenderIssue`, `RenderWarning`, `SourceHealth`: Ghi nhận nguồn lỗi. |
| `StageRenderer.swift` | `StageRenderer`: Vẽ Sân khấu Zoom (TZ.8 + TZ.12 đợt 1b, phần lõi của TZ.11): một mẫu ``StageVisual`` của ``StageTransition`` thành một texture. |
| `SurfaceLoop.swift` | `SurfaceLoop`: Vòng vẽ không gắn màn hình (TZ.2, camera ảo): vẽ cảnh mới nhất của một vai vào đệm `CVPixelBuffer` (IOSurface, BGRA) theo nhịp hẹn giờ, rồi giao đệm cho `onFrame`. |
| `TextLineBalance.swift` | `TextLayout` (mở rộng): Cân dòng chữ trang chiếu trên LED và mọi bản xem trước (Phuoc 2026-12-30, chọn A): chia lại từng đoạn sau khi Core Text ngắt tham lam, theo luật `SlideTextBalance` của lõi; giữ số dòng và chỗ xuống dòng có sẵn, chỉ chạy ở lần bố cục cuối của `fittedLayout`. |
| `TextRasterizer.swift` | `TextStyle`, `BGRABitmap`, `TextRasterizer`, `TextKey`, `TextTextureCache`: Vẽ chữ bằng Core Text vào bitmap rồi chép lên `MTLTexture`. |
| `TextRenderer.swift` | `TextRenderResult`, `TextRenderer`, `TextMetrics`, `FontSource`, `TextLayout`, `TextDecoration`: Đo, co, căn và vẽ một `TextBlock` bằng Core Text, kèm hiệu ứng: viền (vẽ ngoài nét chữ), bóng (làm mờ của Core Graphics) và hộp nền bo góc. |
| `TextureCache.swift` | `TextBlockKey`, `ImageKey`, `TextureKey`, `CachedTexture`, `TextureLookup`, `TextureCache`: Đệm texture cho chữ, ảnh và màu. |
| `VideoFrames.swift` | `VideoFrame`, `VideoAvailability`, `VideoConsumer`, `VideoFrameProvider`, `StillVideoProvider`: Một khung video sẵn để vẽ. |
| `VideoPlayerPool.swift` | `VideoPlayerPool`, `PoolTap`: Một `AVPlayer` cho mỗi `playbackID` đang dùng, chung cho mọi đầu ra. Móc khớp vị trí cho máy con (TM.7): `playbackStates`, `setSyncRate`, `syncSeek`; chế độ đầy đủ không gọi. |
| `VideoSource.swift` | `VideoSource`, `VideoTap`: Một video phát lặp. |
| `WarpedOverlayHost.swift` | `WarpedOverlayHost`: lớp chứa lớp phủ Core Animation (phụ đề hiệu ứng) trên cửa sổ đầu ra màn hình, chịu cùng phép chiếu kéo góc (`transform`) và mặt nạ (ảnh theo `OutputWarp.maskCoverage`) như hình Metal (G1). |
| `WindowCaptureSource.swift` | `ScreenCaptureSource`, `StreamBox`, `ScreenCaptureError`, `ScreenCaptureCall`, `InputFrameHub`: Chụp một cửa sổ, ứng dụng hay màn hình bằng ScreenCaptureKit làm nguồn vào (TZ.3, tổng quát hoá ở TZ.4 PR 2). |

<!-- /ban-do:tep -->
