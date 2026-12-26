import Foundation

/// Nhóm quyền của công cụ (TY.1 mục 4.6). Thứ tự khai báo là thứ tự hiện ở Cài đặt.
public enum AgentToolGroup: String, Sendable, Hashable, Codable, CaseIterable {
    /// Tìm, đọc thư viện, Kinh Thánh, chương trình, trạng thái.
    case read
    /// Tạo chương trình, thêm, dời mục, tạo bài hát mới. Không xoá, không sửa bài đã có.
    case compose
    /// Đưa lên Xem trước; không đổi Màn LED.
    case preview
    /// Lên Màn LED, sang trang, lùi trang. Tắt sẵn.
    case live

    /// Nhóm bật sẵn khi bạn mới bật công tắc tổng.
    public static let defaultEnabled: Set<AgentToolGroup> = [.read, .compose, .preview]

    /// Nhóm bị Khoá chặn (mọi nhóm trừ Đọc).
    public var blockedWhenLocked: Bool { self != .read }
}

/// Tên công cụ MCP. Tên là hợp đồng với khách (`docs/giao-thuc-ket-noi-claude.md`): đổi là thay đổi phá vỡ.
public enum AgentToolName: String, Sendable, Hashable, CaseIterable {
    case getStatus = "get_status"
    case searchLibrary = "search_library"
    case getSong = "get_song"
    case getScripture = "get_scripture"
    case listPlans = "list_plans"
    case getPlan = "get_plan"
    case createPlan = "create_plan"
    case addPlanItems = "add_plan_items"
    case movePlanItem = "move_plan_item"
    case removePlanItem = "remove_plan_item"
    case createSong = "create_song"
    case preview = "preview"
    case goLive = "go_live"
    case nextSlide = "next_slide"
    case previousSlide = "previous_slide"
}

/// Mô tả một công cụ cho `tools/list`.
public struct AgentTool: Sendable, Hashable {
    public var name: AgentToolName
    public var group: AgentToolGroup
    public var title: String
    public var summary: String
    public var input: AgentShape
    /// Gọi lại với cùng đối số không đổi gì thêm.
    public var idempotent: Bool

    public var json: AgentJSON {
        [
            "name": .string(name.rawValue),
            "title": .string(title),
            "description": .string(summary),
            "inputSchema": input.schema,
            "outputSchema": ["type": "object"],
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(group == .read),
                "destructiveHint": false,
                "idempotentHint": .bool(idempotent),
                "openWorldHint": false,
            ],
        ]
    }
}

/// Danh mục công cụ. Mô tả viết bằng tiếng Anh cho mô hình đọc; chữ trên giao diện ở ``AgentLinkText``.
public enum AgentToolCatalog {
    static let planItemShape = AgentShape([
        AgentField(
            "kind", .choice(["song", "scripture", "media", "header", "note"]), required: true,
            "song: a song or presentation from search_library; scripture: a Bible passage; media: an image or video; header: a section title; note: a private note for the operator"
        ),
        AgentField("id", .uuid, "Song id (kind=song)."),
        AgentField("mediaID", .string(max: 200), "Media id (kind=media)."),
        AgentField("reference", .string(max: 80), "Bible reference such as \"Giăng 3:16-18\" (kind=scripture)."),
        AgentField("translation", .string(max: 20), "Translation code; default is the operator's default (vi1925)."),
        AgentField("text", .string(max: 500), "Header title or note text (kind=header, note)."),
        AgentField("minutes", .integer(min: 1, max: 180), "Planned duration in minutes."),
    ])

    static let previewTargetShape = AgentShape([
        AgentField("kind", .choice(["plan_item", "song", "scripture", "media"]), required: true, "What to preview."),
        AgentField("planID", .uuid, "Plan id (kind=plan_item)."),
        AgentField("itemID", .uuid, "Plan item id (kind=plan_item)."),
        AgentField("id", .uuid, "Song id (kind=song)."),
        AgentField("mediaID", .string(max: 200), "Media id (kind=media)."),
        AgentField("reference", .string(max: 80), "Bible reference (kind=scripture)."),
        AgentField("translation", .string(max: 20), "Translation code (kind=scripture)."),
    ])

