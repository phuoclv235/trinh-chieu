import Foundation

/// Loại đèn dựng sẵn bằng mã (TL.1 mục 3), không ghi ra tệp. Mã (`id`) cố định để `rig.json` trỏ tới ổn định qua các
/// bản; đổi một mã là làm hỏng giàn đèn của người dùng (test chụp danh sách mã chặn việc này).
///
/// Lệch đặc tả có chủ đích: đặc tả liệt kê từng biến thể (có kênh độ sáng, có chớp) như một loại riêng; ở đây chúng là
/// các chế độ kênh của cùng một loại, như sách hướng dẫn đèn thật ghi, để người dùng chọn loại rồi chọn chế độ.
public enum BuiltInProfiles {
    /// Mọi loại dựng sẵn, theo thứ tự hiện trên giao diện.
    public static let all: [FixtureProfile] = [
        FixtureProfile(
            id: Self.dimmer, manufacturer: "", name: "Dimmer",
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000010001"), name: LightingUIText.t("1 kênh"),
                    channelCount: 1,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1)
                    ])
            ],
            source: .builtIn, notes: LightingUIText.t("Đèn chỉ có độ sáng, hoặc kênh của bộ dimmer.")),
        FixtureProfile(
            id: Self.warmCoolWhite, manufacturer: "", name: LightingUIText.t("Đèn LED trắng ấm lạnh"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000020001"), name: LightingUIText.t("2 kênh"),
                    channelCount: 2,
                    headCount: 1,
                    channels: [
                        .init(attribute: .warmWhite, offset: 0, highlightValue: 1),
                        .init(attribute: .coolWhite, offset: 1, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000020002"), name: LightingUIText.t("3 kênh (độ sáng)"),
                    channelCount: 3,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .warmWhite, offset: 1, highlightValue: 1),
                        .init(attribute: .coolWhite, offset: 2, highlightValue: 1),
                    ]),
            ],
            source: .builtIn, notes: LightingUIText.t("Hai kênh trắng ấm và trắng lạnh, có bản thêm độ sáng đứng đầu.")),
        FixtureProfile(
            id: Self.rgb, manufacturer: "", name: LightingUIText.t("Đèn LED RGB"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000030001"), name: LightingUIText.t("3 kênh"),
                    channelCount: 3,
                    headCount: 1,
                    channels: [
                        .init(attribute: .red, offset: 0, highlightValue: 1),
                        .init(attribute: .green, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, offset: 2, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000030002"), name: LightingUIText.t("4 kênh (độ sáng)"),
                    channelCount: 4,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000030003"),
                    name: LightingUIText.t("5 kênh (độ sáng, chớp)"),
                    channelCount: 5, headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .strobe, offset: 4),
                    ]),
            ],
            source: .builtIn,
            notes: LightingUIText.t("Màu trộn từ các kênh màu; bản có kênh độ sáng đứng đầu, bản thêm kênh chớp.")),
        FixtureProfile(
            id: Self.rgbw, manufacturer: "", name: LightingUIText.t("Đèn LED RGBW"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000040001"), name: LightingUIText.t("4 kênh"),
                    channelCount: 4,
                    headCount: 1,
                    channels: [
                        .init(attribute: .red, offset: 0, highlightValue: 1),
                        .init(attribute: .green, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, offset: 2, highlightValue: 1),
                        .init(attribute: .white, offset: 3, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000040002"), name: LightingUIText.t("5 kênh (độ sáng)"),
                    channelCount: 5,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .white, offset: 4, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000040003"),
                    name: LightingUIText.t("6 kênh (độ sáng, chớp)"),
                    channelCount: 6, headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .white, offset: 4, highlightValue: 1),
                        .init(attribute: .strobe, offset: 5),
                    ]),
            ],
            source: .builtIn,
            notes: LightingUIText.t("Màu trộn từ các kênh màu; bản có kênh độ sáng đứng đầu, bản thêm kênh chớp.")),
        FixtureProfile(
            id: Self.rgba, manufacturer: "", name: LightingUIText.t("Đèn LED RGBA"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000050001"), name: LightingUIText.t("4 kênh"),
                    channelCount: 4,
                    headCount: 1,
                    channels: [
                        .init(attribute: .red, offset: 0, highlightValue: 1),
                        .init(attribute: .green, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, offset: 2, highlightValue: 1),
                        .init(attribute: .amber, offset: 3),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000050002"), name: LightingUIText.t("5 kênh (độ sáng)"),
                    channelCount: 5,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000050003"),
                    name: LightingUIText.t("6 kênh (độ sáng, chớp)"),
                    channelCount: 6, headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                        .init(attribute: .strobe, offset: 5),
                    ]),
            ],
            source: .builtIn,
            notes: LightingUIText.t("Màu trộn từ các kênh màu; bản có kênh độ sáng đứng đầu, bản thêm kênh chớp.")),
        FixtureProfile(
            id: Self.rgbaw, manufacturer: "", name: LightingUIText.t("Đèn LED RGBAW"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000060001"), name: LightingUIText.t("5 kênh"),
                    channelCount: 5,
                    headCount: 1,
                    channels: [
                        .init(attribute: .red, offset: 0, highlightValue: 1),
                        .init(attribute: .green, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, offset: 2, highlightValue: 1),
                        .init(attribute: .amber, offset: 3),
                        .init(attribute: .white, offset: 4, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000060002"), name: LightingUIText.t("6 kênh (độ sáng)"),
                    channelCount: 6,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                        .init(attribute: .white, offset: 5, highlightValue: 1),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000060003"),
                    name: LightingUIText.t("7 kênh (độ sáng, chớp)"),
                    channelCount: 7, headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                        .init(attribute: .white, offset: 5, highlightValue: 1),
                        .init(attribute: .strobe, offset: 6),
                    ]),
            ],
            source: .builtIn,
            notes: LightingUIText.t("Màu trộn từ các kênh màu; bản có kênh độ sáng đứng đầu, bản thêm kênh chớp.")),
        FixtureProfile(
            id: Self.rgbawuv, manufacturer: "", name: LightingUIText.t("Đèn LED RGBAW + UV"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000070001"), name: LightingUIText.t("6 kênh"),
                    channelCount: 6,
                    headCount: 1,
                    channels: [
                        .init(attribute: .red, offset: 0, highlightValue: 1),
                        .init(attribute: .green, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, offset: 2, highlightValue: 1),
                        .init(attribute: .amber, offset: 3),
                        .init(attribute: .white, offset: 4, highlightValue: 1),
                        .init(attribute: .uv, offset: 5),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000070002"), name: LightingUIText.t("7 kênh (độ sáng)"),
                    channelCount: 7,
                    headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                        .init(attribute: .white, offset: 5, highlightValue: 1),
                        .init(attribute: .uv, offset: 6),
                    ]),
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000070003"),
                    name: LightingUIText.t("8 kênh (độ sáng, chớp)"),
                    channelCount: 8, headCount: 1,
                    channels: [
                        .init(attribute: .dimmer, offset: 0, highlightValue: 1),
                        .init(attribute: .red, offset: 1, highlightValue: 1),
                        .init(attribute: .green, offset: 2, highlightValue: 1),
                        .init(attribute: .blue, offset: 3, highlightValue: 1),
                        .init(attribute: .amber, offset: 4),
                        .init(attribute: .white, offset: 5, highlightValue: 1),
                        .init(attribute: .uv, offset: 6),
                        .init(attribute: .strobe, offset: 7),
                    ]),
            ],
            source: .builtIn,
            notes: LightingUIText.t("Màu trộn từ các kênh màu; bản có kênh độ sáng đứng đầu, bản thêm kênh chớp.")),
        FixtureProfile(
            id: Self.spot8, manufacturer: "", name: LightingUIText.t("Đầu quay Spot 8 bit"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000080001"), name: LightingUIText.t("7 kênh"),
                    channelCount: 7,
                    headCount: 1,
                    channels: [
                        .init(attribute: .pan, offset: 0, defaultValue: 0.5),
                        .init(attribute: .tilt, offset: 1, defaultValue: 0.5),
                        .init(attribute: .panTiltSpeed, offset: 2),
                        .init(attribute: .dimmer, offset: 3, highlightValue: 1),
                        .init(attribute: .strobe, offset: 4),
                        .init(attribute: .colorWheel, offset: 5, snaps: true),
                        .init(attribute: .gobo, offset: 6, snaps: true),
                    ])
            ],
            source: .builtIn,
            notes: LightingUIText.t("Đầu quay phổ thông: quay ngang, quay dọc, tốc độ, độ sáng, chớp, bánh màu, gobo.")),
        FixtureProfile(
            id: Self.spot16, manufacturer: "", name: LightingUIText.t("Đầu quay Spot 16 bit"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-000000090001"), name: LightingUIText.t("9 kênh"),
                    channelCount: 9,
                    headCount: 1,
                    channels: [
                        .init(attribute: .pan, offset: 0, fineOffset: 1, defaultValue: 0.5),
                        .init(attribute: .tilt, offset: 2, fineOffset: 3, defaultValue: 0.5),
                        .init(attribute: .panTiltSpeed, offset: 4),
                        .init(attribute: .dimmer, offset: 5, highlightValue: 1),
                        .init(attribute: .strobe, offset: 6),
                        .init(attribute: .colorWheel, offset: 7, snaps: true),
                        .init(attribute: .gobo, offset: 8, snaps: true),
                    ])
            ],
            source: .builtIn, notes: LightingUIText.t("Như Spot 8 bit, quay ngang và dọc có kênh mịn.")),
        FixtureProfile(
            id: Self.wash16, manufacturer: "", name: LightingUIText.t("Đầu quay Wash RGBW 16 bit"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-0000000A0001"), name: LightingUIText.t("11 kênh"),
                    channelCount: 11,
                    headCount: 1,
                    channels: [
                        .init(attribute: .pan, offset: 0, fineOffset: 1, defaultValue: 0.5),
                        .init(attribute: .tilt, offset: 2, fineOffset: 3, defaultValue: 0.5),
                        .init(attribute: .panTiltSpeed, offset: 4),
                        .init(attribute: .dimmer, offset: 5, highlightValue: 1),
                        .init(attribute: .strobe, offset: 6),
                        .init(attribute: .red, offset: 7, highlightValue: 1),
                        .init(attribute: .green, offset: 8, highlightValue: 1),
                        .init(attribute: .blue, offset: 9, highlightValue: 1),
                        .init(attribute: .white, offset: 10, highlightValue: 1),
                    ])
            ],
            source: .builtIn, notes: LightingUIText.t("Đầu quay rọi màu RGBW, quay ngang và dọc có kênh mịn.")),
        FixtureProfile(
            id: Self.bar8, manufacturer: "", name: LightingUIText.t("Thanh LED 8 đoạn RGB"),
            modes: [
                FixtureMode(
                    id: Self.uuid("6C1A0000-0000-4000-8001-0000000B0001"), name: LightingUIText.t("24 kênh"),
                    channelCount: 24,
                    headCount: 8,
                    channels: [
                        .init(attribute: .red, head: 0, offset: 0, highlightValue: 1),
                        .init(attribute: .green, head: 0, offset: 1, highlightValue: 1),
                        .init(attribute: .blue, head: 0, offset: 2, highlightValue: 1),
                        .init(attribute: .red, head: 1, offset: 3, highlightValue: 1),
                        .init(attribute: .green, head: 1, offset: 4, highlightValue: 1),
                        .init(attribute: .blue, head: 1, offset: 5, highlightValue: 1),
                        .init(attribute: .red, head: 2, offset: 6, highlightValue: 1),
                        .init(attribute: .green, head: 2, offset: 7, highlightValue: 1),
                        .init(attribute: .blue, head: 2, offset: 8, highlightValue: 1),
                        .init(attribute: .red, head: 3, offset: 9, highlightValue: 1),
                        .init(attribute: .green, head: 3, offset: 10, highlightValue: 1),
                        .init(attribute: .blue, head: 3, offset: 11, highlightValue: 1),
                        .init(attribute: .red, head: 4, offset: 12, highlightValue: 1),
                        .init(attribute: .green, head: 4, offset: 13, highlightValue: 1),
                        .init(attribute: .blue, head: 4, offset: 14, highlightValue: 1),
                        .init(attribute: .red, head: 5, offset: 15, highlightValue: 1),
                        .init(attribute: .green, head: 5, offset: 16, highlightValue: 1),
                        .init(attribute: .blue, head: 5, offset: 17, highlightValue: 1),
                        .init(attribute: .red, head: 6, offset: 18, highlightValue: 1),
                        .init(attribute: .green, head: 6, offset: 19, highlightValue: 1),
                        .init(attribute: .blue, head: 6, offset: 20, highlightValue: 1),
                        .init(attribute: .red, head: 7, offset: 21, highlightValue: 1),
                        .init(attribute: .green, head: 7, offset: 22, highlightValue: 1),
                        .init(attribute: .blue, head: 7, offset: 23, highlightValue: 1),
                    ])
            ],
            source: .builtIn, notes: LightingUIText.t("Tám đoạn, mỗi đoạn ba kênh đỏ, xanh lá, xanh dương (8 đầu).")),
    ]

    /// Tra loại dựng sẵn theo mã.
    public static let byID: [UUID: FixtureProfile] = Dictionary(
        all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    public static let dimmer = uuid("6C1A0000-0000-4000-8000-000000000001")
    public static let warmCoolWhite = uuid("6C1A0000-0000-4000-8000-000000000002")
    public static let rgb = uuid("6C1A0000-0000-4000-8000-000000000003")
    public static let rgbw = uuid("6C1A0000-0000-4000-8000-000000000004")
    public static let rgba = uuid("6C1A0000-0000-4000-8000-000000000005")
    public static let rgbaw = uuid("6C1A0000-0000-4000-8000-000000000006")
    public static let rgbawuv = uuid("6C1A0000-0000-4000-8000-000000000007")
    public static let spot8 = uuid("6C1A0000-0000-4000-8000-000000000008")
    public static let spot16 = uuid("6C1A0000-0000-4000-8000-000000000009")
    public static let wash16 = uuid("6C1A0000-0000-4000-8000-00000000000A")
    public static let bar8 = uuid("6C1A0000-0000-4000-8000-00000000000B")

    /// Mã từ chuỗi hằng; chuỗi sai thì trả mã rỗng để test `id` không trùng bắt được, không làm sập.
    static func uuid(_ string: String) -> UUID {
        UUID(uuidString: string) ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    }
}
