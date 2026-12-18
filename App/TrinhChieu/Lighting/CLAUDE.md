# App/Lighting: mảng Đèn trong ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `light`.

## Việc

Nối lõi `Lighting`, `LightingIO` với ứng dụng (TL.5, đặc tả `plans/den/TL.5-noi-den-vao-ung-dung.md`). `LightingModule` (`AppEnvironment.lighting`) giữ công tắc "Dùng điều khiển đèn" (`AppSettings.lighting`, mặc định tắt): bật thì dựng `LightingSession` với thư mục `lighting/` của thư viện và sổ `Journal/lighting.json`, tắt thì huỷ hẳn (không luồng gửi, không mở dây, không đọc ghi tệp). Nhịp 250 ms gọi `session.tick()`, đẩy rớt dây vào `WarningCenter.lightingProblem`. Đổi thư viện: dừng giữ khung, dựng phiên mới chỉ mời chạy lại. Thoát: `await lighting.shutdown()` trước khi ghi thư viện.

Quy tắc an toàn: không bao giờ gửi khung 0 (tắt, đổi dây, đổi thư viện, thoát đều giữ khung cuối); F1 không tắt đèn; lỗi của mảng Đèn không chạm hình, tiếng, phím.

Giao diện: Cài đặt › Đèn ở `Settings/LightingSettingsTab.swift` (PR 2), Giàn đèn, Nhóm đèn, Thử kênh ở `RigTableView`, `GroupsEditor`, `ChannelTestPanel` (PR 3). Sửa giàn qua `LightingModule.editRig` (phép `RigEditing`, lỗi hiện `rigEditProblem`), Hoàn tác qua `LightingSession.undoRigEdit`. Hành động đèn trong trang, mục, Thao tác nhanh (TL.8 PR 3): `LightActionViews.swift`; nút Cảnh đèn kéo được (mã `trinhchieu:light:<mã>`) và chuột phải "Gắn vào mục đang chọn"; dòng "Nền" ở ô Đèn ghi "theo mục …" qua `LightingModule.baseSetByItem`; hộp xoá Cảnh đèn đếm nơi đang dùng (`LightSceneUsage`). Thử kênh không thêm lệnh lõi: `preview(ChannelTest.scene)`, đóng bảng hay rời tab là `preview(nil)`. Ô Đèn ở Trực tiếp (PR 4): `LightingLiveBlock` trong ô `lighting` của `Live/MonitorBand.swift` (sau Phiên dịch, chỉ khi bật) và thẻ "Đèn" của ô thẻ cửa sổ hẹp; nút cảnh `SceneButton` là view giá trị `Equatable`; thanh tiến độ chỉ chạy `TimelineView` trong quãng mờ. Cửa sổ Cảnh đèn (PR 5): `LightSceneEditorWindow` (cảnh `Window` id `light-scenes`, mục tự sinh gỡ bằng `commandsRemoved()`, mục "Cảnh đèn…" của `LightingCommands` và nút "Soạn cảnh" chỉ có khi bật; tắt mảng Đèn thì cửa sổ tự đóng). Mọi sửa ở bản nháp `LightSceneDraft`, chỉ "Lưu" gửi `saveScene`; tên trùng chặn ở cửa sổ (`LightSceneEditing.issues` so với mọi cảnh đã lưu), lõi không chặn. "Xem thử trên đèn" mặc định tắt, tự nhả khi đóng cửa sổ, chuyển cảnh, tắt mảng Đèn.

## Kiểu chính

`LightingModule`

## Tệp nguy hiểm

Không. Ba lời gọi trong `Environment/AppEnvironment.swift` (tệp nguy hiểm vì thứ tự khởi tạo): `startIfEnabled` sau `openLibrary`, `libraryDidChange` trong mở, đóng thư viện, `shutdown` trước `library?.flush()`.

## Test

