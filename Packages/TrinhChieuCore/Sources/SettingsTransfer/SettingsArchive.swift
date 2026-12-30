import Foundation

/// Lỗi khi xuất, nhập tệp cấu hình. `message` là câu hiện cho bạn, không bao giờ chứa mật khẩu hay khoá.
public enum SettingsTransferError: Error, Equatable, Sendable {
    case notSettingsFile
    case newerFormat(Int)
    case damaged
    case wrongPassword
    case tooLarge
    case passwordTooShort
    case passwordMismatch
    case cryptoUnavailable

    public var message: String {
        switch self {
        case .notSettingsFile:
            return SettingsTransferUIText.t("Tệp này không phải tệp cấu hình của Hệ thống.")
        case .newerFormat(let version):
            return SettingsTransferUIText.s(
                "Tệp cấu hình được tạo bởi bản mới hơn (định dạng %@). Bạn cập nhật Hệ thống rồi nhập lại.",
                "\(version)")
        case .damaged:
            return SettingsTransferUIText.t("Tệp cấu hình bị hỏng hoặc không đọc được.")
        case .wrongPassword:
            return SettingsTransferUIText.t("Mật khẩu không đúng, hoặc tệp đã bị sửa sau khi xuất.")
        case .tooLarge:
            return SettingsTransferUIText.t("Tệp quá lớn để là tệp cấu hình.")
        case .passwordTooShort:
            return SettingsTransferUIText.s(
                "Mật khẩu cần ít nhất %@ ký tự.", "\(SettingsArchive.minimumPasswordLength)")
        case .passwordMismatch:
            return SettingsTransferUIText.t("Hai lần nhập mật khẩu không khớp.")
        case .cryptoUnavailable:
            return SettingsTransferUIText.t("Máy này không có bộ mã hoá cần thiết.")
        }
    }
}

