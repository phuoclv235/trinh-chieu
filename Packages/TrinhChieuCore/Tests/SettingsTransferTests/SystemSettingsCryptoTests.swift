#if canImport(CryptoKit) && canImport(CommonCrypto)
    import Foundation
    import Testing

    @testable import SettingsTransfer

    @Suite("Mã hoá thật của macOS")
    struct SystemSettingsCryptoTests {
        @Test("PBKDF2-HMAC-SHA256 khớp vector chuẩn RFC 7914 mục 11")
        func pbkdf2Vector() throws {
            let key = try SystemSettingsCrypto().deriveKey(password: "passwd", salt: Data("salt".utf8), iterations: 1)
            let hex = key.prefix(16).map { String(format: "%02x", $0) }.joined()
            #expect(hex == "55ac046e56e3089fec1691c22544b605")
        }

        @Test("Xuất rồi nhập lại bằng AES-256-GCM; sai mật khẩu báo rõ")
        func roundTrip() throws {
            let crypto = SystemSettingsCrypto()
            let data = try SettingsArchive.seal(
                Sample.bundle, password: Sample.password, crypto: crypto,
                iterations: SettingsArchive.acceptedIterations.lowerBound)
            #expect(try SettingsArchive.open(data, password: Sample.password, crypto: crypto) == Sample.bundle)
            #expect(throws: SettingsTransferError.wrongPassword) {
                try SettingsArchive.open(data, password: "sai mat khau", crypto: crypto)
            }
        }

        @Test("Dẫn khoá với số vòng mặc định dưới 2 giây")
        func defaultIterationsBudget() throws {
            let start = Date()
            _ = try SystemSettingsCrypto().deriveKey(
                password: Sample.password, salt: Data(count: 16), iterations: SettingsArchive.defaultIterations)
            #expect(Date().timeIntervalSince(start) < 2)
        }
    }
#endif
