import CoreModel
import Foundation

extension LibraryStore {
    /// Lưu một nhịp trang (TA.6): ghi `timings/<id>.json` ở nền, nguyên tử. Không đưa vào chỉ mục tìm kiếm.
    public func save(_ track: PageTimingTrack) {
        guard pageTimings[track.id] != track else { return }
        pageTimings[track.id] = track
        scheduleWrite(DocumentKey(.pageTiming, track.id))
        emit(LibraryChange(reason: .saved, documentIDs: [track.id]))
    }

    /// Các nhịp trang của một bộ trình chiếu, mới ghi trước.
    public func pageTimings(for presentationID: UUID) -> [PageTimingTrack] {
        pageTimings.values.filter { $0.presentationID == presentationID }.sorted { a, b in
            a.recordedAt != b.recordedAt ? a.recordedAt > b.recordedAt : a.id.uuidString < b.id.uuidString
        }
    }

    /// Bản nhạc của nhịp còn trong thư viện không ("Thiếu bản nhạc" khi không).
    public func pageTimingHasMedia(_ track: PageTimingTrack) -> Bool {
        media[track.mediaID] != nil
    }
}
