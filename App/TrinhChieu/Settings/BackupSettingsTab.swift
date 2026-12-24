import CoreModel
import LibraryStore
import SwiftUI

/// Cài đặt › Sao lưu (TS.4 PR 2, mẫu `design/library-care.html` trạng thái Sao lưu): tự xuất gói mang đi của
/// chương trình sắp tới mỗi tuần, thư mục, số bản giữ, "Sao lưu ngay", dòng trạng thái.
struct BackupSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment

    /// Thứ tự trong lịch: Thứ Bảy, Chúa Nhật trước (thường sao lưu tối thứ Bảy).
    private static let weekdays = [7, 1, 2, 3, 4, 5, 6]

    private static func weekdayName(_ day: Int) -> String {
        [
            String(localized: "Chúa Nhật"), String(localized: "Thứ Hai"), String(localized: "Thứ Ba"),
            String(localized: "Thứ Tư"), String(localized: "Thứ Năm"), String(localized: "Thứ Sáu"),
            String(localized: "Thứ Bảy"),
        ][max(1, min(7, day)) - 1]
    }
    private static let times = (5...23).flatMap { hour in [0, 30].map { String(format: "%02d:%02d", hour, $0) } }

    var body: some View {
        let backup = environment.backup
        SettingsPage {
            SectionHeader(
                title: "Sao lưu chương trình", systemImage: "externaldrive",
                detail: "Tự sao lưu theo lịch, bản cũ tự xoá.")
            SettingsGroup {
                SettingsRow(
                    title: "Tự sao lưu",
                    detail:
                        String(
                            localized:
                                "Mỗi tuần xuất chương trình sắp tới thành gói mang đi (.tcbundle): bài hát, media, mẫu, đủ để chiếu ở máy khác"
                        )
                ) {
                    Toggle(
                        isOn: Binding(
                            get: { backup.settings.enabled }, set: { on in backup.update { $0.enabled = on } })
                    ) {
                        Text("Tự sao lưu")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                SettingsRow(
                    title: "Lịch",
                    detail: String(localized: "Mở app sau giờ này mà chưa có bản thì Hệ thống sao lưu ngay khi mở")
                ) {
                    HStack(spacing: 8) {
                        Picker(
                            selection: Binding(
                                get: { backup.settings.weekday }, set: { day in backup.update { $0.weekday = day } })
                        ) {
                            ForEach(Self.weekdays, id: \.self) { day in Text(verbatim: Self.weekdayName(day)).tag(day) }
                        } label: {
                            Text("Ngày")
                        }
                        .labelsHidden()
                        .frame(width: 130)
                        Picker(
                            selection: Binding(
                                get: { backup.settings.time }, set: { time in backup.update { $0.time = time } })
                        ) {
                            ForEach(
                                Self.times + (Self.times.contains(backup.settings.time) ? [] : [backup.settings.time]),
                                id: \.self
                            ) {
                                Text(verbatim: $0).tag($0)
                            }
                        } label: {
                            Text("Giờ")
                        }
                        .labelsHidden()
                        .frame(width: 100)
                    }
                }
                SettingsRow(title: "Thư mục", detail: backup.folder?.path ?? String(localized: "Chưa chọn")) {
                    HStack(spacing: 8) {
                        if let folder = backup.folder {
                            Button {
                                FilePicker.revealInFinder(folder)
                            } label: {
                                Text("Mở")
                            }
                            .buttonStyle(ControlButtonStyle(small: true))
                        }
                        Button {
                            backup.chooseFolder()
                        } label: {
                            Text(verbatim: backup.folder == nil ? "Chọn thư mục…" : "Đổi thư mục…")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
                SettingsRow(
                    title: "Giữ lại",
                    detail: String(localized: "Bản cũ hơn tự xoá. Chỉ xoá tệp do Hệ thống đặt tên “(sao lưu)”"),
                    showsDivider: false
                ) {
                    Stepper(
                        value: Binding(
                            get: { backup.settings.keep }, set: { keep in backup.update { $0.keep = keep } }),
                        in: BundleBackupSettings.keepRange
                    ) {
                        Text(verbatim: UIText.s("%@ bản", "\(backup.settings.keep)")).font(Typography.number)
                    }
                }
            }
            SectionHeader(title: "Gần đây", systemImage: "clock.arrow.circlepath", detail: "Các bản sao lưu mới nhất.")
            SettingsGroup {
                SettingsRow(title: "Trạng thái", detail: backup.problem ?? backup.status, showsDivider: false) {
                    Button {
                        backup.backupNow()
                    } label: {
                        Text(
                            verbatim: backup.isRunning
                                ? String(localized: "Đang sao lưu…") : String(localized: "Sao lưu ngay"))
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(backup.isRunning || backup.folder == nil)
                }
            }
            Text(
                verbatim:
                    "Sao lưu chạy nền, không làm chậm buổi chiếu. Đang có nội dung trên màn chính thì Hệ thống chờ tới khi xong."
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
        }
    }
}