/// Phép mã hoá dùng cho tệp cấu hình. Bản thật là ``SystemSettingsCrypto`` (macOS); test trên Linux dùng bản giả.
public protocol SettingsCrypto: Sendable {
    /// Dẫn khoá 32 byte từ mật khẩu (PBKDF2-HMAC-SHA256).
    func deriveKey(password: String, salt: Data, iterations: Int) throws -> Data
    /// Trả bản mã nối thẻ xác thực 16 byte (AES-256-GCM).
    func seal(_ plaintext: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data
    /// Ném ``SettingsTransferError/wrongPassword`` khi thẻ xác thực sai (sai mật khẩu hoặc tệp bị sửa).
    func open(_ sealed: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data
}

/// Định dạng tệp `.tccfg`: phần đầu JSON đọc được (định dạng, tham số dẫn khoá, nonce) và phần thân là
/// ``SettingsBundle`` mã hoá AES-256-GCM bằng khoá dẫn từ mật khẩu. Phần đầu được xác thực cùng thân (AAD), nên sửa
/// số vòng hay muối cũng làm hỏng thẻ.
public enum SettingsArchive {
    public static let fileExtension = "tccfg"
    public static let format = "trinhchieu.settings"
    public static let formatVersion = 1
    public static let kdfName = "PBKDF2-HMAC-SHA256"
    public static let cipherName = "AES-256-GCM"
    /// Theo khuyến nghị OWASP cho PBKDF2-HMAC-SHA256; khoảng 0,3 giây trên Apple Silicon.
    public static let defaultIterations = 600_000
    /// Số vòng nhận khi đọc: chặn tệp sửa tay làm treo máy (vòng quá lớn) hay làm yếu khoá (vòng quá nhỏ).
    public static let acceptedIterations = 100_000...5_000_000
    public static let maximumFileBytes = 1 << 20
    public static let minimumPasswordLength = 8
    static let saltBytes = 16
    static let nonceBytes = 12
    static let tagBytes = 16

    struct Header: Codable, Equatable {
        var format: String
        var version: Int
        var kdf: String
        var iterations: Int
        var salt: Data
        var cipher: String
        var nonce: Data
        var payload: Data

        /// Dữ liệu xác thực kèm: mọi trường của phần đầu trừ nonce và thân.
        var authenticatedData: Data {
            Data("\(format)|\(version)|\(kdf)|\(iterations)|\(salt.base64EncodedString())|\(cipher)".utf8)
        }
    }

    /// Mật khẩu so khớp theo dạng dựng sẵn (NFC): gõ tiếng Việt trên máy khác, bộ gõ khác vẫn ra cùng khoá.
    static func normalized(_ password: String) -> String {
        password.precomposedStringWithCanonicalMapping
    }

    /// Kiểm mật khẩu đặt khi xuất. `nil` là hợp lệ.
    public static func validate(password: String, confirmation: String) -> SettingsTransferError? {
        let password = normalized(password)
        if password.count < minimumPasswordLength { return .passwordTooShort }
        if password != normalized(confirmation) { return .passwordMismatch }
        return nil
    }

    public static func seal(
        _ bundle: SettingsBundle, password: String, crypto: any SettingsCrypto, iterations: Int = defaultIterations
    ) throws -> Data {
        let plaintext = try SettingsBundle.encoder().encode(bundle)
        var header = Header(
            format: format, version: formatVersion, kdf: kdfName, iterations: iterations,
            salt: randomBytes(saltBytes), cipher: cipherName, nonce: randomBytes(nonceBytes), payload: Data())
        let key = try crypto.deriveKey(password: normalized(password), salt: header.salt, iterations: iterations)
        header.payload = try crypto.seal(
            plaintext, key: key, nonce: header.nonce, authenticating: header.authenticatedData)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dataEncodingStrategy = .base64
        return try encoder.encode(header)
    }

    /// Kiểm nhanh trước khi hỏi mật khẩu: đúng loại tệp, đúng phiên bản, tham số hợp lệ.
    public static func check(_ data: Data) throws {
        _ = try header(of: data)
    }

    public static func open(_ data: Data, password: String, crypto: any SettingsCrypto) throws -> SettingsBundle {
        let header = try header(of: data)
        let key = try crypto.deriveKey(password: normalized(password), salt: header.salt, iterations: header.iterations)
        let plaintext = try crypto.open(
            header.payload, key: key, nonce: header.nonce, authenticating: header.authenticatedData)
        let bundle: SettingsBundle
        do {
            bundle = try SettingsBundle.decoder().decode(SettingsBundle.self, from: plaintext)
        } catch {
            throw SettingsTransferError.damaged
        }
        // Nội dung của bản mới hơn có thể đổi nghĩa các mục: từ chối thay vì áp theo nghĩa cũ (dò lỗi 25/12, T38).
        guard bundle.version <= SettingsBundle.currentVersion else {
            throw SettingsTransferError.newerFormat(bundle.version)
        }
        return bundle
    }

    static func header(of data: Data) throws -> Header {
        guard data.count <= maximumFileBytes else { throw SettingsTransferError.tooLarge }
        struct Probe: Decodable {
            var format: String?
            var version: Int?
        }
        let decoder = JSONDecoder()
        decoder.dataDecodingStrategy = .base64
        guard let probe = try? decoder.decode(Probe.self, from: data), probe.format == format else {
            throw SettingsTransferError.notSettingsFile
        }
        guard let version = probe.version else { throw SettingsTransferError.damaged }
        guard version <= formatVersion else { throw SettingsTransferError.newerFormat(version) }
        guard let header = try? decoder.decode(Header.self, from: data), header.kdf == kdfName,
            header.cipher == cipherName, acceptedIterations.contains(header.iterations),
            header.salt.count >= saltBytes, header.nonce.count == nonceBytes, header.payload.count > tagBytes
        else {
            throw SettingsTransferError.damaged
        }
        return header
    }

    static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}
