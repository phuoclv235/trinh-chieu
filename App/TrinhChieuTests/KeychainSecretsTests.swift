import Foundation
import Synchronization
import Testing

@testable import TrinhChieu

/// Đọc Keychain không bao giờ chặn người gọi quá thời hạn (Phuoc gặp ở bản 0.9.2: hộp hỏi quyền làm đứng app).
@Suite("Đọc Keychain có thời hạn")
struct KeychainSecretsTests {
    @Test("Việc nền đứng chờ lâu: hết hạn thì trả giá trị dự phòng, không chờ việc xong")
    func backgroundTimesOut() async {
        let value = await KeychainVault.inBackground(timeout: .milliseconds(50), fallback: "hết hạn") {
            Thread.sleep(forTimeInterval: 5)
            return "xong"
        }
        #expect(value == "hết hạn")
    }

    @Test("Việc nền xong trước thời hạn: trả kết quả thật")
    func backgroundFinishes() async {
        let value = await KeychainVault.inBackground(timeout: .seconds(30), fallback: 0) { 42 }
        #expect(value == 42)
    }

    @Test("Lần đọc dở: người chờ sau nhận chung kết quả; người quá hạn nhận nil")
    func pendingReadSharesResult() async {
        let read = KeychainPendingRead()
        let queue = DispatchQueue(label: "test.keychain")
        async let late = read.wait(timeout: .milliseconds(20), queue: queue) {}
        #expect(await late == nil)
        async let patient = read.wait(timeout: .seconds(30), queue: queue) {}
        try? await Task.sleep(for: .milliseconds(50))
        read.finish("khoá")
        #expect(await patient == "khoá")
        let afterwards = await read.wait(timeout: .seconds(30), queue: queue) {}
        #expect(afterwards == "khoá")
    }

    @Test("Continuation chỉ tiếp tục một lần, ai tới trước thắng")
    func onceResumesOnce() async {
        let once = KeychainOnce<Int>()
        let value = await withCheckedContinuation { continuation in
            once.set(continuation)
            #expect(once.resume(1))
            #expect(!once.resume(2))
        }
        #expect(value == 1)
    }

    @Test("Khoá vừa ghi xoá được nhớ, không chạm Keychain khi hỏi lại trên luồng chính")
    func cachedValueWithoutKeychain() {
        KeychainSecrets.store.withLock { $0.known["thu-bo-nho"] = .some("abc") }
        #expect(KeychainSecrets.cachedValue("thu-bo-nho") == "abc")
        KeychainSecrets.store.withLock { $0.known["thu-bo-nho"] = nil }
        #expect(KeychainSecrets.cachedValue("thu-bo-nho") == nil)
    }
}
