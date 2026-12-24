# Lighting: lõi điều khiển đèn

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (lõi thuần). Khi nối vào ứng dụng (TL.5) dùng mã `light`.

## Việc

Mảng Điều khiển đèn (kế hoạch `plans/den/README.md`, bản gọn ở mục 0; đặc tả `plans/den/TL.1-loi-mo-hinh-den.md`). TL.1: mô hình loại đèn, chế độ kênh, Giàn đèn, nhóm, đường xuất; kiểm và sửa Giàn đèn bằng hàm thuần; loại đèn dựng sẵn; đọc ghi `lighting/` khoan dung (định dạng: `docs/dinh-dang-tep.md` mục 21). TL.2 PR 1 (`plans/den/TL.2-may-den-va-ma-hoa.md`): máy đèn `LightingEngine` biến `LightingSnapshot` (giàn, nguồn đang chạy, cần tổng, Tắt đèn) thành khung DMX 512 byte mỗi đường: mờ, trễ, HTP độ sáng, LTP thuộc tính khác, ưu tiên, đổi màu ra RGBW, RGBA, CMY, trắng ấm lạnh, độ sáng ảo, 16 bit. TL.3 (`plans/den/TL.3-loi-canh-den-theo-nhom.md`): Cảnh đèn theo Nhóm đèn (nền, chồng), `SceneResolver` đổi cảnh thành giá trị, `LightingReducer` hàm thuần phát cảnh (mờ chéo nền, kế thừa khoá, nhả, Tắt đèn, cần tổng, Xem thử trên đèn), `LightingController` (`@MainActor`) giao ảnh chụp cho vòng gửi, `LightingStore` đọc ghi `lighting/`, `LightingJournal` sổ `Journal/lighting.json` và `LightingRecovery` khôi phục khi mở lại (TL.5: chính sách `offerOnly` khi bật lại công tắc; `load` đọc sổ ở nền). TL.5 thêm `LightingSettings` (thiết lập theo máy: công tắc, dây, cách thoát). Chỉ Foundation (thêm Observation cho bộ điều phối), **không phụ thuộc `CoreModel`**, chạy trên Linux. Quy tắc kiến trúc: `docs/kien-truc.md` mục 9.

## Kiểu chính

`LightAttribute`, `FixtureProfile`, `FixtureMode`, `ChannelDefinition`, `LightRig`, `Fixture`, `FixtureGroup`, `OutputRoute`, `OutputDestination`, `DMXAddress`, `RigValidator`, `RigIssue`, `RigEditing`, `ProfileValidator`, `BuiltInProfiles`, `LightingCodec`, `LightingDecodeNote`, `LightingEngine`, `LightingSnapshot`, `ActiveSource`, `LightValue`, `UniverseFrame`, `LightScene`, `SceneResolver`, `LightingPlayback`, `LightingReducer`, `LightingCommand`, `LightingController`, `LightingState`, `LightingStore`, `LightingJournal`, `LightingRecovery`, `LightingClock`, `LightingSnapshotSink`, `LightingSettings`

## Quy tắc phát (TL.3)

- Dải ưu tiên ở `LightingSnapshotBuilder` (bảng ở `docs/kien-truc.md` mục 9). Cảnh nền mới cao hơn mọi cảnh nền cũ một mức và mang theo (`carried`) mọi khoá cảnh trước đã đặt, nên nhóm không nhắc tới giữ nguyên.
- Bộ điều phối không giao ảnh chụp khi chưa từng có nguồn. `settle` không được đổi byte nào của khung (có test).
- Độ sáng trong cùng mức ưu tiên: HTP kiểu bàn đèn, mỗi nguồn góp `mức × f` từ 0 (`LightingEngine.resolveKeys`, nhánh `.dimmer`). Nguồn có mặt 0 bị bỏ qua hẳn.

## Tệp nguy hiểm

