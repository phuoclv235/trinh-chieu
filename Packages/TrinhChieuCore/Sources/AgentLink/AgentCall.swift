import Foundation

/// Một mục muốn thêm vào chương trình (`add_plan_items`).
public enum AgentPlanItemRequest: Sendable, Hashable {
    case song(id: UUID, minutes: Int?)
    case scripture(reference: String, translation: String?, minutes: Int?)
    case media(id: String, minutes: Int?)
    case header(title: String, minutes: Int?)
    case note(text: String)
}

/// Thứ muốn đưa lên Xem trước.
public enum AgentPreviewTarget: Sendable, Hashable {
    case planItem(planID: UUID, itemID: UUID)
    case song(id: UUID)
    case scripture(reference: String, translation: String?)
    case media(id: String)
}

/// Lời gọi công cụ đã kiểm đối số, có kiểu. Ứng dụng chỉ nhận lời gọi qua kiểu này.
public enum AgentCall: Sendable, Hashable {
    case getStatus
    case searchLibrary(query: String, kinds: [String], limit: Int)
    case getSong(id: UUID)
    case getScripture(reference: String, translation: String?)
    case listPlans(from: String?, to: String?)
    case getPlan(id: UUID)
    case createPlan(title: String, date: String, start: String?)
    case addPlanItems(planID: UUID, items: [AgentPlanItemRequest], position: Int?)
    case movePlanItem(planID: UUID, itemID: UUID, position: Int)
    case removePlanItem(planID: UUID, itemID: UUID)
    case createSong(title: String, lyrics: String, author: String?)
    case preview(AgentPreviewTarget)
    case goLive(slideIndex: Int)
    case nextSlide
    case previousSlide

    public var name: AgentToolName {
        switch self {
        case .getStatus: .getStatus
        case .searchLibrary: .searchLibrary
        case .getSong: .getSong
        case .getScripture: .getScripture
        case .listPlans: .listPlans
        case .getPlan: .getPlan
        case .createPlan: .createPlan
        case .addPlanItems: .addPlanItems
        case .movePlanItem: .movePlanItem
        case .removePlanItem: .removePlanItem
        case .createSong: .createSong
        case .preview: .preview
        case .goLive: .goLive
        case .nextSlide: .nextSlide
        case .previousSlide: .previousSlide
        }
    }

    /// Kiểm đối số theo lược đồ của công cụ rồi dựng lời gọi có kiểu.
    public static func parse(tool: AgentTool, arguments: AgentJSON?) throws(AgentArgumentError) -> AgentCall {
        let args = try tool.input.validate(arguments)
        switch tool.name {
        case .getStatus:
            return .getStatus
        case .searchLibrary:
            let kinds = args["kinds"]?.arrayValue?.compactMap(\.stringValue) ?? ["song", "media"]
            var unique: [String] = []
            for kind in kinds where !unique.contains(kind) {
                unique.append(kind)
            }
            return .searchLibrary(
                query: args["query"]?.stringValue ?? "", kinds: unique, limit: args.int("limit") ?? 20)
        case .getSong:
            return .getSong(id: try args.uuid("id"))
        case .getScripture:
            return .getScripture(
                reference: args["reference"]?.stringValue ?? "", translation: args["translation"]?.stringValue)
        case .listPlans:
            let from = args["from"]?.stringValue
            let to = args["to"]?.stringValue
            if let from, let to, to < from {
                throw AgentArgumentError("to", "phải không sớm hơn from")
            }
            return .listPlans(from: from, to: to)
        case .getPlan:
            return .getPlan(id: try args.uuid("id"))
        case .createPlan:
            return .createPlan(
                title: args["title"]?.stringValue ?? "", date: args["date"]?.stringValue ?? "",
                start: args["start"]?.stringValue)
        case .addPlanItems:
            var items: [AgentPlanItemRequest] = []
            for (index, raw) in (args["items"]?.arrayValue ?? []).enumerated() {
                items.append(try planItem(raw.objectValue ?? [:], path: "items[\(index)]"))
            }
            return .addPlanItems(planID: try args.uuid("planID"), items: items, position: args.int("position"))
        case .movePlanItem:
            return .movePlanItem(
                planID: try args.uuid("planID"), itemID: try args.uuid("itemID"), position: args.int("position") ?? 0)
        case .removePlanItem:
            return .removePlanItem(planID: try args.uuid("planID"), itemID: try args.uuid("itemID"))
        case .createSong:
            return .createSong(
                title: args["title"]?.stringValue ?? "", lyrics: args["lyrics"]?.stringValue ?? "",
                author: args["author"]?.stringValue)
        case .preview:
            return .preview(try previewTarget(args["target"]?.objectValue ?? [:]))
        case .goLive:
            return .goLive(slideIndex: args.int("slideIndex") ?? 0)
        case .nextSlide:
            return .nextSlide
        case .previousSlide:
            return .previousSlide
        }
    }

