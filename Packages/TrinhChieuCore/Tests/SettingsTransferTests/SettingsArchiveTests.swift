import CorruptCorpus
import Foundation
import Testing

@testable import SettingsTransfer

/// Mã hoá giả cho Linux: dẫn khoá và dòng khoá bằng FNV-1a, thẻ 16 byte phủ khoá, nonce, AAD và bản mã. Đủ để kiểm
/// định dạng, sai mật khẩu và sửa tệp; mã hoá thật kiểm ở ``SystemSettingsCryptoTests`` trên macOS.
struct FakeCrypto: SettingsCrypto {
    static func hash(_ parts: [Data], seed: UInt64) -> UInt64 {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325 ^ seed
        for part in parts {
            for byte in part {
                value = (value ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
            }
            value = (value ^ 0xFF) &* 0x0000_0100_0000_01B3
        }
        return value
    }

    static func bytes(_ parts: [Data], count: Int) -> Data {
        var result = Data()
        var seed: UInt64 = 0
        while result.count < count {
            var word = hash(parts, seed: seed)
            for _ in 0..<8 where result.count < count {
                result.append(UInt8(truncatingIfNeeded: word))
                word >>= 8
            }
            seed += 1
        }
        return result
    }

    func deriveKey(password: String, salt: Data, iterations: Int) throws -> Data {
        Self.bytes([Data(password.utf8), salt, Data(String(iterations).utf8)], count: 32)
    }

    func seal(_ plaintext: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data {
        let stream = Self.bytes([key, nonce], count: plaintext.count)
        let cipher = Data(zip(plaintext, stream).map { $0 ^ $1 })
        return cipher + Self.bytes([key, nonce, aad, cipher], count: SettingsArchive.tagBytes)
    }

    func open(_ sealed: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data {
        guard sealed.count >= SettingsArchive.tagBytes else { throw SettingsTransferError.damaged }
        let cipher = Data(sealed.prefix(sealed.count - SettingsArchive.tagBytes))
        let tag = Data(sealed.suffix(SettingsArchive.tagBytes))
        guard tag == Self.bytes([key, nonce, aad, cipher], count: SettingsArchive.tagBytes) else {
            throw SettingsTransferError.wrongPassword
        }
        let stream = Self.bytes([key, nonce], count: cipher.count)
        return Data(zip(cipher, stream).map { $0 ^ $1 })
    }
}

enum Sample {
    static let password = "Hội Thánh 2026"

    static var bundle: SettingsBundle {
        SettingsBundle(
            createdAt: Date(timeIntervalSince1970: 1_796_000_000), sourceDevice: "MacBook Pro", appVersion: "0.9",
            entries: [
                SettingsEntry(
                    id: "secret.gemini", group: .apiKeys, title: "Khoá Gemini",
                    value: .string("AIzaSyExampleExampleA1B2"), isSecret: true),
                SettingsEntry(
                    id: "defaults.interpretation.eventContexts", group: .interpretation, title: "Bối cảnh buổi nhóm",
                    value: .stringMap(["p1": "Buổi nhóm Chúa Nhật, Mục sư khách từ Singapore", "p2": "Thánh ca"])),
                SettingsEntry(
                    id: "defaults.interpretation.overlay", group: .interpretation, title: "Hiệu ứng phụ đề trên LED",
                    value: .bool(true)),
                SettingsEntry(
                    id: "app.zoomSource", group: .zoom, title: "Nguồn Zoom",
                    value: .json(Data(#"{"windowTitle":"Zoom Meeting"}"#.utf8))),
                SettingsEntry(
                    id: "defaults.stage.textScale", group: .general, title: "Cỡ chữ màn hình nhắc",
                    value: .number(1.4)),
            ])
    }

    static func sealed(iterations: Int = SettingsArchive.acceptedIterations.lowerBound) throws -> Data {
        try SettingsArchive.seal(bundle, password: password, crypto: FakeCrypto(), iterations: iterations)
    }

    static func header(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func rewrite(_ data: Data, _ change: (inout [String: Any]) -> Void) throws -> Data {
        var object = try header(data)
        change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }
}

@Suite("Tệp cấu hình mã hoá")
struct SettingsArchiveTests {
    @Test("Xuất rồi nhập lại ra đúng nội dung")
    func roundTrip() throws {
        let data = try Sample.sealed()
        let bundle = try SettingsArchive.open(data, password: Sample.password, crypto: FakeCrypto())
        #expect(bundle == Sample.bundle)
    }

    @Test("Tệp không chứa khoá hay bối cảnh ở dạng đọc được")
    func noPlaintextLeak() throws {
        let text = String(decoding: try Sample.sealed(), as: UTF8.self)
        #expect(!text.contains("AIzaSy"))
        #expect(!text.contains("Singapore"))
        #expect(text.contains(SettingsArchive.format))
    }

    @Test("Hai lần xuất cùng nội dung ra muối và nonce khác nhau")
    func freshSaltAndNonce() throws {
        let first = try Sample.header(try Sample.sealed())
        let second = try Sample.header(try Sample.sealed())
        #expect(first["salt"] as? String != second["salt"] as? String)
        #expect(first["nonce"] as? String != second["nonce"] as? String)
    }

    @Test("Nội dung của bản mới hơn (phiên bản nội dung lớn hơn) bị từ chối, không áp theo nghĩa cũ (T38)")
    func newerContentRejected() throws {
        var bundle = Sample.bundle
        bundle.version = SettingsBundle.currentVersion + 1
        let data = try SettingsArchive.seal(
            bundle, password: Sample.password, crypto: FakeCrypto(),
            iterations: SettingsArchive.acceptedIterations.lowerBound)
        #expect(throws: SettingsTransferError.newerFormat(SettingsBundle.currentVersion + 1)) {
            try SettingsArchive.open(data, password: Sample.password, crypto: FakeCrypto())
        }
    }

    @Test("Sai mật khẩu báo rõ, không ra nội dung")
    func wrongPassword() throws {
        let data = try Sample.sealed()
        #expect(throws: SettingsTransferError.wrongPassword) {
            try SettingsArchive.open(data, password: "hoi thanh 2026", crypto: FakeCrypto())
        }
    }

    @Test("Mật khẩu tiếng Việt gõ dạng tổ hợp (NFD) vẫn mở được tệp xuất bằng dạng dựng sẵn (NFC)")
    func unicodeNormalization() throws {
        let data = try Sample.sealed()
        let decomposed = Sample.password.decomposedStringWithCanonicalMapping
        #expect(Array(decomposed.utf8) != Array(Sample.password.utf8))
        let bundle = try SettingsArchive.open(data, password: decomposed, crypto: FakeCrypto())
        #expect(bundle.entries.count == Sample.bundle.entries.count)
    }

    @Test("Sửa thân tệp hay phần đầu được xác thực thì không mở được")
    func tamperDetected() throws {
        let data = try Sample.sealed()
        let flipped = try Sample.rewrite(data) { object in
            guard let payload = object["payload"] as? String, var bytes = Data(base64Encoded: payload) else { return }
            bytes[bytes.startIndex] ^= 0x01
            object["payload"] = bytes.base64EncodedString()
        }
        #expect(throws: SettingsTransferError.wrongPassword) {
            try SettingsArchive.open(flipped, password: Sample.password, crypto: FakeCrypto())
        }
    }

    @Test("Tệp khác loại báo không phải tệp cấu hình")
    func notSettingsFile() throws {
        let samples: [Data] = [
            Data(), Data("xin chào".utf8), Data(#"{"format":"khac","version":1}"#.utf8),
            Data([0x89, 0x50, 0x4E, 0x47]),
            Data("[1,2,3]".utf8),
        ]
        for sample in samples {
            #expect(throws: SettingsTransferError.notSettingsFile) { try SettingsArchive.check(sample) }
        }
    }

    @Test("Tệp từ bản mới hơn báo cần cập nhật")
    func newerFormat() throws {
        let data = try Sample.rewrite(try Sample.sealed()) { $0["version"] = 2 }
        #expect(throws: SettingsTransferError.newerFormat(2)) { try SettingsArchive.check(data) }
    }

    @Test("Số vòng ngoài khoảng nhận, muối hay nonce sai cỡ thì báo hỏng, không chạy dẫn khoá")
    func badParameters() throws {
        let data = try Sample.sealed()
        let cases: [(inout [String: Any]) -> Void] = [
            { $0["iterations"] = 1_000_000_000 },
            { $0["iterations"] = 10 },
            { $0["salt"] = Data([1, 2]).base64EncodedString() },
            { $0["nonce"] = Data(count: 8).base64EncodedString() },
            { $0["payload"] = Data(count: 4).base64EncodedString() },
            { $0["kdf"] = "MD5" },
            { $0.removeValue(forKey: "payload") },
            { $0.removeValue(forKey: "version") },
        ]
        for change in cases {
            let edited = try Sample.rewrite(data, change)
            #expect(throws: SettingsTransferError.damaged) { try SettingsArchive.check(edited) }
        }
    }

    @Test("Tệp quá 1 MiB bị từ chối trước khi đọc")
    func tooLarge() {
        let data = Data(count: SettingsArchive.maximumFileBytes + 1)
        #expect(throws: SettingsTransferError.tooLarge) { try SettingsArchive.check(data) }
    }

    @Test("Cắt cụt, lật bit ngẫu nhiên: luôn ném lỗi của Hệ thống, không sập")
    func corruptFuzz() throws {
        let data = try Sample.sealed()
        var random = SeededRandom(seed: 2026_1208)
        for round in 0..<300 {
            var bytes = [UInt8](data)
            if round % 2 == 0 {
                bytes = Array(bytes.prefix(Int(random.next(below: UInt64(bytes.count)))))
            } else {
                for _ in 0..<(1 + Int(random.next(below: 4))) {
                    let index = Int(random.next(below: UInt64(bytes.count)))
                    bytes[index] ^= UInt8(truncatingIfNeeded: 1 + random.next(below: 255))
                }
            }
            do {
                _ = try SettingsArchive.open(Data(bytes), password: Sample.password, crypto: FakeCrypto())
            } catch is SettingsTransferError {
                continue
            } catch {
                Issue.record("Lỗi lạ ở vòng \(round): \(error)")
            }
        }
    }

    @Test("Kiểm mật khẩu khi xuất")
    func passwordValidation() {
        #expect(SettingsArchive.validate(password: "ngan", confirmation: "ngan") == .passwordTooShort)
        #expect(SettingsArchive.validate(password: "matkhau-dai", confirmation: "matkhau-dai2") == .passwordMismatch)
        let nfc = "Mục sư Phúc 1925"
        #expect(SettingsArchive.validate(password: nfc, confirmation: nfc.decomposedStringWithCanonicalMapping) == nil)
    }

    @Test("Mục hỏng hay kiểu lạ trong nội dung chỉ bỏ mục đó")
    func tolerantEntries() throws {
        let json = """
            {"version":1,"createdAt":"2026-12-08T00:00:00Z","sourceDevice":"Mac","appVersion":"1",
             "entries":[
               {"id":"a","group":"general","title":"A","value":{"bool":{"_0":true}},"isSecret":false},
               {"id":"b","group":"moiHon","title":"B","value":{"bool":{"_0":true}},"isSecret":false},
               {"id":"c","group":"general","title":"C","value":{"hinhAnh":{}},"isSecret":false},
               42,
               {"id":"d","group":"zoom","title":"D","value":{"string":{"_0":"x"}},"isSecret":false}
             ]}
            """
        let bundle = try SettingsBundle.decoder().decode(SettingsBundle.self, from: Data(json.utf8))
        #expect(bundle.entries.map(\.id) == ["a", "d"])
    }

    @Test("Nhóm Đèn (TL.5): đi và về qua tệp, xếp sau Zoom và Cửa sổ phát")
    func lightingGroup() throws {
        let entry = SettingsEntry(
            id: "app.lighting", group: .lighting, title: "Điều khiển đèn",
            value: .json(Data(#"{"isEnabled":true,"cable":"automatic"}"#.utf8)))
        let bundle = SettingsBundle(
            createdAt: Date(timeIntervalSince1970: 0), sourceDevice: "Mac", appVersion: "1",
            entries: [entry])
        let data = try SettingsBundle.encoder().encode(bundle)
        let back = try SettingsBundle.decoder().decode(SettingsBundle.self, from: data)
        #expect(back.entries == [entry])
        #expect(SettingsGroup.allCases.sorted() == [.apiKeys, .interpretation, .zoom, .lighting, .general])
        #expect(SettingsGroup.lighting.title == "Đèn")
    }
}
