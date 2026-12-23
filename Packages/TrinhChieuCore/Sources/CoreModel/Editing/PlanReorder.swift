import Foundation

/// Kéo một dòng Chương trình để đổi thứ tự (Phuoc 2026-12-23: "Cho phép kéo thay đổi trình tự trong khung chương
/// trình"). Thuần, không giao diện: mã kéo, chỗ chèn khi thả, phép chuyển.
///
/// Đổi thứ tự chỉ đổi mảng `items` của chương trình. Mục đang chiếu, trang đang chiếu và các lớp giữ nguyên vì
/// trình chiếu trỏ tới mục theo mã (`ShowSelection.planItem(planID:itemID:)`), không theo vị trí; chỉ "mục kế" đổi
/// theo thứ tự mới.
public enum PlanReorder {
    /// Mã kéo của một dòng Chương trình: "trinhchieu:planitem:<mã mục>". Cùng tiền tố với dòng thư viện
    /// (`LibraryDrag.prefix` của App), nên chỗ thả không hiểu loại này thì bỏ qua.
    public static let dragPrefix = "trinhchieu:planitem:"

    public static func payload(for itemID: UUID) -> String {
        dragPrefix + itemID.uuidString
    }

    /// Mã mục trong một chuỗi kéo; `nil` khi không phải dòng Chương trình.
    public static func itemID(fromDrag text: String) -> UUID? {
        guard text.hasPrefix(dragPrefix) else { return nil }
        return UUID(uuidString: String(text.dropFirst(dragPrefix.count)))
    }

    /// Chỗ chèn (theo mảng trước khi chuyển, như `List.onMove`) khi thả mục ở `source` lên dòng `row`: mục chiếm
    /// đúng chỗ của dòng đó. Kéo xuống thì vào sau dòng, kéo lên thì vào trước dòng.
    public static func destination(from source: Int, onto row: Int) -> Int {
        source < row ? row + 1 : row
    }

    /// Thả lên dòng `row` thì vạch chèn nằm ở mép dưới (`true`) hay mép trên của dòng.
    public static func insertsBelow(from source: Int, onto row: Int) -> Bool {
        source < row
    }

    /// Thứ tự có đổi không khi chuyển mục ở `source` tới trước `destination`.
    public static func changesOrder(from source: Int, to destination: Int) -> Bool {
        destination != source && destination != source + 1
    }

    /// Chuyển mục `itemID` tới trước vị trí `destination` (tính theo mảng trước khi chuyển). Trả về `false` khi không
    /// có mục đó hay thứ tự không đổi; khi đó mảng giữ nguyên.
    @discardableResult
    public static func move<Element: Identifiable>(
        _ items: inout [Element], itemID: UUID, to destination: Int
    ) -> Bool where Element.ID == UUID {
        guard let source = items.firstIndex(where: { $0.id == itemID }) else { return false }
        let target = min(max(0, destination), items.count)
        guard changesOrder(from: source, to: target) else { return false }
        let element = items.remove(at: source)
        items.insert(element, at: source < target ? target - 1 : target)
        return true
    }
}
