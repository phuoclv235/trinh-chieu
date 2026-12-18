# Bản đồ mã

Đọc tệp này **trước khi mở mã**. Khi có lỗi hay việc mới: tra mục 1 theo triệu chứng, mở `CLAUDE.md` của module ở mục 2, rồi chỉ mở 2 đến 3 tệp được chỉ. Bảng "Tệp" trong `CLAUDE.md` của mỗi module liệt kê mọi tệp kèm các kiểu khai báo trong đó, nên tìm "kiểu X nằm đâu" bằng `grep -rn '`X`' --include=CLAUDE.md App Packages Extensions Tools` thay vì đọc mã.

Bản đồ được CI giữ đúng (mục 5): thêm, xoá, đổi tên tệp hay kiểu chính mà không sửa bản đồ thì CI đỏ.

## 1. Tra theo triệu chứng

Cột "Nhật ký" là mã module trong nhật ký hệ thống (mục 3) và tệp chẩn đoán (mục 4).

| Triệu chứng | Mở trước | Nhật ký |
| --- | --- | --- |
| App đứng, quay cầu vồng, "Không phản hồi" | `treo-*.txt` và `incidents.jsonl` (mục 4) trước, rồi `App/TrinhChieu/Diagnostics/HangSampler.swift`, `App/TrinhChieu/Diagnostics/AppDiagnostics.swift` | `diag` |
| Đầu ra đen hoặc mất khung khi Hệ thống sập, khởi động lại (Màn chắn) | `App/TrinhChieu/Outputs/CurtainClient.swift`, `Extensions/Curtain/CurtainServer.swift`, `Packages/TrinhChieuCore/Sources/CurtainKit/CurtainRelaunchPolicy.swift`, `Packages/TrinhChieuCore/Sources/CurtainKit/CurtainSlots.swift` | `output`; Màn chắn: `app.trinhchieu.TrinhChieu.Curtain` |
| Hệ thống tự mở lại liên tục, hộp thoại "không tự mở lại được", hoặc ⌘Q mà vẫn mở lại | `Extensions/Curtain/CurtainAppDelegate.swift`, `Packages/TrinhChieuCore/Sources/CurtainKit/CurtainRelaunchPolicy.swift`, `App/TrinhChieu/Outputs/CurtainConnection.swift` | `output` |
| Đèn không nhận tín hiệu, dây USB-DMX không thấy, báo quyền Mạng cục bộ | `Packages/TrinhChieuCore/Sources/LightingIO/Packets.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/SerialPort.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/UDPSocket.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/Transports.swift` | |
| Đèn giật, khựng nhịp, tắt phụt khi dừng, rút dây USB-DMX cắm lại không chạy tiếp | `Packages/TrinhChieuCore/Sources/LightingIO/LightingRunner.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/Transports.swift` | |
| Cắm dây USB-DMX không nhận, nhận nhầm cổng nối tiếp khác, báo "chưa chắc là dây USB-DMX" | `Packages/TrinhChieuCore/Sources/LightingIO/Cable/DMXCable.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/Cable/DMXCableMonitor.swift` | `light` |
| Rút dây cắm lại đèn không chạy tiếp, trạng thái dây sai, tắt công tắc đèn bị tối, còn gửi sau khi tắt | `Packages/TrinhChieuCore/Sources/LightingIO/Session/LightingSession.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/Session/MachineRouteSink.swift`, `Packages/TrinhChieuCore/Sources/LightingIO/Session/LightingLinkStatus.swift` | `light` |
| Bật lại công tắc đèn mà đèn tự đổi, không thấy lời mời "Cảnh đèn lần trước", thiết lập đèn mất | `Packages/TrinhChieuCore/Sources/Lighting/Store/LightingJournal.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Settings/LightingSettings.swift` | `light` |
| Bật "Dùng điều khiển đèn" mà không thấy gì, tắt công tắc đèn vẫn còn gửi, đổi thư viện đèn bị tối, cảnh báo rớt dây không mất | `App/TrinhChieu/Lighting/LightingModule.swift`, `App/TrinhChieu/Settings/LightingSettingsTab.swift`, `App/TrinhChieu/Environment/AppEnvironment.swift` | `light` |
| Đèn ra sai màu, sai độ sáng, mờ giật, nhả cảnh không về cảnh cũ | `Packages/TrinhChieuCore/Sources/Lighting/Engine/LightingEngine.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Engine/LightingSnapshot.swift` | |
| Bật đèn mà không thấy ô Đèn ở Trực tiếp, bấm Cảnh đèn không đổi, Tắt đèn bấm nhầm là tắt, thanh chuyển cảnh chạy mãi | `App/TrinhChieu/Lighting/LightingLiveBlock.swift`, `App/TrinhChieu/Lighting/SceneButton.swift`, `App/TrinhChieu/Live/MonitorBand.swift` | `light` |
| Không mở được cửa sổ Cảnh đèn, Lưu cảnh bị khoá, chấm sơ đồ sai màu, đóng cửa sổ mà đèn vẫn theo bản xem thử | `App/TrinhChieu/Lighting/LightSceneEditorWindow.swift`, `App/TrinhChieu/Lighting/LightSceneDraft.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Scene/SceneValidator.swift` | `light` |
| Giàn đèn báo chồng địa chỉ, tràn kênh 512, tệp `lighting/` đọc mất đèn | `Packages/TrinhChieuCore/Sources/Lighting/Checks/RigValidator.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Codec/LightingCodec.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Codec/LenientDecoding.swift` | |
| Bấm Cảnh đèn mà đèn không đổi, nhóm không nhắc tới bị đổi | `Packages/TrinhChieuCore/Sources/Lighting/Playback/LightingReducer.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Scene/SceneResolver.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Playback/LightingController.swift` | |
| Mở lại app đèn không về cảnh cũ, mời "Cảnh đèn lần trước" sai lúc | `Packages/TrinhChieuCore/Sources/Lighting/Store/LightingJournal.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Playback/LightingController.swift` | |
| Sang trang hay mục có Cảnh đèn mà đèn không đổi, đổi hai lần, rời mục đèn không về cảnh cũ, Đóng băng mà đèn vẫn đổi, Kiểm tra báo sai về đèn | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowController.swift` (mục "Đèn (TL.8)"), `Packages/TrinhChieuCore/Sources/CoreModel/Show/LightOrderQueue.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Control/LightingSink.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Preflight/PreflightContent.swift`, `App/TrinhChieu/Lighting/LightingShowBridge.swift` | `show`, `light` |
| Không thấy menu "Đèn" trong Thêm hành động, dòng "Cảnh đèn" của mục chọn sai, kéo nút Cảnh đèn lên mục không gắn, thiếu dấu đèn hay dòng đèn trong ô "Sắp đổi" | `App/TrinhChieu/Lighting/LightActionViews.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Editing/ItemActionsEditing.swift` (mục "Cảnh đèn"), `App/TrinhChieu/Live/ItemActionCommands.swift`, `App/TrinhChieu/Live/ItemActionsSheet.swift` | `light` |
| Đổi cảnh hay chồng cảnh bị nháy, độ sáng nhảy | `Packages/TrinhChieuCore/Sources/Lighting/Engine/LightingEngine.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Playback/LightingSnapshotBuilder.swift`, `Packages/TrinhChieuCore/Sources/Lighting/Playback/LightingPlayback.swift` | |
| App sập, mở lại hỏi khôi phục | `Packages/TrinhChieuCore/Sources/LibraryStore/ShowJournal.swift`, `App/TrinhChieu/Status/RecoveryBanner.swift` | `diag`, `lib` |
| Bấm trang mà đầu ra không đổi hoặc chậm | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowController.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver.swift`, `App/TrinhChieu/Environment/CoreBridges.swift` (`AppSceneSink`), `Packages/TrinhChieuMedia/Sources/RenderEngine/SceneMailbox.swift` | `show`, `render` |
| Phím tắt khi chiếu không ăn, ăn nhầm | `App/TrinhChieu/Live/LiveKeyMonitor.swift`, `App/TrinhChieu/Live/LiveCommands.swift` | `live` |
| Khung hình rớt, giật, đèn khung đỏ | `Packages/TrinhChieuMedia/Sources/RenderEngine/RenderLoop.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/FramePacer.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/RenderStallMonitor.swift`, `App/TrinhChieu/Status/FrameHealth.swift` | `render` |
| Chữ sai cỡ, sai font, tràn, mất dấu | `Packages/TrinhChieuMedia/Sources/RenderEngine/TextRenderer.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/TextRasterizer.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Render/RenderItemTransform.swift` | `render` |
| Clip, video nền không lên hình, "không giải mã được" | `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoPlayerPool.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoSource.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/SourceHealth.swift`; loa vắng làm hỏng clip: test `AbsentAudioDevicePoolTests` | `media` |
| Clip giật, đứng hình khi bấm Gửi đi hay mở xem trước | `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoFrames.swift`, `App/TrinhChieu/Views/OutputPreview.swift` | `media`, `render` |
| Nền chuyển động (`.tcbg`) không lên, đen, giật hay đứng yên sai | `Packages/TrinhChieuMedia/Sources/RenderEngine/GeneratedBackgroundPool.swift` (bộ vẽ, nhịp 30 khung/giây), `Packages/TrinhChieuMedia/Sources/RenderEngine/Shaders/Compose.metal` (`generated_fragment`), `Packages/TrinhChieuCore/Sources/CoreModel/Document/GeneratedBackground.swift` (thông số, thời gian shader) | `media` |
| Chỉnh hình nguồn (màu, cân trắng, xoay 180 độ camera hay cửa sổ) không có tác dụng hoặc chỉ một đầu ra có | `Packages/TrinhChieuMedia/Sources/RenderEngine/WindowCaptureSource.swift` (`InputFrameHub.setAdjusts`), `Packages/TrinhChieuMedia/Sources/RenderEngine/LayerCompositor.swift` (`drawInput`), `Packages/TrinhChieuMedia/Sources/RenderEngine/Compositor.swift` (`drawSource`, `source_fragment`), `App/TrinhChieu/Inputs/CaptureSourcesController.swift` | `render` |
| Bấm nút bàn MIDI hay gửi OSC (QLab, Companion, TouchOSC) mà Hệ thống không phản ứng; "Mất bàn MIDI" | `App/TrinhChieu/Control/ControlLinkService.swift` (MIDI luôn nghe; OSC theo `AppSettings.oscInbound`), `App/TrinhChieu/Settings/DevicesSettingsTab.swift` (Cài đặt › Thiết bị), "Gán nút" trong `App/TrinhChieu/Settings/ShortcutsSettingsTab.swift`, `App/TrinhChieu/Control/MIDIInputService.swift`, `App/TrinhChieu/Control/OSCServer.swift`; bảng địa chỉ `Packages/TrinhChieuCore/Sources/ControlLink/OSCAddressMap.swift` | `remote` |
| Lệnh ra thiết bị (máy chiếu PJLink, OSC tới bàn trộn, bàn đèn, MIDI ra) không tới, "Không gửi được lệnh tới…", Gửi thử lỗi, sự kiện `/trinhchieu/event/…` không phát | `App/TrinhChieu/Control/DeviceCommandDispatcher.swift` (hàng đợi, cảnh báo, `ShowEventBroadcaster`), `App/TrinhChieu/Control/DeviceTransport.swift` (UDP, TCP PJLink, MIDI ra), `App/TrinhChieu/Settings/ExternalDeviceEditor.swift`, hộp `App/TrinhChieu/Editor/DeviceCommandSheet.swift`; lõi `Packages/TrinhChieuCore/Sources/CoreModel/Control/ExternalDevice.swift`, `Packages/TrinhChieuCore/Sources/ControlLink/PJLinkCodec.swift` | `remote` |
| Màn máy chiếu kéo góc sai, méo, đen cả màn, che mép sai chỗ; LED chậm đi khi không dùng kéo góc | `Packages/TrinhChieuMedia/Sources/RenderEngine/RenderLoop.swift` (lượt kéo góc, `setWarp`), `Packages/TrinhChieuMedia/Sources/RenderEngine/Compositor.swift` (`WarpParams`, `encodeWarp`, `warp_fragment`), `Packages/TrinhChieuCore/Sources/CoreModel/Render/OutputWarp.swift`, `App/TrinhChieu/Outputs/OutputRouter.swift` (đẩy `OutputAssignment.warp`, `previewWarp` khi đang kéo); bảng chỉnh `App/TrinhChieu/Settings/OutputWarpEditor.swift` (nút "Kéo góc…" ở Cài đặt › Đầu ra); lối thoát ⌘K "Tắt kéo góc mọi đầu ra" | `render` |
| Ảnh thử không hiện, không tắt được, tắt xong LED đen hay nháy; ảnh thử lọt sang màn nhắc | `Packages/TrinhChieuMedia/Sources/RenderEngine/RenderEngine.swift` (`setTestPattern`, `lastScenes`), `Packages/TrinhChieuCore/Sources/CoreModel/Render/TestPattern.swift` (dựng cảnh), `App/TrinhChieu/Outputs/MainOutputLive.swift` (`requestTestPattern`, hỏi lại), `App/TrinhChieu/Outputs/OutputCommands.swift` (menu Đầu ra › Ảnh thử), `App/TrinhChieu/Views/OutputPreview.swift` (`TestPatternTag`) | `render` |
| Tua clip khi đang chiếu (dải tua dưới khung LED) | `App/TrinhChieu/Live/ClipTransport.swift`, `App/TrinhChieu/Live/ClipTransportStrip.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoPlayerPool.swift` | `media` |
| Clip hết rồi làm gì (dừng, lặp, sang mục) | `Packages/TrinhChieuCore/Sources/CoreModel/Document/EndAction.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+EndAction.swift` | `show`, `media` |
| Mục video của chương trình không tự sang mục kế khi hết, danh sách phát video không phát tiếp mục kế | `Packages/TrinhChieuCore/Sources/CoreModel/Show/SlideSequence.swift` (`init(planMedia:)`), `Packages/TrinhChieuCore/Sources/CoreModel/Show/PlaylistFollow.swift`, `refreshPlaylistFollows()` trong `App/TrinhChieu/Live/EverythingSearchCommands.swift` | `show`, `media` |
| Phát tiếp clip bị khựng, đứng khung lâu (số đo "Nối clip: … ms") | `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoPlayerPool.swift` (`noteJoin`) | `media` |
| Phụ đề làm rớt khung, chữ trang chiếu dựng lại chậm khi phụ đề chạy lâu, "Dòng phụ đề vẽ chậm" | `Packages/TrinhChieuMedia/Sources/RenderEngine/TextureCache.swift` (ngăn dòng phụ đề) | `render` |
| Khung Media: ngăn Nền, Clip, Lớp phủ, danh sách phát, ảnh thu nhỏ | `App/TrinhChieu/Live/MediaPanel.swift`, `App/TrinhChieu/Live/MediaPanelModel.swift`, `App/TrinhChieu/Live/MediaRoleCommands.swift`, `App/TrinhChieu/Live/MediaThumbnails.swift` | `media` |
| Nền chuyển động (`.tcbg`): thông số, bộ dựng sẵn, đứng yên trên hình gửi Zoom, tệp hỏng | `Packages/TrinhChieuCore/Sources/CoreModel/Document/GeneratedBackground.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+GeneratedBackground.swift`, `SceneResolver.markGeneratedStill` trong `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver.swift` | `media`, `lib` |
| Hộp sửa Nền chuyển động: ô xem sống đen, chỉnh không đổi LED, Huỷ không trả lại, thẻ ngăn Nền thiếu huy hiệu hay ô "Nền chuyển động mới" | `App/TrinhChieu/Live/GeneratedBackgroundEditor.swift` (hộp sửa, `AppEnvironment.generatedBackgroundEdit`), `Packages/TrinhChieuMedia/Sources/RenderEngine/GeneratedBackgroundPreview.swift` (ô xem, `RenderEngine.updateGeneratedBackground`), `MediaCard` trong `App/TrinhChieu/Live/MediaPanel.swift` | `media` |
| Camera hay nguồn vào sai màu, tối, lộn ngược; Lấy trắng; Trễ tiếng | `Packages/TrinhChieuCore/Sources/CoreModel/Input/SourceAdjust.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Input/AudioDelayLine.swift`, trường `adjust` trong `Packages/TrinhChieuCore/Sources/CoreModel/Input/InputSource.swift`; hộp Chỉnh hình: `App/TrinhChieu/Live/SourceAdjustSheet.swift`, `App/TrinhChieu/Inputs/SourceAdjustImaging.swift` (ô xem lệch màu với LED, bấm Lấy trắng sai chỗ) | `input` |
| Mốc trên video không chạy, chạy hai lần, lời nhắn của mốc không tự xoá | `Packages/TrinhChieuCore/Sources/CoreModel/Document/MediaCue.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/MediaCueRunner.swift`, `runMediaCues()` trong `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowController.swift` | `show` |
| Vạch mốc không hiện trên dải tua, bảng "Mốc của clip" không lưu, mốc hỏng không được Kiểm tra trước buổi nhóm báo | `App/TrinhChieu/Live/MediaCueEditor.swift` (bảng, lưu qua `saveMediaCues`), `ScrubBar` trong `App/TrinhChieu/Live/ClipTransportStrip.swift`, `brokenCueSubjects` trong `Packages/TrinhChieuCore/Sources/CoreModel/Preflight/PreflightContent.swift` | `media` |
| Không có tiếng clip, tiếng nền, sai loa | `App/TrinhChieu/Live/AudioLayerPlayer.swift`, `App/TrinhChieu/Environment/AudioDevices.swift`, `App/TrinhChieu/Environment/DeviceWatcher.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Render/VideoAudioFade.swift` | `audio` |
| Wing (bàn trộn USB) mất kết nối, cắm lại không nhận | `App/TrinhChieu/Environment/DeviceWatcher.swift` (`AudioOutputGuard`), `Packages/TrinhChieuCore/Sources/CoreModel/Diagnostics/DeviceIncidentTracker.swift`; xem thêm `/usr/bin/log` của `coreaudiod` | `audio` |
| Thu sai kênh của Wing (chỉ được kênh 1) | `App/TrinhChieu/Environment/InputNodeFormat.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Audio/AudioFormatConverter.swift` | `audio`, `caption` |
| LED, màn nhắc không lên, lên sai màn, cắm lại không về | `App/TrinhChieu/Outputs/OutputPlanner.swift`, `App/TrinhChieu/Outputs/OutputRouter.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/OutputWindow.swift` | `output` |
| Bố cục LED (Cảnh đầu ra) sai vùng, sai lớp, phần khuất dưới LED | `Packages/TrinhChieuCore/Sources/CoreModel/Document/OutputLook.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/ViewingArea.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+Layers.swift`, `App/TrinhChieu/Outputs/OutputLookEditorWindow.swift` | `show`, `output` |
| Trình soạn cảnh: không thêm được vùng ảnh, mảng màu, nguồn vào; bộ lọc, cắt, làm mờ, chép dán bộ lọc sai | `App/TrinhChieu/Outputs/OutputLookEditorWindow.swift`, `App/TrinhChieu/Outputs/LookEffectsPanel.swift`, `App/TrinhChieu/Outputs/LookLayerViews.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Editing/LookEditing.swift` | `output` |
| Màn nhắc thiếu lớp phủ, đồng hồ, lời nhắn, khối bật tắt sai | `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+Layers.swift`, `App/TrinhChieu/Live/StageCommands.swift`, `App/TrinhChieu/Settings/StageSettingsTab.swift`, `App/TrinhChieu/Settings/OutputLookQuickEditor.swift` | `show` |
| Bản xem trước khác đầu ra thật | `App/TrinhChieu/Views/OutputPreview.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/RenderEngine.swift` (`overlayHosts(for:)`) | `render` |
| Cửa sổ phát (gửi Zoom bằng chia sẻ cửa sổ) đen, chậm | `Packages/TrinhChieuMedia/Sources/RenderEngine/BroadcastWindow.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Render/BroadcastPacing.swift`, `App/TrinhChieu/Outputs/BroadcastStatus.swift` | `output` |
| Máy nặng, hình hay Zoom giật khi đang họp; ảnh thu nhỏ, chỉ mục chạy chậm lúc họp | `App/TrinhChieu/Environment/MeetingLoadProbe.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/MeetingLoad.swift` | `diag.MeetingLoad` |
| Camera ảo không hiện trong Zoom, hiện "chưa phát hình" | `App/TrinhChieu/Outputs/VirtualCameraController.swift`, `App/TrinhChieu/Outputs/VirtualCameraSink.swift`, `Extensions/VirtualCamera/CameraProvider.swift` | `output`; tiện ích: `app.trinhchieu.TrinhChieu.Camera` |
| Cầu nối Zoom không mở, "Cầu nối cần cập nhật", thiếu thành phần | `App/TrinhChieu/Zoom/ZoomBridgeClient.swift`, `App/TrinhChieu/Zoom/ZoomBridgeKitInstaller.swift`, `Extensions/ZoomBridge/Shared/KitLoader.swift`, `Extensions/ZoomBridge/Shared/ZoomBridgeKitVersion.swift` | `zoom`; Kit: `app.trinhchieu.ZoomBridgeHost` |
| Không vào được phòng Zoom, đăng nhập, ZAK | `App/TrinhChieu/Zoom/ZoomMeetingController.swift`, `App/TrinhChieu/Zoom/ZoomAccount.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomOAuth.swift`, `App/TrinhChieu/Zoom/ZoomJWT.swift` | `zoom` |
| Sân khấu Zoom thiếu hình người dự, sai thứ tự | `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSubscriptionPlanner.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomStreamBudget.swift`, `App/TrinhChieu/Zoom/ZoomFeedHub.swift`, `Extensions/ZoomBridge/Kit/ZBStream.m` | `zoom` |
| Sân khấu Zoom sai bố cục, thiếu tên, chuyển cảnh lạ | `Packages/TrinhChieuCore/Sources/CoreModel/Stage/StageLayoutSolver.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Stage/StageTransition.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/StageRenderer.swift`, `App/TrinhChieu/Live/StageBoard.swift` | `zoom`, `render` |
| Hình gửi Zoom không có camera, dải chữ sai cỡ (bố cục "Camera, chữ dải dưới") | `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+Camera.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Document/OutputLook.swift` | `show` |
| Ghi hình không bắt đầu, tệp hỏng, hết chỗ, đổi sang ổ dự phòng, tên tệp lạ | `Packages/TrinhChieuCore/Sources/CoreModel/Recording/RecordingMachine.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Recording/RecordingSpaceGuard.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Recording/RecordingFileNamer.swift`; tệp ghi trên Mac: `Packages/TrinhChieuMedia/Sources/Recording/MovieRecorder.swift`, `App/TrinhChieu/Outputs/RecordingController.swift` | `rec` |
| Nút Ghi, bảng chi tiết, dải báo bản ghi dở, Cài đặt › Ghi hình | `App/TrinhChieu/Views/RecordButton.swift`, `App/TrinhChieu/Views/RecordingPanel.swift`, `App/TrinhChieu/Settings/RecordingSettingsTab.swift`, `App/TrinhChieu/Status/RecordingRecoveryStrip.swift` | `rec` |
| Bản ghi không có tiếng, tiếng lệch hình, tiếng bị ngắt | `App/TrinhChieu/Outputs/RecordingAudioCapture.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Recording/RecordingAudioTimeline.swift` | `rec` |
| Xem lại Nhật ký buổi nhóm: đoạn, thời lượng, bài hát đã dùng (CSV), mốc chương sai; danh sách buổi cũ thiếu hay báo hỏng | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ServiceLogReport.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+ServiceLogHistory.swift` | `lib` |
| Dọn media: media còn dùng mà bị liệt kê là không dùng (hay ngược lại), dọn bị chặn, hoàn tác không về đủ tệp, thùng rác media không tự xoá | `Packages/TrinhChieuCore/Sources/LibraryStore/Maintenance/MediaUsage.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/Maintenance/LibraryStore+MediaTrash.swift` | `lib` |
| Bản sao lưu chương trình (tự xuất gói): không chạy đúng lịch, chạy hai lần, tên tệp lạ, xoá nhầm bản cũ, tệp `.partial` còn sót | `Packages/TrinhChieuCore/Sources/LibraryStore/Maintenance/BundleBackupPolicy.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/Maintenance/LibraryStore+BundleBackup.swift` | `lib` |
| Xử lý xung đột (tệp `.conflict-`): so sai đoạn, gộp mất đoạn hay trùng mã trang, thứ tự hát trỏ đoạn không còn, áp dụng không dọn cảnh báo | `Packages/TrinhChieuCore/Sources/CoreModel/Editing/PresentationDiff.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+Conflicts.swift` | `lib` |
| Xuất tờ lời, tờ chương trình (văn bản, Markdown, HTML in): thiếu đoạn, lặp sai khi gộp điệp khúc, lời song ngữ lệch cột, tên tệp xuất lỗi ổ FAT | `Packages/TrinhChieuCore/Sources/Importers/Export/Sheets.swift`, `Packages/TrinhChieuCore/Sources/Importers/Export/SheetRenderer.swift`, `Packages/TrinhChieuCore/Sources/Importers/Export/ExportFileNamer.swift` | `import` |
| Tìm theo nghĩa, nhóm "Gần nghĩa" của Tìm mọi thứ: thiếu bài liên quan, ra bài không liên quan, "an" khớp "anh", lỗi cú pháp FTS5 | `Packages/TrinhChieuCore/Sources/LibraryIndex/Semantic/TopicLexicon.swift`, `Packages/TrinhChieuCore/Sources/LibraryIndex/Resources/topics.json`, `Packages/TrinhChieuCore/Sources/LibraryIndex/Semantic/LibraryIndex+SearchAny.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+RelatedSearch.swift` | `lib` |
| Nhịp trang (tự chuyển trang theo bản nhạc đã ghi): mốc lệch, điệp khúc lặp nhầm lần, tệp `timings/` không nạp, gói mang đi mất nhịp | `Packages/TrinhChieuCore/Sources/CoreModel/Show/PageTiming.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+PageTiming.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+Bundle.swift` | `show`, `lib` |
| Phát nhạc mà trang không tự chuyển theo nhịp, tự chuyển khi không nên, bấm tay không tạm dừng, "Theo lại nhịp" không về đúng trang, mở lại sau sự cố mất nhịp | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowController.swift` (mục "Nhịp trang", `tickPageTiming`, `reconcilePageTiming`), `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowSnapshot.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryContentProvider.swift` (`pageTimings(for:)`) | `show` |
| Dò theo lời hát: gợi ý sang trang sai lúc, không gợi ý, gợi ý trỏ trang lạ; `caption-replay --follow` chấm sai | `Packages/TrinhChieuCore/Sources/LiveCaption/Follow/LyricFollower.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Follow/LyricFollowEvaluation.swift`, `Packages/TrinhChieuCore/Sources/CaptionReplay/FollowCommand.swift` | `caption` |
| Gợi ý diễn ý (AI): hỏi model quá nhiều, thẻ sai địa chỉ, không ra thẻ khi Mục sư kể lại chuyện, khoá Anthropic bị từ chối | `Packages/TrinhChieuCore/Sources/LiveCaption/Suggestion/ParaphraseGate.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Suggestion/ScriptureHint.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Suggestion/ScriptureSuggester.swift` | `caption` |
| Bản chép buổi nhóm (lời và bản dịch có mốc giờ): tệp `.jsonl` đọc thiếu dòng, phụ đề `.srt`/`.vtt` lệch giờ, chồng nhau, vắt qua lúc Tạm dừng, văn bản song ngữ ghép sai câu | `Packages/TrinhChieuCore/Sources/LiveCaption/Transcript/TranscriptEntry.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Transcript/TranscriptExport.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Transcript/TranscriptRecorder.swift` | `caption` |
| Nhập tệp ChordPro (`.cho`, `.pro` dạng chữ) hay tệp lời SongSelect: sót hợp âm, sai đoạn, chân trang CCLI lẫn vào lời, tệp `.txt` thường bị nhận nhầm | `Packages/TrinhChieuCore/Sources/Importers/ChordPro.swift`, `Packages/TrinhChieuCore/Sources/Importers/SongSelectText.swift`, `Packages/TrinhChieuCore/Sources/Importers/DocumentImporter.swift` | `import` |
| Hình gửi lên Zoom (Gửi đi) sai, tiếng gửi Zoom | `App/TrinhChieu/Zoom/ZoomSendController.swift`, `App/TrinhChieu/Zoom/ZoomAudioCapture.swift` | `zoom` |
| Phòng Zoom mất tiếng giữa buổi (thu Wing vẫn có tiếng), cảnh báo "Tiếng gửi Zoom bị ngắt" | `Extensions/ZoomBridge/Kit/ZBEngine.m` (`checkMicHealth`, `roomSwitched`, `reattachMicAfter`), `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomAudioSendWatch.swift`, `App/TrinhChieu/Zoom/ZoomSendController.swift` (`watchAudio`); nhật ký Kit: dòng "đã gửi N gói tiếng 10 ms" mỗi phút, "đổi phòng (trạng thái N)" | `zoom` |
| Camera của hội trường, người dự "Oneway Studio Camera" hiện trên Sân khấu Zoom (Hệ thống thấy chính mình) | `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSendLineup.swift` (`ZoomOwnParticipants`), `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSubscriptionPlanner.swift` | `zoom` |
| Luồng gửi thứ hai, thứ ba không vào phòng, tên trong phòng sai | `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSendJoin.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSendLineup.swift` | `zoom` |
| Luồng gửi phụ giật, tự hạ khung hay tự tắt hình | `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSendGovernor.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Render/OutputPressure.swift` | `zoom` |
| Luồng gửi phụ mang hình nhận về từ Zoom, sai nguồn | `Packages/TrinhChieuCore/Sources/CoreModel/Zoom/ZoomSendScene.swift` | `zoom` |
| Người tách nền đứng trên nền đen (nền trang không được vẽ dưới camera) | `Packages/TrinhChieuCore/Sources/CoreModel/Editing/LookEditing.swift` (`isOpaque`), `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+Layers.swift` | `show` |
| Tách nền không lên dù đã chọn bố cục Người cạnh chữ | `Packages/TrinhChieuCore/Sources/CoreModel/Show/SceneResolver+Camera.swift` (`cameraLayer`), `Packages/TrinhChieuCore/Sources/CoreModel/Document/OutputLook.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Input/InputSource.swift` (`allowsCutout`) | `show` |
| Tách nền tự tắt hay hạ mức giữa buổi | `Packages/TrinhChieuCore/Sources/CoreModel/Input/CutoutGovernor.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Render/OutputPressure.swift` | `show` |
| Viền người tách nền rung, sai, người bị mất từng mảng, camera tách nền chậm hay giật | `Packages/TrinhChieuMedia/Sources/RenderEngine/PersonMatte.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/Shaders/Compose.metal` (`matte_fragment`), `Packages/TrinhChieuMedia/Sources/RenderEngine/LayerCompositor.swift` (`drawInput`) | `media.PersonMatte` |
| Tiếng Zoom ra hội trường | `App/TrinhChieu/Zoom/ZoomAudioOutput.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Stage/StageAudioPolicy.swift` | `zoom`, `audio` |
| Nguồn bắt cửa sổ (cửa sổ Zoom, trình duyệt) mất hình | `App/TrinhChieu/Inputs/CaptureSourcesController.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Input/WindowMatcher.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/WindowCaptureSource.swift` | `input` |
| Camera không lên hình, cắm lại không nhận, sai định dạng, "ứng dụng khác đang dùng camera" | `Packages/TrinhChieuMedia/Sources/RenderEngine/CameraCaptureSupervisor.swift`, `Packages/TrinhChieuMedia/Sources/RenderEngine/CameraCaptureSource.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Input/CameraMatcher.swift`, `App/TrinhChieu/Inputs/CaptureSourcesController.swift` | `input.Camera` |
| Phiên dịch không ra chữ, mất chữ, chậm | `App/TrinhChieu/Interpretation/InterpretationController.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/CaptionSession.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Audio/GeminiLiveTranscriber.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/ClaudeTranslator.swift`; bản chép lời: `TranscriptLog` | `caption` |
| Bản dịch sai thuật ngữ, sai giọng Tin Lành | `Packages/TrinhChieuCore/Sources/LiveCaption/TranslationPrompt.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Glossary.swift` | `caption` |
| Phụ đề trên LED sai vị trí, hiệu ứng, chồng chữ | `App/TrinhChieu/Interpretation/CaptionOverlay.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/CaptionComposer.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/Captions.swift` | `caption` |
| Phụ đề Zoom, trang phụ đề điện thoại | `Packages/TrinhChieuCore/Sources/LiveCaption/ZoomCaptionSender.swift`, `Packages/TrinhChieuCore/Sources/CaptionWeb/CaptionBroadcastHub.swift` | `caption` |
| Trang hội chúng (`/live/`) không cập nhật, hiện "Đang chờ nội dung", lộ chữ không nên lộ, 503 khi đông | `Packages/TrinhChieuCore/Sources/AudienceWeb/AudienceState.swift`, `Packages/TrinhChieuCore/Sources/AudienceWeb/AudienceHub.swift`, `Packages/TrinhChieuCore/Sources/AudienceWeb/AudienceRouter.swift` | `audience` |
| Nhóm "Gần nghĩa" trống, kho vectơ không dựng tiếp, tệp `.tcvec.bad`, tìm theo nghĩa chậm | `Packages/TrinhChieuCore/Sources/SemanticSearch/EmbeddingStore.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+SemanticSearch.swift`, `Packages/TrinhChieuCore/Sources/SemanticSearch/TextEmbedding.swift` | `lib` |
| Tự nhận người nói đổi sai người, không đổi, cụt âm đầu, phụ đề sai chiều sau khi trao mic | `Packages/TrinhChieuCore/Sources/LiveCaption/Speaker/SpeakerSwitchDetector.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Speaker/SpeakerAudioRouter.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/Speaker/SpeakerPolicy.swift` | `caption` |
| Nút MIDI hay OSC không chạy hành động, chạy hai lần, cần gạt nhảy trang liên tục, OSC bị bỏ | `Packages/TrinhChieuCore/Sources/ControlLink/MIDIParser.swift`, `Packages/TrinhChieuCore/Sources/ControlLink/OSCAddressMap.swift`, `Packages/TrinhChieuCore/Sources/ControlLink/OSCInboundPolicy.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Control/KeyBindingDefaults.swift` | `remote` |
| Kéo góc, che mép làm hình méo sai, về khung vuông, màn LED chậm đi | `Packages/TrinhChieuCore/Sources/CoreModel/Render/OutputWarp.swift` (lượt vẽ trên Mac ở N8.2) | `render` |
| Companion, Stream Deck hay kịch bản gọi `/api/v1/do` bị 401, 403, 429, sự kiện `show` không tới | `Packages/TrinhChieuCore/Sources/ControlWeb/ControlWebRouter.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteHub.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Control/ShowEvent.swift` | `remote` |
| Thao tác nhanh không bật máy chiếu, không gửi OSC tới bàn trộn, Kiểm tra báo thiết bị không có | `Packages/TrinhChieuCore/Sources/CoreModel/Control/ExternalDevice.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowController.swift`, `Packages/TrinhChieuCore/Sources/ControlLink/PJLinkCodec.swift` | `remote` |
| Remote web không ghép được, bị chặn, lệnh bị từ chối hay chạy hai lần | `Packages/TrinhChieuCore/Sources/ControlWeb/PairingRegistry.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/ControlWebRouter.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteCommandLedger.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/PeerPolicy.swift` | |
| Remote hiện sai trang, thiếu trạng thái | `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteStateMapper.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteStateBuilder.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteHub.swift`, `App/TrinhChieu/Web/RemoteBridge.swift` | `remote` |
| Điện thoại không mở được trang remote, cổng bận, mất kết nối khi đổi Wi-Fi, thiết bị đã ghép bị quên | `App/TrinhChieu/Web/LocalWebServer.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteConnection.swift`, `App/TrinhChieu/Web/RemoteDeviceStore.swift` | `remote` |
| Gán phím ở Cài đặt > Phím tắt không chạy, báo trùng sai, phím mất sau khi nhập `.tccfg` | `Packages/TrinhChieuCore/Sources/CoreModel/Control/KeyBindingEditor.swift`, `App/TrinhChieu/Settings/ShortcutsSettingsTab.swift`, `App/TrinhChieu/Live/LiveKeyMonitor.swift` | `settings`, `live` |
| Bảng lệnh, ô Bảng bấm nhanh, ô Cảnh hiện phím cũ sau khi đổi phím; menu "Gán phím tắt…" không mở đúng dòng | `Packages/TrinhChieuCore/Sources/LibraryStore/Palette/PaletteShortcuts.swift`, `App/TrinhChieu/Settings/ShortcutAssignment.swift`, `App/TrinhChieu/Settings/ShortcutsSettingsTab.swift` | `settings` |
| Thẻ Từ xa không hiện mã QR, mã ghép không đổi, gỡ thiết bị không mất quyền, chấm điện thoại trên thanh công cụ sai | `App/TrinhChieu/Settings/RemoteSettingsTab.swift`, `App/TrinhChieu/Web/RemoteBridge.swift`, `Packages/TrinhChieuCore/Sources/ControlWeb/PairingRegistry.swift` | `remote`, `settings` |
| Trang phụ đề trên điện thoại không mở, không có chữ, báo sai trạng thái (chưa bắt đầu, tạm dừng, đã kết thúc), mã QR sai địa chỉ | `App/TrinhChieu/Web/CaptionWebBridge.swift`, `App/TrinhChieu/Web/LocalWebHost.swift`, `Packages/TrinhChieuCore/Sources/CaptionWeb/CaptionWebService.swift`, `Packages/TrinhChieuCore/Sources/CaptionWeb/CaptionBroadcastHub.swift` | `caption`, `remote` |
| Thẻ mã QR không lên Lớp phủ hay lên sai chỗ | `App/TrinhChieu/Web/CaptionWebBridge.swift` (`QRCardImage`, `setCardVisible`) | `caption` |
| Nút CC của Zoom không hiện phụ đề, CC Zoom báo dừng | `App/TrinhChieu/Interpretation/ZoomCaptionBridge.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/ZoomCaptionSender.swift`, `Packages/TrinhChieuCore/Sources/LiveCaption/ZoomCaptionEndpoint.swift` | `caption` |
| Lệnh remote chạy sai việc, phím và remote khác nhau | `App/TrinhChieu/Environment/AppEnvironment+ControlActions.swift`, `App/TrinhChieu/Live/LiveKeyMonitor.swift` | `remote`, `live` |
| Trang web nội bộ trả 400, 413, 431; SSE mất sự kiện khi nối lại | `Packages/TrinhChieuCore/Sources/LocalWeb/HTTPRequestParser.swift`, `Packages/TrinhChieuCore/Sources/LocalWeb/SSEFanout.swift` | |
| Máy con không đổi cảnh, giữ hình cũ, báo khác phiên bản; thiếu ảnh nền hay video | `Packages/TrinhChieuCore/Sources/NodeSync/NodeSceneGate.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeProtocol.swift` | `node` (từ TM.5) |
| Video hay "Đổi đồng khung" trên máy con lệch máy chủ, độ lệch đồng hồ nhảy | `Packages/TrinhChieuCore/Sources/NodeSync/ClockEstimator.swift` | `node` (từ TM.5) |
| Bật "Đổi đồng khung" mà hai màn vẫn lệch, màn LED máy chủ chậm (khi tắt hay không có máy con vẫn chậm), trang cũ hiện sau trang mới, máy con kẹt trang trước | `Packages/TrinhChieuCore/Sources/NodeSync/NodeFrameSync.swift`, `App/TrinhChieu/Environment/CoreBridges.swift` (`AppSceneSink.outputDelay`), `App/TrinhChieu/Nodes/NodeBridge.swift` (`outputApplyAt`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeClient.swift` (hẹn giờ `.apply`); dựng lại bằng `node-replay` bước `frame-sync` | `node` |
| Máy con nhận sự kiện cụt, mất sự kiện hay nối lại chậm, chấm máy con sai màu | `Packages/TrinhChieuCore/Sources/LocalWeb/SSEParser.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeReconnectPolicy.swift` | `node` (từ TM.5) |
| Máy con không ghép được, mã 6 số bị từ chối, yêu cầu hết hạn; máy con bị 401, 403, 429 | `Packages/TrinhChieuCore/Sources/NodeSync/NodeRegistry.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeRouter.swift`, `docs/giao-thuc-may-con.md` | `node` (từ TM.5) |
| Máy con được gán vai mà không nhận cảnh, nhận cảnh của đích khác, chấm trạng thái hay cảnh báo máy con sai | `Packages/TrinhChieuCore/Sources/NodeSync/NodeHub.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeStatus.swift` | `node` (từ TM.5) |
| Máy con không chép media, chép mãi không xong, đầy ổ | `Packages/TrinhChieuCore/Sources/NodeSync/MediaSyncPlanner.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/MediaManifest.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeHub.swift` (`setManifest`) | `node` (từ TM.5) |
| Máy con phát tệp hỏng hoặc không nối tiếp khi đứt mạng | `Packages/TrinhChieuCore/Sources/NodeSync/NodeMediaStore.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeMediaResponse.swift`, `Packages/TrinhChieuCore/Sources/LocalWeb/HTTPRange.swift` | `node` (từ TM.5) |
| Máy con kẹt ở Đang nối, nối lại mãi, tự về màn ghép | `Packages/TrinhChieuCore/Sources/NodeSync/NodeClient.swift` (`401`, `revoked`, im lặng 35 giây, nhịp nối lại), `Packages/TrinhChieuCore/Sources/NodeSync/NodeReconnectPolicy.swift`, `docs/giao-thuc-may-con.md` mục "Hành vi phía máy con" | `node` (từ TM.5) |
| Cần dựng lại một sự cố máy con trên máy phát triển | `node-replay` (`Packages/TrinhChieuCore/Sources/NodeReplay/`): viết kịch bản JSONL theo `Packages/TrinhChieuCore/Sources/NodeSync/NodeSimulationScript.swift`, mẫu ở `Packages/TrinhChieuCore/Tests/NodeSyncTests/Fixtures/kich-ban-mau.jsonl` | |
| Máy con không thấy máy chủ, bật Máy con mà không mở được `/node/`, remote hỏng khi bật máy con | `App/TrinhChieu/Web/LocalWebHost.swift`, `App/TrinhChieu/Web/LocalWebServer.swift` (`setRoutes`, `advertise`), `App/TrinhChieu/Nodes/NodeBridge.swift` (`start`, `takeover`, `advertisement`), `Packages/TrinhChieuCore/Sources/ControlWeb/RemoteConnection.swift` (`Takeover`) | `node`, `remote` |
| Máy con tải media lỗi, `503 busy` hay `503 stale` mãi, chép làm giật khi LIVE | `Packages/TrinhChieuCore/Sources/NodeSync/NodeConnection.swift` (`serveMedia`, `NodeMediaThrottle`), `App/TrinhChieu/Nodes/NodeBridge.swift` (`refreshManifest`) | `node` |
| Cài đặt › Máy con hiện sai, ô mã 6 số không ghép, cảnh báo máy con báo sai hay báo ngay lúc mở ứng dụng, máy con đã ghép bị quên | `App/TrinhChieu/Nodes/NodesSettingsTab.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeHostText.swift` (`NodeRow`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeHostPolicy.swift` (`NodeWarningGate`), `App/TrinhChieu/Nodes/NodeKeychainStore.swift` | `node`, `settings` |
| Máy con không hiện mã ghép, không tìm thấy máy chủ, hiện mã mãi dù đã ghép, mã thiết bị mất sau khi mở lại | `App/TrinhChieu/NodeMode/NodeSession.swift` (`browse`, `manualEndpoint`, `useManual`; địa chỉ tay `NodeModeSettings.masterAddress`, khoá cũ `TCNodeMasterAddress`), ô "Nhập địa chỉ máy chủ…" ở `App/TrinhChieu/NodeMode/NodeModeWindow.swift` (`manualSection`) và `NodeModeController.connectManually` (thử bằng `NodeManualAddress.probe`, chỉ `410` là máy chủ), `App/TrinhChieu/NodeMode/NodeMasterBrowser.swift`, `App/TrinhChieu/NodeMode/NodeCredentialStore.swift`, `Packages/TrinhChieuCore/Sources/NodeSync/NodeModeText.swift` (`NodeScreenPlan`) | `node` (từ TM.6) |
| Máy con đen hay không lên hình dù đã gán vai, vẽ sai màn, màn ghép phủ cửa sổ máy con, mất máy chủ thì màn tắt | `App/TrinhChieu/NodeMode/NodeModeController.swift` (`present`, `refreshScreens`), `App/TrinhChieu/NodeMode/NodeScreenCards.swift`, `App/TrinhChieu/Outputs/OutputRouter.swift` | `node`, `output` (từ TM.6) |
| Máy con không chép media, chép lại từ đầu mãi, ảnh video trên máy con trống | `Packages/TrinhChieuCore/Sources/NodeSync/NodeMediaSync.swift` (`NodeMediaSyncer`, `NodeMediaSyncRules`), `App/TrinhChieu/NodeMode/NodeHTTP.swift` (`NodeHTTPMediaTransport`), `App/TrinhChieu/NodeMode/NodeMediaLocator.swift` | `node` (từ TM.6) |
| Mở ứng dụng không hỏi chế độ, kẹt ở Chế độ máy con, đổi chế độ không mở lại, tự mở khi đăng nhập không ăn | `App/TrinhChieu/TrinhChieuApp.swift` (`AppLaunch`), `App/TrinhChieu/Environment/AppSettings.swift` (`appMode`, `appModeChosen`), `App/TrinhChieu/NodeMode/NodeModeController.swift` (`switchToFullMode`, `setLaunchAtLogin`) | `node`, `app` (từ TM.6) |
| Video trên máy con lệch máy chủ, giật hay tua liên tục, chạy nhanh chậm thấy rõ | `Packages/TrinhChieuCore/Sources/NodeSync/VideoSync.swift` (`VideoSyncController`, `VideoSyncTarget`, ngưỡng ở `VideoSyncSettings`), `App/TrinhChieu/NodeMode/NodeModeController.swift` (`stepVideoSync`, nhật ký "Video lệch máy chủ"), mốc của máy chủ ở `App/TrinhChieu/Nodes/NodeBridge.swift` (`tick`, `NodeVideoClock.anchors`), `Packages/TrinhChieuMedia/Sources/RenderEngine/VideoPlayerPool.swift` (`setSyncRate`, `syncSeek`) | `node` (từ TM.7) |
| Máy con không có tiếng hay có tiếng khi không muốn, máy chủ thoát mà máy con không về đen (hoặc về đen khi không muốn) | `App/TrinhChieu/NodeMode/NodeModeController.swift` (`applyOptions`, `masterSaidBye`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeControl.swift` (`NodeOptions`), `App/TrinhChieu/Nodes/NodeBridge.swift` (`setNodeAudio`, `setBlackOnExit`), `NodeHub.setOptions` | `node` (từ TM.7) |
| Ảnh thử không hiện, không tắt hay hiện sai màn của máy con | `App/TrinhChieu/Nodes/NodeBridge.swift` (`toggleTestPattern`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeHostPolicy.swift` (`NodeTestPatternSchedule`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeModeText.swift` (`NodeTestPatternState`), `App/TrinhChieu/NodeMode/NodeScreenCards.swift` (`NodeTestPatternWindows`) | `node` (từ TM.7) |
| Máy con treo hay tốn bộ nhớ khi luồng sự kiện dồn, video hỏng trên máy con nạp lại mãi, "Tệp hỏng" ở dòng Media | `App/TrinhChieu/NodeMode/NodeHTTP.swift` (trần 16 MB, `NodeStreamOverflow`), `App/TrinhChieu/NodeMode/NodeModeController.swift` (`quarantineFailed`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeMediaSync.swift` (`quarantine`) | `node` (từ TM.7) |
| Màn máy con có Cảnh riêng chiếu sai Cảnh / vẫn theo máy chủ, màn có Cảnh riêng đen hay không đổi, phụ đề kính mờ sai chỗ trên màn đó, gán Cảnh riêng thứ năm bị từ chối | `Packages/TrinhChieuCore/Sources/NodeSync/NodeLookScenes.swift` (dựng cảnh kênh riêng, `missingLook`, `captionPlacement`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeHub.swift` (`publish(lookScenes:)`, `privateChannels`, `admits`, máy con hiểu kênh riêng theo tiêu đề `X-Node-Channels`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeProtocol.swift` (`NodeChannel`, `NodeAssignment.looks`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeSceneGate.swift` (cổng theo kênh), `NodeClient.acceptsLooks`; kịch bản `Packages/TrinhChieuCore/Tests/NodeSyncTests/Fixtures/kich-ban-kenh-rieng.jsonl` | `node` (từ TM.8) |
| Ô "Cảnh đầu ra" ở Cài đặt › Máy con sai danh sách, ảnh nhỏ của màn máy con trống hay không đổi, "Đang dùng n / 4 Cảnh riêng" sai; cửa sổ máy con không hiện "Cảnh: …"; màn có Cảnh riêng trên máy con vẽ vào màn khác | Máy chủ: `App/TrinhChieu/Nodes/NodeBridge.swift` (`renderLooks`, `setLook`, `refreshThumbnails`, `refreshLookNames`), `App/TrinhChieu/Nodes/NodesSettingsTab.swift` (`displayRow`, `lookPicker`, `lookMenu`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeHostText.swift` (`lookLabel`, `lookUsage`, `NodeRow.Display.look`); máy con: `App/TrinhChieu/NodeMode/NodeModeController.swift` (`updateChannelRoles`, `renderRole`, `present`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeModeText.swift` (`NodeChannelRoles`), tên Cảnh ở `NodeAssignment.lookNames` và `NodeHub.setLookNames` | `node` (từ TM.8 PR 2) |
| Máy con đã rời mà máy chủ vẫn báo mất liên lạc; menu chế độ đầy đủ hiện ở Chế độ máy con | `Packages/TrinhChieuCore/Sources/NodeSync/NodeRouter.swift` (`POST /node/leave`), `App/TrinhChieu/NodeMode/NodeModeController.swift` (`leaveMaster`), `App/TrinhChieu/TrinhChieuApp.swift` (`FullModeCommands`) | `node`, `app` (từ TM.7) |
| Máy con thiếu phụ đề hai chiều (kính mờ) dù màn LED có; phụ đề đứng mãi sau khi mất máy chủ; phụ đề hiện ở màn không phải Đầu ra chính | `App/TrinhChieu/NodeMode/NodeModeController.swift` (`receiveCaptions`, `drawCaptions`, `checkCaptionExpiry`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeCaptions.swift` (`NodeCaptions`, `NodeCaptionExpiry`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeHub.swift` (`setCaptions`), phía máy chủ `App/TrinhChieu/Interpretation/InterpretationController.swift` (`refreshOverlay`, `clearOverlay`) và `App/TrinhChieu/Nodes/NodeBridge.swift` (`publishCaptions`) | `node` (từ TM.10) |
| Máy con không có hình Zoom, camera (ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ trống trên máy con dù máy chủ có); cảnh báo "thiếu nguồn" trên máy chủ dù máy con đã có hình | Máy chủ: `App/TrinhChieu/Nodes/NodeBridge.swift` (`updateRelay`, công tắc "Zoom và camera trên máy con" = `NodeHostSettings.relayInputs`, dòng "Nguồn vào" của từng máy con qua `relayParts`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeInputs.swift` (`NodeInputPlanner`, tối đa 4 nguồn), `Packages/TrinhChieuCore/Sources/NodeSync/NodeInputFanout.swift` (404 `not-relayed`, 503 `busy`), `App/TrinhChieu/Nodes/NodeInputEncoder.swift` (nén phần cứng lỗi); máy con: `App/TrinhChieu/NodeMode/NodeInputReceiver.swift` (`NodeInputReceiver.refresh`, `NodeInputLink`), `Packages/TrinhChieuCore/Sources/NodeSync/NodeSceneGate.swift` (`sceneInputs`, `setReceivingInputs`) | `node` (từ TM.9) |
| Hình Zoom trên máy con giật, vỡ, xanh lá, đứng hình, trễ nhiều; máy chủ nóng hay rớt khung khi chuyển tiếp | `App/TrinhChieu/Nodes/NodeInputRelay.swift` (`tick`, nhịp 30 hay 15 khung/giây), `App/TrinhChieu/Nodes/NodeInputEncoder.swift` (khoá mỗi 2 giây, bit rate), `Packages/TrinhChieuCore/Sources/NodeSync/NodeInputFanout.swift` (`NodeInputBacklog`: bỏ tới khung khoá khi dồn quá 1 giây hay 2 MB), `Packages/TrinhChieuCore/Sources/NodeSync/NodeInputRecord.swift` (định dạng bản ghi), `App/TrinhChieu/NodeMode/NodeInputReceiver.swift` (`NodeInputDecoder`, `NodeInputStreamHealth`), `NodeInputRateGovernor` trong `NodeInputs.swift` | `node` (từ TM.9) |
| Camera cắm ở máy con không lên hình ở máy chủ (không có trong hộp "Thêm camera", ô camera máy con trống hay đứng khung cuối, đèn camera máy con không tắt khi thôi dùng) | Lõi: `Packages/TrinhChieuCore/Sources/NodeSync/NodeUplink.swift` (`NodeUplinkPlanner`: tối đa 2 camera, lý do giữ lại `NodeUplinkHoldReason`; `NodeUplinkSenderState` phía máy con; `NodeUplinkReceiverState` đóng khi hỏng hay im 10 giây; `cameras`, `cameraShare` trong báo cáo), `Packages/TrinhChieuCore/Sources/NodeSync/NodeUplinkIntake.swift` (`404`/`409`/`503` của `POST /node/uplink/<id>`, kết nối im quá 3 giây bị thay), `Packages/TrinhChieuCore/Sources/NodeSync/NodeRouter.swift` (`.uplink`, `not-requested`), `NodeClient.swift` (`uplinks` rỗng khi mất máy chủ quá 10 giây); tái hiện bằng `node-replay` với `kich-ban-camera-may-con.jsonl`. Tầng ứng dụng (mở camera, nén, giải nén) theo TM.12 PR 2 | `node` (từ TM.12) |
| Gợi ý câu Kinh Thánh khi giảng | `Packages/TrinhChieuCore/Sources/LiveCaption/Suggestion/ScriptureSuggester.swift`, `App/TrinhChieu/Interpretation/ScriptureSuggestionCoordinator.swift` | `caption` |
| Tìm Kinh Thánh sai câu, sai sách, chia trang | `Packages/TrinhChieuCore/Sources/Scripture/ReferenceParser.swift`, `Packages/TrinhChieuCore/Sources/Scripture/ScriptureSlideBuilder.swift`, `App/TrinhChieu/Live/ScripturePanel.swift` | `scripture` |
| Thư viện không mở, mất bài, xung đột tệp | `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryLoader.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/LibraryStore+Watching.swift`, `App/TrinhChieu/Environment/FSEventsWatcher.swift` | `lib` |
| Tìm mọi thứ (`⌘F`) thiếu kết quả, sai nhóm | `Packages/TrinhChieuCore/Sources/LibraryStore/Search/EverythingSearch.swift`, `App/TrinhChieu/Live/EverythingResults.swift`, `App/TrinhChieu/Live/EverythingSearchCommands.swift` | `lib`, `live` |
| Tìm kiếm không ra | `Packages/TrinhChieuCore/Sources/LibraryIndex/LibraryIndex.swift`, `Packages/TrinhChieuCore/Sources/VietText/VietText.swift` | `lib` |
| Tệp cũ mở lỗi sau khi nâng cấp | `Packages/TrinhChieuCore/Sources/CoreModel/Document/Migration.swift`, `docs/dinh-dang-tep.md` | `doc` |
| Sửa bài đang chiếu, bản nháp, Khoá khi đang nhóm | `Packages/TrinhChieuCore/Sources/CoreModel/Editing/DraftPolicy.swift`, `Packages/TrinhChieuCore/Sources/LibraryStore/DraftStore.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Editing/EditGuard.swift` | `editor`, `lib` |
| Trình soạn: khung vẽ, hút, đoạn, thứ tự hát | `App/TrinhChieu/Editor/CanvasView.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Editing/CanvasEditing.swift`, `App/TrinhChieu/Editor/SectionList.swift`, `App/TrinhChieu/Editor/ArrangementBar.swift` | `editor` |
| Hành động theo trang, Thao tác nhanh | `Packages/TrinhChieuCore/Sources/CoreModel/Document/SlideAction.swift`, `App/TrinhChieu/Editor/SlideActionsInspector.swift`, `App/TrinhChieu/Live/MacroCommands.swift` | `show`, `editor` |
| Chương trình buổi nhóm, giờ dự kiến, chương trình mẫu | `Packages/TrinhChieuCore/Sources/CoreModel/Document/ServicePlan.swift`, `App/TrinhChieu/Live/PlanPanel.swift`, `App/TrinhChieu/Live/PlanSchedule.swift` | `live` |
| Đồng hồ, đếm ngược, thẻ chữ động | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowTimers.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/DynamicText.swift`, `App/TrinhChieu/Live/TimersPanel.swift` | `show` |
| Đếm ngược trên LED không hiện, sai chỗ, không chuyển động, không tự ẩn khi hết giờ | `Packages/TrinhChieuCore/Sources/CoreModel/Show/LedCountdown.swift` (bố trí, kiểu), `ShowController.swift` (`setLedCountdown`, `handleLedCountdownEnd`), `SceneResolver.swift` (`addLedCountdown`); chuyển động: `Render/LayerMotionPose.swift` (dáng, đường cong), `RenderEngine/LayerSlot.swift` (`Plan.motion`), `LayerCompositor.swift` (`drawPosed`); nút Lên LED, bảng Kiểu: `App/TrinhChieu/Live/TimersPanel.swift`, `CountdownStylePanel.swift`, `LedCountdownCommands.swift` (`⌃⌘D`, kiểu lưu ở `AppSettings.countdown`, `CountdownStyleLibrary`) | `show` |
| Đếm ngược LED theo trang, mục, Vòng trước giờ nhóm, remote, Bảng bấm nhanh không lên hay không gỡ | `Packages/TrinhChieuCore/Sources/CoreModel/Document/SlideAction.swift` (`setLedCountdown`), `Show/ItemRestore.swift` (`.ledCountdown`, trả lại khi rời mục), `Editing/PreServiceLoop.swift` (`LedCountdown`), `Show/QuickBoardResolver.swift` (`.ledCountdown`), `ControlWeb/RemoteStateMapper.swift` (`ledCountdown`), `ControlWeb/Resources/remote/app.js` (ngăn Lớp); menu: `App/TrinhChieu/Editor/SlideActionsInspector.swift` | `show` |
| Nhập PPTX, kéo thả loạt ảnh thành trang | `Packages/TrinhChieuCore/Sources/Importers/PPTX/PPTXReader.swift`, `Packages/TrinhChieuMedia/Sources/MediaImport/PPTXConverter.swift`, `Packages/TrinhChieuCore/Sources/Importers/ImageBatch.swift`, `App/TrinhChieu/Editor/SlideImport.swift` | `import`, `media` |
| Nhập ProPresenter 6 (`.pro6`) sai đoạn, mất chữ, chữ RTF lẫn mã định dạng | `Packages/TrinhChieuCore/Sources/Importers/ProPresenter/ProPresenter6Importer.swift`, `Packages/TrinhChieuCore/Sources/Importers/RTFPlainText.swift` | `import` |
| Hành động của mục (vào mục đổi Cảnh, nền, nhạc; rời mục trả lại) | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ItemRestore.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Editing/ItemActionsEditing.swift`, `App/TrinhChieu/Live/ItemActionsSheet.swift` | `show`, `live` |
| Mở app mà LED không lên (nút LIVE tắt) | `App/TrinhChieu/Outputs/MainOutputLive.swift`, `App/TrinhChieu/Outputs/OutputRouter.swift` | `output` |
| Nhập lời bài hát, PDF, ảnh | `Packages/TrinhChieuCore/Sources/Importers/PlainLyricsImporter.swift`, `Packages/TrinhChieuMedia/Sources/MediaImport/PDFImporter.swift`, `App/TrinhChieu/Live/MediaLibraryImport.swift` | `import`, `media` |
| Trợ lý soạn chia trang sai, AI song ngữ | `Packages/TrinhChieuCore/Sources/ComposeAssistant/LyricsComposer.swift`, `Packages/TrinhChieuCore/Sources/ComposeAssistant/BilingualArranger.swift`, `App/TrinhChieu/ComposeAssistant/ComposeAssistantModel.swift` | `compose` |
| Kiểm tra trước buổi nhóm báo sai | `Packages/TrinhChieuCore/Sources/CoreModel/Preflight/PreflightChecks.swift`, `App/TrinhChieu/Preflight/PreflightController.swift` | `app` |
| Kiểm tra báo chữ tràn ô sai trang, hoặc báo màn dưới 50 Hz, lệch tỉ lệ, ứng dụng chiếm CPU sai | `Packages/TrinhChieuCore/Sources/CoreModel/Preflight/PreflightTextFit.swift` (gom ô chữ), `PreflightMachine.swift` (`outputModeFindings`), `App/TrinhChieu/Preflight/ProcessLoadSampler.swift`, đo chữ `TextRenderer.overflows` | `app` |
| Thanh cảnh báo làm nhảy giao diện, cảnh báo sai | `App/TrinhChieu/Status/WarningCenter.swift`, `App/TrinhChieu/Views/WarningBanner.swift` | `app` |
| Cài đặt không lưu, xuất nhập `.tccfg` | `App/TrinhChieu/Environment/AppSettings.swift`, `Packages/TrinhChieuCore/Sources/SettingsTransfer/SettingsArchive.swift` | `settings` |
| Bảng Giới thiệu thiếu logo hay dòng "Sản phẩm của Mục vụ truyền thông Cơ Đốc Oneway" | `App/TrinhChieu/AboutCommands.swift` (`AboutPanel.credits`), ảnh `OnewayLogo` trong `App/TrinhChieu/Assets.xcassets` | `app` |
| Tự cập nhật không chạy, quay về bản trước | `App/TrinhChieu/Updates/AppUpdater.swift`, `App/TrinhChieu/Updates/UpdateGate.swift`, `docs/phat-hanh.md` | `update` |

Không có dòng nào khớp: tìm tên kiểu hay chữ trên giao diện trong các `CLAUDE.md` (mục 2), rồi Graphify (`graphify_find`, `graphify_callers`) nếu repo đã lập chỉ mục. Sửa xong một lỗi mới thì **thêm dòng vào bảng này** trong cùng PR.

## 2. Module

Mỗi module có `CLAUDE.md` riêng: việc, kiểu chính, tệp nguy hiểm, test, mã nhật ký, bảng mọi tệp. Claude Code tự nạp tệp này khi mở mã trong thư mục.

| Module | Việc | Nhật ký |
| --- | --- | --- |
| `Packages/TrinhChieuCore/Sources/CoreModel/` | Mô hình, lệnh, trạng thái, giải cảnh, Sân khấu và Zoom thuần, chẩn đoán thuần | `show`, `doc`, `diag` |
| `Packages/TrinhChieuCore/Sources/LibraryStore/` | Đọc ghi thư viện, bản nháp, sổ khôi phục, nhật ký sự cố | `lib` |
| `Packages/TrinhChieuCore/Sources/LibraryIndex/` | Tìm kiếm FTS5 | `lib` |
| `Packages/TrinhChieuCore/Sources/Scripture/` | Kinh Thánh | `scripture` |
| `Packages/TrinhChieuCore/Sources/Importers/` | Nhập lời bài hát, bản dịch Kinh Thánh | `import` |
| `Packages/TrinhChieuCore/Sources/LiveCaption/` | Phiên dịch, phụ đề, gợi ý câu | `caption` |
| `Packages/TrinhChieuCore/Sources/LocalWeb/` | Máy chủ web nội bộ, phần thuần: bộ đọc HTTP, SSE chung, mã QR | |
| `Packages/TrinhChieuCore/Sources/CaptionWeb/` | Trang phụ đề điện thoại | `caption` |
| `Packages/TrinhChieuCore/Sources/AudienceWeb/` | Trang hội chúng | `audience` |
| `Packages/TrinhChieuCore/Sources/SemanticSearch/` | Tìm theo nghĩa (kho vectơ) | `lib` |
| `Packages/TrinhChieuCore/Sources/ControlWeb/` | Điều khiển từ xa: ghép thiết bị, quyền, bảng đường, trạng thái đẩy về | |
| `Packages/TrinhChieuCore/Sources/ControlLink/` | Nút MIDI, OSC vào (N11): tách tin MIDI, mã OSC, bảng địa chỉ `/trinhchieu/…`, luật nhận | |
| `Packages/TrinhChieuCore/Sources/NodeSync/` | Máy con trình chiếu đồng bộ, phần thuần: giao thức, đồng hồ, cổng nhận cảnh, nối lại, máy trạng thái phía máy con `NodeClient` và mô phỏng `NodeSimulation`; phía máy chủ: ghép, phát cảnh, tình trạng, bảng đường `/node/`; media: Danh sách cần có, kế hoạch tải, bộ đệm trên đĩa của máy con | `node` (từ TM.5) |
| `Packages/TrinhChieuCore/Sources/ComposeAssistant/` | Trợ lý soạn | `compose` |
| `Packages/TrinhChieuCore/Sources/SettingsTransfer/` | Xuất nhập cấu hình | `settings` |
| `Packages/TrinhChieuCore/Sources/CurtainKit/` | Màn chắn: giữ khung cuối khi Hệ thống sập | `output` |
| `Packages/TrinhChieuCore/Sources/Lighting/` | Điều khiển đèn: loại đèn, Giàn đèn, Cảnh đèn, phát cảnh, sổ, định dạng `lighting/` | `light` |
| `Packages/TrinhChieuCore/Sources/LightingIO/` | Đường xuất DMX: gói sACN, Art-Net, ENTTEC Pro, UDP, cổng nối tiếp, đường gửi, vòng gửi 40 Hz | `light` |
| `Packages/TrinhChieuCore/Sources/DMXProbe/` | Công cụ `dmx-probe` | |
| `Packages/TrinhChieuCore/Sources/CCurtainShm/` | Ba hàm C bọc `shm_open` cho Màn chắn | `output` |
| `Packages/TrinhChieuCore/Sources/VietText/` | Chữ tiếng Việt | |
| `Packages/TrinhChieuCore/Sources/CorruptCorpus/` | Tệp hỏng cho test | |
| `Packages/TrinhChieuCore/Sources/CaptionReplay/` | Công cụ `caption-replay` | |
| `Packages/TrinhChieuCore/Sources/RemoteReplay/` | Công cụ `remote-replay` | |
| `Packages/TrinhChieuCore/Sources/NodeReplay/` | Công cụ `node-replay` (máy chủ và máy con trong bộ nhớ) | |
| `Packages/TrinhChieuCore/Sources/ComposeDraft/` | Công cụ `compose-draft` | |
| `Packages/TrinhChieuCore/Sources/TranslateProbe/` | Công cụ `translate-probe` | |
| `Packages/TrinhChieuMedia/Sources/RenderEngine/` | Dựng hình Metal, video, chữ, đầu ra, bắt màn | `render`, `media`, `input` |
| `Packages/TrinhChieuMedia/Sources/MediaImport/` | Nhập PDF, ảnh, đọc video | `media` |
| `Packages/TrinhChieuMedia/Sources/Recording/` | Ghi tệp .mov phân mảnh kèm tiếng (TG.1) | `rec` |
| `Packages/TrinhChieuMedia/Sources/ProbeApp/` | Bản thử Metal | |
| `Packages/TrinhChieuMedia/Sources/SpeechProbe/` | Công cụ đo giọng nói | |
| `Packages/TrinhChieuMedia/Sources/SpeechProbeKit/` | Phần thuần của công cụ đo giọng nói | |
| `App/TrinhChieu/` | Gốc ứng dụng | `app` |
| `App/TrinhChieu/Environment/` | Khởi tạo, cầu nối lõi, thiết bị âm thanh | `app`, `audio` |
| `App/TrinhChieu/Live/` | Chế độ Trực tiếp | `live`, `media`, `audio` |
| `App/TrinhChieu/Editor/` | Chế độ Soạn thảo | `editor` |
| `App/TrinhChieu/Outputs/` | Đầu ra, Cảnh đầu ra, camera ảo | `output` |
| `App/TrinhChieu/Zoom/` | Cầu nối Zoom phía ứng dụng | `zoom` |
| `App/TrinhChieu/Inputs/` | Nguồn bắt cửa sổ | `input` |
| `App/TrinhChieu/Interpretation/` | Phiên dịch phía ứng dụng | `caption` |
| `App/TrinhChieu/Diagnostics/` | Canh treo, sự cố | `diag` |
| `App/TrinhChieu/Status/` | Chỉ báo khung, cảnh báo | `app` |
| `App/TrinhChieu/Views/` | Cửa sổ chính, xem trước | `app` |
| `App/TrinhChieu/Settings/` | Cài đặt | `settings` |
| `App/TrinhChieu/Preflight/` | Kiểm tra trước buổi nhóm | `app` |
| `App/TrinhChieu/Palette/` | Bảng lệnh ⌘K | `app` |
| `App/TrinhChieu/ComposeAssistant/` | Cửa sổ Trợ lý soạn | `compose` |
| `App/TrinhChieu/Updates/` | Tự cập nhật | `update` |
| `App/TrinhChieu/Control/` | Nút MIDI và OSC vào (N11.3): CoreMIDI, máy nhận OSC UDP | `remote` |
| `App/TrinhChieu/Web/` | Máy chủ web nội bộ, remote web, trang phụ đề trên điện thoại | `remote`, `caption` |
| `App/TrinhChieu/Nodes/` | Máy chủ của Máy con: bật tắt, ghép, gán vai, chép media, Cài đặt › Máy con, chấm trên thanh công cụ | `node` |
| `App/TrinhChieu/NodeMode/` | Chế độ máy con: tìm máy chủ, ghép, nhận cảnh, chép media, màn ghép, cửa sổ máy con, màn chọn chế độ | `node` |
| `App/TrinhChieu/Lighting/` | Mảng Đèn trong ứng dụng: công tắc, phiên đèn, cảnh báo dây | `light` |
| `App/TrinhChieu/Design/` | Màu, chữ, thành phần chung | |
| `Extensions/VirtualCamera/` | Tiện ích camera ảo | riêng |
| `Extensions/Curtain/` | Tiến trình phụ Màn chắn (`TrinhChieuCurtain.app`) | riêng |
| `Extensions/ZoomBridge/` | Cầu nối Zoom (XPC và Kit) | riêng |
| `Tools/zoom-probe/` | Công cụ đo luồng Zoom | |

Phụ thuộc giữa target và thư mục con của `App/TrinhChieu`: `docs/kien-truc.md` mục 3.

## 3. Mã module trong nhật ký hệ thống

Mỗi dòng nhật ký mang mã module ở đầu mục (category), dạng `<mã>.<Tên>`, ví dụ `zoom.ZoomFeed`, `media.VideoPlayerPool`. Mọi dòng của ứng dụng dùng subsystem `app.trinhchieu`. Hai tiến trình riêng giữ subsystem của mình: Kit Cầu nối `app.trinhchieu.ZoomBridgeHost`, tiện ích camera ảo `app.trinhchieu.TrinhChieu.Camera`.

| Mã | Phạm vi | Module chính |
| --- | --- | --- |
| `app` | Khởi động, cửa sổ, cảnh báo, kiểm tra trước buổi nhóm | `App/TrinhChieu/`, `Views`, `Status`, `Preflight`, `Palette`, `Environment` |
| `show` | Lệnh trình chiếu, trạng thái, giải cảnh, hành động theo trang | `CoreModel/Show`, `CoreModel/Document/SlideAction.swift` |
| `doc` | Định dạng tệp, migration | `CoreModel/Document` |
| `lib` | Thư viện, chỉ mục, bản nháp, sổ khôi phục | `LibraryStore`, `LibraryIndex` |
| `scripture` | Kinh Thánh | `Scripture` |
| `import` | Nhập lời bài hát, Kinh Thánh | `Importers` |
| `media` | Video, ảnh, khung Media, nhập media | `RenderEngine` (video), `MediaImport`, `Live` (khung Media) |
| `audio` | Thiết bị âm thanh, lớp Âm thanh, Wing | `Environment`, `Live/AudioLayerPlayer.swift` |
| `render` | Vòng vẽ, chữ, bộ trộn, khung đứng | `RenderEngine` |
| `output` | Gắn màn, Cảnh đầu ra, Cửa sổ phát, camera ảo | `Outputs` |
| `input` | Nguồn bắt màn hình, cửa sổ | `Inputs`, `RenderEngine` (bắt màn) |
| `zoom` | Cầu nối, phòng, luồng hình, Sân khấu, gửi Zoom | `App/TrinhChieu/Zoom`, `CoreModel/Zoom`, `CoreModel/Stage` |
| `caption` | Phiên dịch, phụ đề, gợi ý câu | `LiveCaption`, `CaptionWeb`, `Interpretation` |
| `compose` | Trợ lý soạn | `ComposeAssistant` (lõi và ứng dụng) |
| `editor` | Chế độ Soạn thảo | `Editor` |
| `live` | Thao tác màn Trực tiếp, chương trình | `Live` |
| `settings` | Cài đặt, xuất nhập cấu hình | `Settings`, `SettingsTransfer` |
| `update` | Tự cập nhật | `Updates` |
| `diag` | Canh treo, sự cố, MetricKit | `Diagnostics`, `CoreModel/Diagnostics` |
| `remote` | Máy chủ web nội bộ, remote web, thiết bị đã ghép, nút MIDI, OSC | `App/TrinhChieu/Web`, `ControlWeb`, `ControlLink`, `LocalWeb` |
| `rec` | Ghi hình một đầu ra kèm tiếng, đổi ổ dự phòng, sổ ghi dở | `CoreModel/Recording` (ứng dụng ở TG.1 PR 2) |
| `remote` | Máy chủ web nội bộ, remote web, thiết bị đã ghép | `App/TrinhChieu/Web`, `ControlWeb`, `LocalWeb` |
| `rec` | Ghi hình một đầu ra kèm tiếng, đổi ổ dự phòng, sổ ghi dở | `CoreModel/Recording`, `TrinhChieuMedia/Recording`, `App/TrinhChieu/Outputs/Recording*` |
| `audience` | Trang hội chúng: trạng thái công khai, luồng SSE `/live/`, lời nhắn | `AudienceWeb` (ứng dụng ở TI.1 PR 3) |
| `light` | Điều khiển đèn: phiên đèn, dây USB-DMX, Cảnh đèn, Cài đặt › Đèn | `Lighting`, `LightingIO`, `App/TrinhChieu/Lighting` |
| `node` | Máy con: máy chủ phát cảnh, ghép máy con, chép media, Bonjour, Cài đặt › Máy con (TM.5); phía máy con (TM.6); khớp vị trí video, tiếng, Ảnh thử, rời máy chủ (TM.7); phụ đề lớp hiệu ứng trên máy con (TM.10); Cảnh đầu ra riêng từng màn (TM.8) | `NodeSync`, `App/TrinhChieu/Nodes`, `App/TrinhChieu/NodeMode` |

Đọc nhật ký trên Mac (qua Remote Control):

```sh
# Mọi dòng của ứng dụng trong 2 giờ qua
/usr/bin/log show --last 2h --style compact --predicate 'subsystem BEGINSWITH "app.trinhchieu"'
# Chỉ một module, chỉ lỗi và cảnh báo
/usr/bin/log show --last 2h --style compact --predicate 'subsystem BEGINSWITH "app.trinhchieu" AND category BEGINSWITH "zoom." AND messageType >= error'
# Theo dõi trực tiếp
/usr/bin/log stream --style compact --predicate 'subsystem BEGINSWITH "app.trinhchieu"'
```

Dùng `/usr/bin/log`, không gõ `log` trần (zsh có lệnh `log` riêng). Bản phát hành trước khi có mã module ghi subsystem `app.trinhchieu.TrinhChieu`, `app.trinhchieu.RenderEngine` và mục không có tiền tố mã; lọc `subsystem BEGINSWITH "app.trinhchieu"` vẫn bắt được cả hai kiểu.

## 4. Tệp chẩn đoán trên máy

Thư mục `~/Library/Application Support/TrinhChieu/Diagnostics/` (menu Trợ giúp > Mở thư mục chẩn đoán):

| Tệp | Nội dung | Mã nguồn |
| --- | --- | --- |
| `incidents.jsonl` (và `.1`, `.2`) | Mỗi sự cố một dòng JSON: loại, thời lượng, việc đang làm (`activity`), module (`module`), 20 lệnh gần nhất (`recentCommands`), chế độ, có đang chiếu không | `Packages/TrinhChieuCore/Sources/LibraryStore/IncidentLog.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Diagnostics/IncidentRecord.swift` |
| `treo-*.txt` | Stack luồng chính chụp khi app đứng | `App/TrinhChieu/Diagnostics/HangSampler.swift` |
| Tệp MetricKit | Báo cáo crash, treo của macOS | `App/TrinhChieu/Diagnostics/MetricKitReceiver.swift` |

Thứ tự đọc khi có sự cố: `incidents.jsonl` (biết lúc nào, module nào, lệnh gì vừa bấm), rồi `treo-*.txt` nếu là `stall`, rồi nhật ký hệ thống lọc theo mã module quanh thời điểm đó.

## 5. Giữ bản đồ đúng

**Luật cho mọi PR (CLAUDE.md gốc mục 1):**

1. Thêm, xoá, đổi tên tệp mã: chạy `scripts/ban-do.py --sync`, rồi đọc lại mô tả tự sinh của dòng mới và sửa cho đúng.
2. Đổi việc của module, thêm kiểu chính hay tệp nguy hiểm: sửa các mục đầu `CLAUDE.md` của module.
3. Sửa một lỗi có triệu chứng mới: thêm một dòng vào mục 1.
4. Thêm module mới (thư mục con mới dưới `Packages/*/Sources`, `App/TrinhChieu`): `--sync` tạo `CLAUDE.md` mẫu; điền các mục và thêm module vào mục 2. Thư mục ngoài các gốc đó: sửa `WHOLE_MODULES` trong `scripts/ban-do.py`.
5. Ghi log mới: dùng mã module ở mục 3, không tạo subsystem mới.

**Phép kiểm `scripts/ban-do.py --check`** chạy trong `scripts/check.sh --quick`, tức CI `core.yml` mỗi lần đẩy. CI đỏ khi:

- một tệp mã không có dòng trong `CLAUDE.md` của module, hoặc dòng trỏ tới tệp đã xoá, đã đổi tên;
- một module thiếu `CLAUDE.md`, hay chưa có trong mục 2;
- mô tả tệp trống hoặc còn `TODO`;
- một tên kiểu ở mục "Kiểu chính" không còn khai báo trong module;
- một đường dẫn trong dấu `` ` `` ở tệp này, `CLAUDE.md` gốc hay `CLAUDE.md` module không còn tồn tại;
- một tệp mã nằm ngoài mọi module.

**Rà định kỳ:** phép kiểm chỉ bắt được tên sai, không bắt được mô tả đã lỗi thời về ý nghĩa. Mỗi lần phát hành (Deploy), thread phát hành đọc lại mục 1 và mục "Việc" của các module có tệp đổi nhiều nhất từ bản trước (`git diff --stat <tag trước>..HEAD`), sửa chỗ sai trong một PR tài liệu.