`Model/*` và `Codec/LightingCodec.swift` (định dạng tệp `lighting/`: đổi thì thêm bước `LightingMigration` và giữ `.bak`); `Profiles/BuiltInProfiles.swift` (mã loại đèn dựng sẵn không bao giờ được đổi, chỉ thêm vào cuối).

## Test

`Packages/TrinhChieuCore/Tests/LightingTests/` (chạy `swift test --package-path Packages/TrinhChieuCore --filter LightingTests`). Ảnh chụp giàn mẫu ở `Tests/LightingTests/Fixtures/sample-rig.json`; cố ý đổi định dạng thì chạy lại với `LIGHTING_UPDATE_SNAPSHOTS=1`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Checks/ProfileValidator.swift` | `ProfileIssue`, `ProfileValidator`: Kiểm một loại đèn trước khi dùng hay lưu (TL.1 mục 3). |
| `Checks/RigValidator.swift` | `RigIssue`, `RigValidator`: Kiểm một Giàn đèn (TL.1 mục 3). |
| `Codec/JSONValue.swift` | `JSONValue`: Một giá trị JSON bất kỳ, để giữ nguyên trường lạ ở cấp tệp khi đọc rồi ghi lại (bản cũ không xoá dữ liệu của bản mới). |
| `Codec/LenientDecoding.swift` | `LightingDecodeNote`, `LenientContainer`: đọc khoan dung (bỏ phần tử hỏng, kẹp số, trường sai kiểu lấy mặc định) kèm ghi chú; giữ trường lạ ở cấp tệp. |
| `Codec/LightingCodec.swift` | `LightingFileKind`, `LightingCodecError`, `LightingDecoded`, `LightingMigration`, `LightingCodec`: Đọc ghi tệp đèn (TL.1 mục 4), kiểm `schemaVersion`, khung chuyển đổi. |
| `Editing/ChannelTest.swift` | `ChannelTest`: Thử kênh (TL.5 PR 3): đèn có địa chỉ theo số, mức 0 đến 255 từng thành phần, dựng Cảnh đèn tạm một dòng sửa riêng cho `preview`. |
| `Editing/RigEditing.swift` | `RigEditError`, `SlotOwner`, `RigEditing`: Phép sửa Giàn đèn (TL.1 mục 3). |
| `Editing/RigTableEditing.swift` | `AddressMove`, `RigEditing` (mở rộng): Lời gợi ý dời một đèn đang chồng địa chỉ sang chỗ trống (Cài đặt › Đèn, nút "Dời … sang …"). |
| `Engine/LightingEngine.swift` | `LightingEngine`, `LightingMeter`, `HeadMeter`: máy đèn, dựng khung DMX mỗi nhịp từ ảnh chụp; bảng tra dựng ở `update`, đường nóng chỉ tính trên mảng cấp sẵn. Đèn ra sai màu, sai độ sáng, mờ giật: mở tệp này. |
| `Engine/LightingSnapshot.swift` | `AttributeKey`, `LightColor`, `LightValue`, `ActiveSource`, `LightingSnapshot`, `UniverseFrame`: đầu vào của máy đèn (nguồn đang chạy, mức có mặt khi trễ, mờ vào, nhả). |
| `LightingUIText.swift` | `LightingUIText`: Chữ giao diện sinh ở `Lighting` theo ngôn ngữ giao diện (TQ.1). |
| `Model/FixtureProfile.swift` | `ChannelRange`, `ChannelDefinition`, `FixtureMode`, `ProfileSource`, `FixtureProfile`: Loại đèn: hãng, tên, các chế độ kênh (`lighting/profiles/<uuid>.json`). |
| `Model/LightAttribute.swift` | `LightAttribute`, `AttributeFamily`: Thứ chỉnh được của một đèn: độ sáng, một kênh màu, góc quay, gobo (TL.1 mục 2). |
| `Model/LightRig.swift` | `DMXAddress`, `Fixture`, `HeadRef`, `FixtureGroup`, `OutputDestination`, `OutputRoute`, `LightRig`: Giàn đèn, mọi đèn, nhóm và đường xuất của một nơi (`lighting/rig.json`). |
| `Model/LightScene.swift` | `LightTone`, `LightLook`, `GroupLook`, `FixtureLook`, `LightScene`: Cảnh đèn (TL.3 mục 4.1): độ sáng và màu cho từng Nhóm đèn, kèm sửa riêng từng đèn. |
| `Playback/LightingClock.swift` | `LightingClock`, `LightingSnapshotSink`, `MonotonicLightingClock`, `ManualLightingClock`: đồng hồ chung của bộ điều phối và vòng gửi; nơi nhận ảnh chụp. |
| `Playback/LightingCommand.swift` | `LightingCommand`, `LightingNote`, `LightingEffect`: Lệnh của mảng đèn (TL.3 mục 6). |
| `Playback/LightingController.swift` | `SceneSummary`, `RunSummary`, `LightingState`, `LightingExitMode`, `LightingController`: Bộ điều phối của mảng đèn (TL.3 mục 6): nhận lệnh, chạy ``LightingReducer``, giao ảnh chụp cho vòng gửi, ghi tệp và sổ ở nền. |
| `Playback/LightingPlayback.swift` | `RunningScene`, `BlackoutRun`, `LightingPlayback`: Trạng thái phát của mảng đèn (TL.3 mục 5.1). |
| `Playback/LightingReducer.swift` | `LightingContext`, `LightingReducer`: Bộ giảm của mảng đèn (TL.3 mục 5): hàm thuần trên trạng thái phát. |
| `Playback/LightingSnapshotBuilder.swift` | `LightingSnapshotBuilder`: Dựng ảnh chụp cho máy đèn từ trạng thái phát (TL.3 mục 5.6). |
| `Profiles/BuiltInProfiles.swift` | `BuiltInProfiles`: Loại đèn dựng sẵn bằng mã (TL.1 mục 3), không ghi ra tệp. |
| `Scene/GroupSuggestions.swift` | `GroupSuggestions`, `SceneTemplates`: Gom nhóm tự động theo khả năng của chế độ kênh (TL.3 mục 4.3). |
| `Scene/SceneEditing.swift` | `SceneEditing`, `LightLook` (mở rộng): Phép sửa Cảnh đèn (TL.3 mục 4.3): hàm thuần trả cảnh mới. |
| `Scene/ScenePreview.swift` | `GroupSwatch`, `ScenePreview`: Xem trước cảnh khi chưa cắm dây (TL.3 mục 4.3): vẽ đúng thứ sẽ ra đèn. |
| `Scene/SceneResolver.swift` | `FixtureCapabilities`, `SceneResolver`: Đổi Cảnh đèn thành giá trị cho máy đèn (TL.3 mục 4.2). |
| `Scene/SceneValidator.swift` | `SceneIssue`, `SceneValidator`: Kiểm một Cảnh đèn. |
| `Settings/LightingSettings.swift` | `LightingSettings`, `LossyString`: thiết lập theo máy của mảng đèn (công tắc "Dùng điều khiển đèn", dây USB-DMX, cách thoát), đọc khoan dung từng trường, ghi phẳng. |
| `Store/LightingJournal.swift` | `JournalValue`, `JournalScene`, `LightingJournalEntry`, `LightingJournaling`, `LightingJournal`, `LightingRecovery`: Sổ đèn trên đĩa (theo mẫu `ShowJournal` nhưng không dùng chung mã để `Lighting` chỉ phụ thuộc Foundation). |
| `Store/LightingStore.swift` | `LightingStoreNote`, `LightingLibrary`, `LightingStoring`, `LightingStore`: Thư mục `lighting/` của thư viện (TL.3 mục 7.1). |

<!-- /ban-do:tep -->
