import CorruptCorpus
import Foundation
import Testing

@testable import Lighting

@Suite("Tệp đèn hỏng")
struct CorruptLightingFileTests {
    /// Chạy bộ đọc trên một biến thể: phải trả giá trị (kèm ghi chú) hoặc lỗi có kiểu, trong thời hạn.
    private func check(_ variant: CorruptVariant, _ read: (Data) throws -> Void) {
        let (outcome, measurement) = CorpusBudget.measure { () -> Result<Void, any Error> in
            Result { try read(variant.data) }
        }
        if case .failure(let error) = outcome {
            #expect(error is LightingCodecError, "\(variant.name): lỗi không có kiểu \(error)")
        }
        #expect(measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds), "\(variant.name): \(measurement)")
    }

    @Test("500 biến thể của rig.json và một tệp loại đèn: không sập, không treo")
    func corpus() throws {
        let rigSample = try LightingCodec.encode(SampleRig.make())
        let profileSample = try LightingCodec.encode(BuiltInProfiles.all[3])
        var rigVariants = CorruptCorpus.all(for: rigSample, kind: .json)
        var seed: UInt64 = 1
        while rigVariants.count < 500 {
            rigVariants += CorruptCorpus.variants(of: rigSample, seed: seed).dropFirst()
            seed += 1
        }
        var profileVariants = CorruptCorpus.all(for: profileSample, kind: .json)
        seed = 1
        while profileVariants.count < 100 {
            profileVariants += CorruptCorpus.variants(of: profileSample, seed: seed).dropFirst()
            seed += 1
        }
        var readable = 0
        for variant in rigVariants {
            check(variant) { data in
                _ = try LightingCodec.decodeRig(data)
                readable += 1
            }
        }
        for variant in profileVariants { check(variant) { _ = try LightingCodec.decodeProfile($0) } }
        // Biến thể "cắt cụt 99%" và rác hoàn toàn không đọc được; một số biến thể đổi byte vẫn đọc được kèm ghi chú.
        #expect(readable < rigVariants.count)
    }

    @Test("Đổi từng byte của rig.json: đọc được thì giá trị luôn ghi lại được")
    func flippedBytesStayWritable() throws {
        let sample = try LightingCodec.encode(SampleRig.make())
        for seed in UInt64(0)..<200 {
            for variant in CorruptCorpus.variants(of: sample, seed: seed) where variant.name == "dao-byte-1" {
                guard let decoded = try? LightingCodec.decodeRig(variant.data) else { continue }
                let rewritten = try LightingCodec.encode(decoded.value)
                #expect((try? LightingCodec.decodeRig(rewritten).value) == decoded.value, "hạt giống \(seed)")
            }
        }
    }
}