`App/TrinhChieuTests/LightingModuleTests.swift`, `App/TrinhChieuTests/LightActionUITests.swift`; lõi ở `Packages/TrinhChieuCore/Tests/LightingIOTests/LightingSessionTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ChannelTestPanel.swift` | `ChannelTestPanel`, `ChannelTestText`: bảng Thử kênh ở Cài đặt › Đèn (TL.5 PR 3): thanh kéo 0 đến 255 mỗi thành phần, Đèn trước, Đèn kế, Đóng bảng thử; mức ra đèn qua Xem thử trên đèn. |
| `GroupLookRow.swift` | `GroupLookRow`, `LookControls`, `LightLook` (mở rộng): hàng "Nhóm đèn" của cửa sổ Cảnh đèn: công tắc "Đổi nhóm này", Độ sáng, bảng tám màu và "Chọn màu khác", Sắc trắng Ấm/Trung tính/Lạnh; tắt là dòng "Giữ nguyên". |
| `GroupsEditor.swift` | `GroupsEditor`, `GroupsText`, `ChipFlow`: Nhóm đèn ở Cài đặt › Đèn (TL.5 PR 3): Gom nhóm tự động, thẻ nhóm đổi tên, xoá, Nhóm mới, lời báo "Đã gom …" kèm Hoàn tác. |
| `LightActionViews.swift` | `LightAddMenu`, `LightSceneMenuLabel`, `SceneSwatchImage`, `LightFadePicker`, `LightFadeAccessory`, `LightBasePicker`, `AppEnvironment.paletteLightCommands`: giao diện hành động đèn (TL.8 PR 3, mẫu `design/service-flow.html?state=item-actions-light`): trình đơn "Thêm hành động › Đèn", ô thời gian mờ, dòng "Cảnh đèn" của bảng Hành động của mục, dải màu trong trình đơn, dòng ⌘K "Cảnh đèn: …". Chỉ hiện khi mảng Đèn bật. |
| `LightSceneDraft.swift` | `LightSceneDraft`, `LightSceneEditing`: bản nháp của cửa sổ Cảnh đèn và phép, chữ thuần (cảnh mới, bản sao, kiểu nhóm, màu chấm sơ đồ, vấn đề kèm gợi ý cảnh chồng, số giây, đổi thứ tự). |
| `LightSceneEditorWindow.swift` | `LightSceneEditorWindow`, `LightSceneEditor`, `SecondsField`: cửa sổ "Cảnh đèn" (TL.5 PR 5): danh sách, trình soạn, Xem trước, Xem thử trên đèn, Chạy cảnh này, Lưu; hỏi trước khi rời cảnh chưa lưu; "Mảng Đèn đang tắt". |
| `LightingCommands.swift` | `LightingCommands`: mục menu "Cửa sổ > Cảnh đèn…", chỉ có khi mảng Đèn bật. |
| `LightingLiveBlock.swift` | `LightingLiveBlock`, `BlackoutButton`, `LightingLiveText` (và view riêng của tệp): ô Đèn ở dải màn hình Trực tiếp (TL.5 PR 4): lưới Cảnh đèn, dòng cảnh đang sáng và tiến độ chuyển, cần tổng, Tắt đèn giữ 0,5 giây hoặc ⇧ bấm, dải rớt dây, chưa có đường xuất, Đang xem thử, lời mời "Cảnh đèn lần trước"; bản hẹp dưới 250. |
| `LightingModule.swift` | `LightingModule`, `LightingState` (mở rộng): Nối mảng Đèn với ứng dụng (TL.5 mục 3.2, 4.4): công tắc "Dùng điều khiển đèn" ở Cài đặt › Đèn dựng hoặc huỷ ``LightingSession``. |
| `LightingShowBridge.swift` | `LightingShowBridge`: Cầu nối trình chiếu sang mảng Đèn (TL.8 mục 6.1): `ShowController` giao lệnh chạy, nhả Cảnh đèn qua đây. |
| `RigTableView.swift` | `RigTableView`, `RigColumns`, `RigTableHeader`, `FixtureRow`, `AddFixturesSheet`, `RigTableText`: bảng Giàn đèn ở Cài đặt › Đèn (TL.5 PR 3): Thêm đèn, Thêm nhiều đèn, sửa tên, địa chỉ, nhóm, Giữ khi tắt tại chỗ; chồng địa chỉ kèm nút "Dời … sang …". |
| `SceneButton.swift` | `SceneButton`, `SceneSwatchBar`: Một nút Cảnh đèn trong ô Đèn (mẫu `design/lighting.html?view=live`, `.lt-tile`): dải màu theo nhóm, tên, nhãn "Chồng"/"Nhả" cho Cảnh đèn chồng. |
| `SceneListColumn.swift` | `SceneListColumn`: Cột "Cảnh" của cửa sổ Cảnh đèn (mẫu `.sc-list`): hai phần "Cảnh đèn nền: bấm là thay cảnh trước" và "Cảnh đèn chồng: bật lên trên, nhả là về", mỗi dòng tên, "N giây" và dải màu. |
| `StagePlotPreview.swift` | `StagePlotPreview`, `StagePlotLegend`: sơ đồ "Xem trước": mỗi đèn một chấm màu ánh sáng thật của cảnh đang soạn, xếp theo nhóm rồi số đèn, bục giảng ở dưới; bấm chấm để sửa riêng đèn. |

<!-- /ban-do:tep -->
