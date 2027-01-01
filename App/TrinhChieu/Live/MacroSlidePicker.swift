import CoreModel
import Foundation
import SwiftUI

/// Bảng chọn trang cho bước "Đưa trang lên" của Thao tác nhanh (TD.10, mẫu `design/macro-slide-capture.html` phần 1):
/// tìm bài hát hay bộ trình chiếu trong Thư viện (không dấu), lưới trang của bài đã chọn, ô "Chạy cả hành động riêng
/// của trang" (bật sẵn), `↩` thêm bước.
struct MacroSlidePicker: View {
    let onAdd: (SlideAction) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var documentID: UUID?
    @State private var slideID: UUID?
    @State private var runActions = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Đưa trang chiếu lên")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            HStack(alignment: .top, spacing: 12) {
                documentList
                    .frame(width: 220)
                slideGrid
                    .frame(maxWidth: .infinity)
            }
            .frame(height: 320)
            HStack(spacing: 8) {
                Toggle(isOn: $runActions) { Text("Chạy cả hành động riêng của trang") }
                    .toggleStyle(.checkbox)
                    .font(Typography.small)
                    .help(Text("Trừ Thao tác nhanh gắn trong trang: không chạy lồng nhau."))
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    Text("Huỷ")
                }
                .keyboardShortcut(.cancelAction)
                Button(action: add) { Text("Thêm bước") }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(documentID == nil || slideID == nil)
            }
        }
        .padding(20)
        .frame(width: 640)
        .background(Palette.bgOverlay)
    }

    private var documents: [Presentation] {
        let all = (environment.library?.presentations.values).map(Array.init) ?? []
        let key = Self.fold(query)
        return
            all
            .filter { key.isEmpty || Self.fold($0.title).contains(key) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(text: $query) { Text("Tìm bài hát, bộ trình chiếu") }
                .textFieldStyle(.roundedBorder)
            List(
                selection: Binding(
                    get: { documentID },
                    set: { id in
                        documentID = id
                        slideID = nil
                    })
            ) {
                ForEach(documents, id: \.id) { presentation in
                    Text(verbatim: presentation.title.isEmpty ? String(localized: "Chưa đặt tên") : presentation.title)
                        .font(Typography.small)
                        .lineLimit(1)
                        .tag(Optional(presentation.id))
                }
            }
            .listStyle(.bordered)
            .overlay {
                if documents.isEmpty {
                    Text("Không có bài nào khớp")
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
            }
        }
    }

    @ViewBuilder private var slideGrid: some View {
        if let documentID,
            let sequence = environment.sequence(for: .presentation(id: documentID, arrangementID: nil)),
            !sequence.slides.isEmpty
        {
            let cards = environment.cards(for: sequence)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 8)], spacing: 8) {
                    ForEach(Array(sequence.slides.enumerated()), id: \.offset) { index, item in
                        let card = index < cards.count ? cards[index] : nil
                        let selected = slideID == item.slide.id
                        Button {
                            slideID = item.slide.id
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                SlideThumbnail(slide: item.slide, card: card)
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .stroke(
                                                selected ? Palette.accent : Palette.lineStrong,
                                                lineWidth: selected ? 2 : 1)
                                    )
                                Text(verbatim: "\(index + 1) · \(card?.label ?? "")")
                                    .font(Typography.caption)
                                    .foregroundStyle(selected ? Palette.text : Palette.text3)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.hoverPlain)
                    }
                }
                .padding(2)
            }
        } else {
            (documentID == nil ? Text("Chọn một bài bên trái") : Text("Bài này chưa có trang"))
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func add() {
        guard let documentID, let slideID else { return }
        onAdd(.showSlide(document: documentID, slideID: slideID, runActions: runActions))
        dismiss()
    }

    /// Chữ thường, bỏ dấu, để tìm không dấu.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .trimmingCharacters(in: .whitespaces)
    }
}
