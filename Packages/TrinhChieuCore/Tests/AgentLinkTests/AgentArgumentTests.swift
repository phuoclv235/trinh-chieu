import Foundation
import Testing

@testable import AgentLink

@Suite struct AgentArgumentTests {
    func parse(_ name: AgentToolName, _ arguments: AgentJSON?) throws(AgentArgumentError) -> AgentCall {
        try AgentCall.parse(tool: AgentToolCatalog.tool(named: name.rawValue)!, arguments: arguments)
    }

    func failure(_ name: AgentToolName, _ arguments: AgentJSON?) -> AgentArgumentError? {
        do {
            _ = try parse(name, arguments)
            return nil
        } catch {
            return error
        }
    }

    @Test func everyToolHasStrictSchema() {
        #expect(AgentToolCatalog.all.count == AgentToolName.allCases.count)
        for tool in AgentToolCatalog.all {
            #expect(tool.input.schema["additionalProperties"] == false)
            #expect(tool.json["annotations"]?["destructiveHint"] == false)
            #expect(tool.json["annotations"]?["readOnlyHint"]?.boolValue == (tool.group == .read))
        }
    }

    @Test func strayKeysMissingFieldsAndWrongTypesAreRejected() {
        #expect(failure(.getStatus, ["x": 1])?.path == "x")
        #expect(failure(.getSong, [:])?.path == "id")
        #expect(failure(.getSong, ["id": "not-a-uuid"])?.path == "id")
        #expect(failure(.goLive, ["slideIndex": "3"])?.reason == "phải là số nguyên")
        #expect(failure(.goLive, ["slideIndex": -1]) != nil)
        #expect(failure(.searchLibrary, ["query": "   "])?.reason == "không được rỗng")
        #expect(failure(.searchLibrary, ["query": .string(String(repeating: "a", count: 201))]) != nil)
        #expect(failure(.searchLibrary, "chuỗi") != nil)
        #expect(failure(.createPlan, ["title": "A", "date": "2026-02-30"])?.path == "date")
        #expect(failure(.createPlan, ["title": "A", "date": "2026-12-27", "start": "24:00"])?.path == "start")
        #expect(failure(.listPlans, ["from": "2026-12-27", "to": "2026-12-01"])?.path == "to")
    }