    static func planItem(_ object: [String: AgentJSON], path: String) throws(AgentArgumentError) -> AgentPlanItemRequest
    {
        let minutes = object.int("minutes")
        switch object["kind"]?.stringValue {
        case "song":
            try object.only(["kind", "id", "minutes"], path: path)
            return .song(id: try object.uuid("id", path: path), minutes: minutes)
        case "scripture":
            try object.only(["kind", "reference", "translation", "minutes"], path: path)
            return .scripture(
                reference: try object.text("reference", path: path), translation: object["translation"]?.stringValue,
                minutes: minutes)
        case "media":
            try object.only(["kind", "mediaID", "minutes"], path: path)
            return .media(id: try object.text("mediaID", path: path), minutes: minutes)
        case "header":
            try object.only(["kind", "text", "minutes"], path: path)
            return .header(title: String(try object.text("text", path: path).prefix(120)), minutes: minutes)
        default:
            try object.only(["kind", "text"], path: path)
            return .note(text: try object.text("text", path: path))
        }
    }

    static func previewTarget(_ object: [String: AgentJSON]) throws(AgentArgumentError) -> AgentPreviewTarget {
        let path = "target"
        switch object["kind"]?.stringValue {
        case "plan_item":
            try object.only(["kind", "planID", "itemID"], path: path)
            return .planItem(
                planID: try object.uuid("planID", path: path), itemID: try object.uuid("itemID", path: path))
        case "song":
            try object.only(["kind", "id"], path: path)
            return .song(id: try object.uuid("id", path: path))
        case "scripture":
            try object.only(["kind", "reference", "translation"], path: path)
            return .scripture(
                reference: try object.text("reference", path: path), translation: object["translation"]?.stringValue)
        default:
            try object.only(["kind", "mediaID"], path: path)
            return .media(id: try object.text("mediaID", path: path))
        }
    }
}

extension [String: AgentJSON] {
    func int(_ key: String) -> Int? {
        self[key]?.integerValue.map { Int($0) }
    }

    func uuid(_ key: String, path: String = "") throws(AgentArgumentError) -> UUID {
        guard let text = self[key]?.stringValue, let id = UUID(uuidString: text) else {
            throw AgentArgumentError(AgentShape.join(path, key), "bắt buộc")
        }
        return id
    }

    func text(_ key: String, path: String) throws(AgentArgumentError) -> String {
        guard let text = self[key]?.stringValue else {
            throw AgentArgumentError(AgentShape.join(path, key), "bắt buộc")
        }
        return text
    }

    /// Trường không dùng cho loại này: báo sai để khách sửa, không lặng lẽ bỏ qua.
    func only(_ allowed: Set<String>, path: String) throws(AgentArgumentError) {
        if let stray = keys.sorted().first(where: { !allowed.contains($0) }) {
            throw AgentArgumentError(AgentShape.join(path, stray), "không dùng với loại này")
        }
    }
}
