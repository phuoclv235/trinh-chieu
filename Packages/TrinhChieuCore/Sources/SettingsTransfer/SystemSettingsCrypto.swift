#if canImport(CryptoKit) && canImport(CommonCrypto)
    import CommonCrypto
    import CryptoKit
    import Foundation

    /// Mã hoá thật trên macOS: PBKDF2-HMAC-SHA256 của CommonCrypto và AES-256-GCM của CryptoKit. Không thư viện ngoài.
    public struct SystemSettingsCrypto: SettingsCrypto {
        public init() {}

        public func deriveKey(password: String, salt: Data, iterations: Int) throws -> Data {
            var derived = [UInt8](repeating: 0, count: 32)
            let saltBytes = [UInt8](salt)
            let status = CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, saltBytes, saltBytes.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(clamping: iterations), &derived, derived.count)
            guard status == kCCSuccess else { throw SettingsTransferError.cryptoUnavailable }
            return Data(derived)
        }

        public func seal(_ plaintext: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data {
            do {
                let box = try AES.GCM.seal(
                    plaintext, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: nonce), authenticating: aad)
                return box.ciphertext + box.tag
            } catch {
                throw SettingsTransferError.cryptoUnavailable
            }
        }

        public func open(_ sealed: Data, key: Data, nonce: Data, authenticating aad: Data) throws -> Data {
            let tagStart = sealed.count - SettingsArchive.tagBytes
            guard tagStart >= 0 else { throw SettingsTransferError.damaged }
            do {
                let box = try AES.GCM.SealedBox(
                    nonce: AES.GCM.Nonce(data: nonce), ciphertext: sealed.prefix(tagStart),
                    tag: sealed.suffix(SettingsArchive.tagBytes))
                return try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad)
            } catch {
                throw SettingsTransferError.wrongPassword
            }
        }
    }
#endif