    public static let all: [AgentTool] = [
        AgentTool(
            name: .getStatus, group: .read, title: "Xem tình trạng",
            summary:
                "Show what is open in TrinhChieu: the open service plan, what is on Preview, what is on the LED screen, and whether Lock, Freeze or Rehearsal is on. Also lists which permissions the operator granted you.",
            input: .empty, idempotent: true),
        AgentTool(
            name: .searchLibrary, group: .read, title: "Tìm thư viện",
            summary:
                "Search the library by title, lyrics or hymn number; Vietnamese accents are optional. Returns ids to use with other tools.",
            input: AgentShape([
                AgentField("query", .string(max: 200), required: true, "Words to find, or a hymn number."),
                AgentField(
                    "kinds", .array(of: .choice(["song", "media", "theme", "plan"]), maxItems: 4),
                    "Limit to these kinds; default song and media."),
                AgentField("limit", .integer(min: 1, max: 50), "Maximum results; default 20."),
            ]), idempotent: true),
        AgentTool(
            name: .getSong, group: .read, title: "Đọc bài hát",
            summary: "Read a song or presentation: title, author, sections and the text of each slide.",
            input: AgentShape([AgentField("id", .uuid, required: true, "Song id from search_library.")]),
            idempotent: true),
        AgentTool(
            name: .getScripture, group: .read, title: "Đọc Kinh Thánh",
            summary: "Read a Bible passage, at most 60 verses. Default translation is Kinh Thánh 1925 (vi1925).",
            input: AgentShape([
                AgentField("reference", .string(max: 80), required: true, "Such as \"Giăng 3:16\" or \"John 3:16\"."),
                AgentField("translation", .string(max: 20), "Translation code."),
            ]), idempotent: true),
        AgentTool(
            name: .listPlans, group: .read, title: "Liệt kê chương trình",
            summary: "List service plans between two dates (default: today to 30 days ahead).",
            input: AgentShape([
                AgentField("from", .date, "First date, yyyy-MM-dd."),
                AgentField("to", .date, "Last date, yyyy-MM-dd."),
            ]), idempotent: true),
        AgentTool(
            name: .getPlan, group: .read, title: "Đọc chương trình",
            summary: "Read the items of one service plan.",
            input: AgentShape([AgentField("id", .uuid, required: true, "Plan id.")]), idempotent: true),
        AgentTool(
            name: .createPlan, group: .compose, title: "Tạo chương trình",
            summary:
                "Create a new, empty service plan. Never replaces an existing plan. The operator can undo it.",
            input: AgentShape([
                AgentField("title", .string(max: 120), required: true, "Such as \"Buổi nhóm Chúa Nhật\"."),
                AgentField("date", .date, required: true, "Service date, yyyy-MM-dd."),
                AgentField("start", .time, "Planned start, HH:mm."),
            ]), idempotent: false),
        AgentTool(
            name: .addPlanItems, group: .compose, title: "Thêm mục",
            summary:
                "Add up to 30 items to a service plan, in order, at the end or at a position (0 is first). Refused while the operator has Lock on.",
            input: AgentShape([
                AgentField("planID", .uuid, required: true, "Plan id."),
                AgentField("items", .array(of: .object(planItemShape), maxItems: 30), required: true, "Items to add."),
                AgentField("position", .integer(min: 0, max: 500), "Insert before this index; default is the end."),
            ]), idempotent: false),
        AgentTool(
            name: .movePlanItem, group: .compose, title: "Dời mục",
            summary: "Move one item of a service plan to a new position (0 is first).",
            input: AgentShape([
                AgentField("planID", .uuid, required: true, "Plan id."),
                AgentField("itemID", .uuid, required: true, "Item id."),
                AgentField("position", .integer(min: 0, max: 500), required: true, "New index."),
            ]), idempotent: true),
        AgentTool(
            name: .removePlanItem, group: .compose, title: "Gỡ mục vừa thêm",
            summary:
                "Remove an item that you added during this connection. Items the operator added cannot be removed.",
            input: AgentShape([
                AgentField("planID", .uuid, required: true, "Plan id."),
                AgentField("itemID", .uuid, required: true, "Item id you added."),
            ]), idempotent: true),
        AgentTool(
            name: .createSong, group: .compose, title: "Tạo bài hát",
            summary:
                "Create a new song from pasted lyrics. Blank lines separate sections; a line \"//\" separates Vietnamese from English for bilingual songs. Slides are split like the built-in compose assistant. Never overwrites an existing song.",
            input: AgentShape([
                AgentField("title", .string(max: 120), required: true, "Song title."),
                AgentField("lyrics", .string(max: 20_000), required: true, "Lyrics text."),
                AgentField("author", .string(max: 120), "Author or composer."),
            ]), idempotent: false),
        AgentTool(
            name: .preview, group: .preview, title: "Đưa lên Xem trước",
            summary:
                "Show a plan item, song, Bible passage or media on the operator's Preview. Does not change the LED screen.",
            input: AgentShape([AgentField("target", .object(previewTargetShape), required: true, "What to preview.")]),
            idempotent: true),
        AgentTool(
            name: .goLive, group: .live, title: "Lên Màn LED",
            summary:
                "Put slide number N (0 is first) of what you last put on Preview (with preview) onto the LED screen that the congregation sees. Refused with reason preview-changed if the operator changed Preview since.",
            input: AgentShape([AgentField("slideIndex", .integer(min: 0, max: 2_000), required: true, "Slide index.")]),
            idempotent: true),
        AgentTool(
            name: .nextSlide, group: .live, title: "Sang trang",
            summary: "Advance the LED screen to the next slide.", input: .empty, idempotent: false),
        AgentTool(
            name: .previousSlide, group: .live, title: "Lùi trang",
            summary: "Move the LED screen back one slide.", input: .empty, idempotent: false),
    ]

    public static func tool(named name: String) -> AgentTool? {
        all.first { $0.name.rawValue == name }
    }

    public static func tools(in groups: Set<AgentToolGroup>) -> [AgentTool] {
        all.filter { groups.contains($0.group) }
    }
}