    @Test func valuesAreNormalised() throws {
        #expect(
            try parse(.searchLibrary, ["query": "  Ân điển  "])
                == .searchLibrary(query: "Ân điển", kinds: ["song", "media"], limit: 20))
        #expect(
            try parse(.searchLibrary, ["query": "1", "kinds": ["plan", "plan", "song"], "limit": 5])
                == .searchLibrary(query: "1", kinds: ["plan", "song"], limit: 5))
        #expect(try parse(.goLive, ["slideIndex": 3.0]) == .goLive(slideIndex: 3))
        #expect(
            try parse(.createPlan, ["title": "Buổi nhóm", "date": "2028-02-29", "start": "09:30"])
                == .createPlan(title: "Buổi nhóm", date: "2028-02-29", start: "09:30"))
    }

    @Test func planItemsByKind() throws {
        let plan = UUID()
        let song = UUID()
        let call = try parse(
            .addPlanItems,
            [
                "planID": .string(plan.uuidString.lowercased()),
                "position": 0,
                "items": [
                    ["kind": "header", "text": "Thờ phượng"],
                    ["kind": "song", "id": .string(song.uuidString), "minutes": 5],
                    ["kind": "scripture", "reference": "Giăng 3:16"],
                    ["kind": "media", "mediaID": "nen-xanh.mp4"],
                    ["kind": "note", "text": "Mục sư lên giảng"],
                ],
            ])
        #expect(
            call
                == .addPlanItems(
                    planID: plan,
                    items: [
                        .header(title: "Thờ phượng", minutes: nil), .song(id: song, minutes: 5),
                        .scripture(reference: "Giăng 3:16", translation: nil, minutes: nil),
                        .media(id: "nen-xanh.mp4", minutes: nil), .note(text: "Mục sư lên giảng"),
                    ], position: 0))
    }

    @Test func planItemFieldsMustMatchKind() {
        let plan = UUID().uuidString
        #expect(
            failure(
                .addPlanItems,
                ["planID": .string(plan), "items": [["kind": "song", "text": "x", "id": .string(UUID().uuidString)]]])?
                .path == "items[0].text")
        #expect(failure(.addPlanItems, ["planID": .string(plan), "items": [["kind": "song"]]])?.path == "items[0].id")
        #expect(failure(.addPlanItems, ["planID": .string(plan), "items": []])?.reason == "không được rỗng")
        let many = AgentJSON.array(Array(repeating: ["kind": "note", "text": "x"], count: 31))
        #expect(failure(.addPlanItems, ["planID": .string(plan), "items": many])?.reason == "tối đa 30 phần tử")
        #expect(
            failure(.addPlanItems, ["planID": .string(plan), "items": [["kind": "slide"]]])?.path == "items[0].kind")
    }

    @Test func previewTargets() throws {
        let plan = UUID()
        let item = UUID()
        #expect(
            try parse(
                .preview,
                [
                    "target": [
                        "kind": "plan_item", "planID": .string(plan.uuidString), "itemID": .string(item.uuidString),
                    ]
                ])
                == .preview(.planItem(planID: plan, itemID: item)))
        #expect(
            try parse(.preview, ["target": ["kind": "scripture", "reference": "John 3:16", "translation": "kjv"]])
                == .preview(.scripture(reference: "John 3:16", translation: "kjv")))
        #expect(failure(.preview, ["target": ["kind": "song"]])?.path == "target.id")
        #expect(
            failure(.preview, ["target": ["kind": "media", "mediaID": "a", "id": .string(UUID().uuidString)]]) != nil)
    }

    @Test func dates() {
        #expect(AgentDates.isValidDate("2026-12-27"))
        #expect(!AgentDates.isValidDate("2026-13-01"))
        #expect(!AgentDates.isValidDate("2027-02-29"))
        #expect(AgentDates.isValidDate("2028-02-29"))
        #expect(!AgentDates.isValidDate("26-12-27"))
        #expect(!AgentDates.isValidDate("２０２６-12-27"))
        #expect(AgentDates.isValidTime("00:00"))
        #expect(!AgentDates.isValidTime("9:30"))
    }
}

@Suite struct AgentSettingsTests {
    @Test func defaultsAreOffAndLiveNeverOnByDefault() {
        let settings = AgentLinkSettings()
        #expect(!settings.enabled)
        #expect(!settings.groups.contains(.live))
    }

    @Test func decodingToleratesMissingAndUnknownFields() throws {
        let decoded = try JSONDecoder().decode(
            AgentLinkSettings.self, from: Data(#"{"enabled":true,"groups":["read","teleport"]}"#.utf8))
        #expect(decoded.enabled)
        #expect(decoded.groups == [.read])
        #expect(decoded.trustedClients.isEmpty)
        let empty = try JSONDecoder().decode(AgentLinkSettings.self, from: Data("{}".utf8))
        #expect(empty == AgentLinkSettings())
        let round = try JSONDecoder().decode(AgentLinkSettings.self, from: JSONEncoder().encode(decoded))
        #expect(round == decoded)
    }
}

@Suite("Chữ ở Cài đặt › Claude (TY.1 PR 3)")
struct AgentLinkTextTests {
    @Test("Tên khách quen đổi sang tên ứng dụng, tên lạ giữ nguyên")
    func clientTitle() {
        #expect(AgentLinkText.clientTitle("claude-ai") == "Claude Desktop")
        #expect(AgentLinkText.clientTitle("Claude-Code") == "Claude Code")
        #expect(AgentLinkText.clientTitle("Trợ lý khác") == "Trợ lý khác")
    }

    @Test("Mỗi kết quả có nhãn riêng")
    func resultLabels() {
        let labels = [AgentActivityEntry.Result.done, .ignored, .failed, .refused].map(AgentLinkText.resultLabel)
        #expect(Set(labels).count == 4)
        #expect(AgentLinkText.resultLabel(.refused) == "Chưa có quyền")
    }
}
