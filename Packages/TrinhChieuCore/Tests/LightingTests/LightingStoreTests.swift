import CorruptCorpus
import Foundation
import Testing

@testable import Lighting

@Suite("Lưu Cảnh đèn và Giàn đèn")
struct LightingStoreTests {
    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("lighting-store-\(UUID().uuidString)")
    }

    @Test("Thư mục chưa có: giàn rỗng, không lỗi; ghi rồi đọc lại 20 cảnh và giàn")
    func roundTrip() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LightingStore(libraryRoot: root)
        let empty = await store.load()
        #expect(empty.rig == nil)
        #expect(empty.scenes.isEmpty)
        #expect(empty.notes.isEmpty)
        #expect(empty.allProfiles.count == BuiltInProfiles.all.count)

        let rig = PhuocRig.make()
        #expect(await store.save(rig: rig) == nil)
        var scenes: [LightScene] = []
        for index in 0..<20 {
            var scene = SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles)[index % 5]
            scene.id = testID(1_000 + index)
            scene.name = "Cảnh \(index)"
            scene.position = 19 - index
            scenes.append(scene)
            #expect(await store.save(scene: scene) == nil)
        }
        let loaded = await store.load()
        #expect(loaded.rig == rig)
        #expect(loaded.scenes.count == 20)
        #expect(loaded.scenes.first?.name == "Cảnh 19")
        #expect(Set(loaded.scenes) == Set(scenes))
    }

    @Test("Một tệp cảnh hỏng không làm mất 19 cảnh kia và được giữ .bak; tệp 0 byte; bản mới hơn không bị ghi đè")
    func corruptAndNewer() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LightingStore(libraryRoot: root)
        for index in 0..<20 {
            #expect(await store.save(scene: LightScene(id: testID(2_000 + index), name: "C\(index)")) == nil)
        }
        let scenes = root.appendingPathComponent("lighting/scenes")
        let broken = scenes.appendingPathComponent("\(testID(2_003).uuidString).json")
        try Data("{\"id\": rác".utf8).write(to: broken)
        let zero = scenes.appendingPathComponent("\(testID(2_004).uuidString).json")
        try Data().write(to: zero)
        let newer = scenes.appendingPathComponent("\(testID(2_005).uuidString).json")
        let newerText = "{\"schemaVersion\": 99, \"id\": \"\(testID(2_005).uuidString)\", \"name\": \"Mới\"}"
        try Data(newerText.utf8).write(to: newer)
        let library = await store.load()
        #expect(library.scenes.count == 17)
        #expect(library.notes.count == 3)
        #expect(
            FileManager.default.fileExists(atPath: broken.deletingPathExtension().appendingPathExtension("bak").path))
        #expect(
            !FileManager.default.fileExists(atPath: newer.deletingPathExtension().appendingPathExtension("bak").path))
        // Không ghi đè tệp của bản mới hơn.
        #expect(await store.save(scene: LightScene(id: testID(2_005), name: "Đè")) != nil)
        #expect(try String(contentsOf: newer, encoding: .utf8) == newerText)

        // rig.json hỏng: báo, giữ .bak; rig.json bản mới hơn: không ghi đè.
        let rigFile = root.appendingPathComponent("lighting/rig.json")
        try Data("[]".utf8).write(to: rigFile)
        var withRig = await store.load()
        #expect(withRig.rig == nil)
        #expect(withRig.notes.contains { $0.file == "lighting/rig.json" })
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("lighting/rig.bak").path))
        try Data("{\"schemaVersion\": 5, \"id\": \"\(testID(3).uuidString)\"}".utf8).write(to: rigFile)
        withRig = await store.load()
        #expect(await store.save(rig: PhuocRig.make()) != nil)
        #expect(withRig.notes.first { $0.file == "lighting/rig.json" }?.description.contains("mới hơn") == true)
    }

    @Test("Loại đèn người dùng đọc được; tệp hỏng báo; ghi vào chỗ không ghi được thì trả ghi chú")
    func profilesAndWriteFailure() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let profiles = root.appendingPathComponent("lighting/profiles")
        try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
        var custom = BuiltInProfiles.all[2]
        custom.id = testID(4_000)
        custom.source = .user
        try LightingCodec.encode(custom).write(to: profiles.appendingPathComponent("a.json"))
        try Data("rác".utf8).write(to: profiles.appendingPathComponent("b.json"))
        let store = LightingStore(libraryRoot: root)
        let library = await store.load()
        #expect(library.profiles[testID(4_000)] != nil)
        #expect(library.notes.count == 1)
        #expect(library.allProfiles[testID(4_000)] != nil)

        // Thư mục `lighting` là một tệp: không ghi được, không ném.
        let blocked = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: blocked) }
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        try Data().write(to: blocked.appendingPathComponent("lighting"))
        let failing = LightingStore(libraryRoot: blocked)
        #expect(await failing.save(scene: LightScene(name: "x")) != nil)
        #expect(await failing.save(rig: PhuocRig.make()) != nil)
    }

    @Test("Xoá cảnh chuyển vào thùng rác, giữ 20 tệp mới nhất")
    func deleteToTrash() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LightingStore(libraryRoot: root)
        #expect(await store.deleteScene(id: testID(1)) == nil)
        for index in 0..<23 {
            let scene = LightScene(id: testID(5_000 + index), name: "X")
            #expect(await store.save(scene: scene) == nil)
            #expect(await store.deleteScene(id: scene.id) == nil)
        }
        let trash = root.appendingPathComponent("lighting/scenes/.trash")
        let files = try FileManager.default.contentsOfDirectory(atPath: trash.path)
        #expect(files.count == LightingStore.trashLimit)
        #expect(await store.load().scenes.isEmpty)
    }

    @Test("500 biến thể của một tệp cảnh: không sập, không treo; đọc được thì ghi lại được")
    func corpus() throws {
        let rig = PhuocRig.make()
        var sample = SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles)[2]
        sample.fixtures = [FixtureLook(target: HeadRef(fixtureID: PhuocRig.rgbID(0)), look: LightLook(intensity: 0))]
        let data = try LightingCodec.encode(sample)
        var variants = CorruptCorpus.all(for: data, kind: .json)
        var seed: UInt64 = 1
        while variants.count < 500 {
            variants += CorruptCorpus.variants(of: data, seed: seed).dropFirst()
            seed += 1
        }
        for variant in variants {
            let (outcome, measurement) = CorpusBudget.measure { () -> Result<LightScene, any Error> in
                Result { try LightingCodec.decodeScene(variant.data).value }
            }
            switch outcome {
            case .success(let scene): #expect((try? LightingCodec.encode(scene)) != nil, "\(variant.name)")
            case .failure(let error): #expect(error is LightingCodecError, "\(variant.name): \(error)")
            }
            #expect(measurement.isWithin(limitSeconds: CorpusBudget.coreFileSeconds), "\(variant.name)")
        }
    }
}
