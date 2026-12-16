# Lighting: lõi điều khiển đèn

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (lõi thuần). Khi nối vào ứng dụng (TL.5) dùng mã `light`.

## Việc

Mảng Điều khiển đèn (kế hoạch `plans/den/README.md`, bản gọn ở mục 0; đặc tả `plans/den/TL.1-loi-mo-hinh-den.md`). TL.1: mô hình loại đèn, chế độ kênh, Giàn đèn, nhóm, đường xuất; kiểm và sửa Giàn đèn bằng hàm thuần; loại đèn dựng sẵn; đọc ghi `lighting/` khoan dung (định dạng: `docs/dinh-dang-tep.md` mục 21). Chỉ Foundation, **không phụ thuộc `CoreModel`**, chạy trên Linux. Quy tắc kiến trúc: `docs/kien-truc.md` mục 9.

## Kiểu chính

`LightAttribute`, `FixtureProfile`, `FixtureMode`, `ChannelDefinition`, `LightRig`, `Fixture`, `FixtureGroup`, `OutputRoute`, `OutputDestination`, `DMXAddress`, `RigValidator`, `RigIssue`, `RigEditing`, `ProfileValidator`, `BuiltInProfiles`, `LightingCodec`, `LightingDecodeNote`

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
| `Editing/RigEditing.swift` | `RigEditError`, `SlotOwner`, `RigEditing`: Phép sửa Giàn đèn (TL.1 mục 3). |
| `Model/FixtureProfile.swift` | `ChannelRange`, `ChannelDefinition`, `FixtureMode`, `ProfileSource`, `FixtureProfile`: Loại đèn: hãng, tên, các chế độ kênh (`lighting/profiles/<uuid>.json`). |
| `Model/LightAttribute.swift` | `LightAttribute`, `AttributeFamily`: Thứ chỉnh được của một đèn: độ sáng, một kênh màu, góc quay, gobo (TL.1 mục 2). |
| `Model/LightRig.swift` | `DMXAddress`, `Fixture`, `HeadRef`, `FixtureGroup`, `OutputDestination`, `OutputRoute`, `LightRig`: Giàn đèn, mọi đèn, nhóm và đường xuất của một nơi (`lighting/rig.json`). |
| `Profiles/BuiltInProfiles.swift` | `BuiltInProfiles`: Loại đèn dựng sẵn bằng mã (TL.1 mục 3), không ghi ra tệp. |

<!-- /ban-do:tep -->
