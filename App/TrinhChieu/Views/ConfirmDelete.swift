import SwiftUI

extension View {
    /// Hỏi lại trước khi xoá thứ không hoàn tác được (quy chuẩn chung mục 6.3, G16): gán `item` là hiện dải hỏi ở đáy
    /// khối, bấm "Xoá" thì chạy `perform`, "Giữ lại" thì thôi.
    ///
    /// Dải nằm ngay trong khối, không phải hộp thoại hay tấm trượt: cửa sổ chính vẫn nhận phím, phím trình chiếu vẫn
    /// chạy, đầu ra không dừng khi đang live. Không bấm gì thì dải tự tắt sau ``ConfirmDeleteBar/timeout``.
    func confirmingDelete<Item>(
        _ item: Binding<Item?>, title: @escaping (Item) -> String, message: String,
        perform: @escaping (Item) -> Void
    ) -> some View {
        overlay(alignment: .bottom) {
            if let value = item.wrappedValue {
                ConfirmDeleteBar(
                    title: title(value), message: message,
                    confirm: {
                        item.wrappedValue = nil
                        perform(value)
                    },
                    cancel: { item.wrappedValue = nil })
            }
        }
    }
}

/// Dải hỏi xoá: tiêu đề, lời giải thích, "Xoá" (đỏ) và "Giữ lại". Không nhận tiêu điểm bàn phím.
struct ConfirmDeleteBar: View {
    let title: String
    let message: String
    let confirm: () -> Void
    let cancel: () -> Void

    /// Không bấm gì sau ngần này thì dải tự tắt (coi như Giữ lại).
    static let timeout: Duration = .seconds(10)

    var body: some View {
        // Khối rộng (bảng, hộp nổi) thì chữ bên trái, nút bên phải; thẻ hẹp (thẻ Nguồn vào, hàng bố cục) thì xếp
        // chồng, hẹp nữa thì chỉ còn tiêu đề và hai nút, lời giải thích nằm ở chú thích nút Xoá.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                texts(messageLines: 2).frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
                buttons
            }
            VStack(alignment: .leading, spacing: 6) {
                texts(messageLines: 3)
                buttons
            }
            .frame(minWidth: 180, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                titleText
                buttons
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.bgOverlay)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .contain)
        .task(id: title) {
            try? await Task.sleep(for: Self.timeout)
            guard !Task.isCancelled else { return }
            cancel()
        }
    }

    private var titleText: some View {
        Text(verbatim: title)
            .font(Typography.controlStrong)
            .foregroundStyle(Palette.text)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func texts(messageLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            titleText
            Text(verbatim: message)
                .font(Typography.small)
                .foregroundStyle(Palette.text2)
                .lineLimit(messageLines)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            Button(action: cancel) {
                Text("Giữ lại")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .focusable(false)
            Button(action: confirm) {
                Text("Xoá")
            }
            .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            .focusable(false)
            .help(Text(verbatim: message))
        }
        .fixedSize()
    }
}
