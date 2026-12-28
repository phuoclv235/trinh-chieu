import Foundation
import Testing

@testable import CoreModel

@Suite("Tiêu điểm phòng Zoom (TZ.20)")
struct ZoomRoomSpotlightTests {
    private func roster(cameras: [UInt32], off: [UInt32] = []) -> ZoomRoster {
        ZoomRoster(
            participants: cameras.map {
                ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: true, isTalking: false)
            }
                + off.map { ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: false, isTalking: false) })
    }

    @Test("Bấm thường thay hết, giữ ⌥ thì thêm, bấm người đang được tiêu điểm thì bỏ")
    func tapChoosesOperation() {
        #expect(ZoomRoomSpotlight.operation(tapping: 2, current: [1], additive: false) == .replace(2))
        #expect(ZoomRoomSpotlight.operation(tapping: 2, current: [1], additive: true) == .add(2))
        #expect(ZoomRoomSpotlight.operation(tapping: 1, current: [1, 2], additive: false) == .remove(1))
        #expect(ZoomRoomSpotlight.Operation.replace(2).wireName == "set")
        #expect(ZoomRoomSpotlight.Operation.clear.personID == nil)
    }

    @Test("Kiểm trước: ngoài phòng, Cầu nối cũ, thiếu quyền, tắt camera, thiếu người bật camera, đủ 9 người")
    func blockers() {
        let full = roster(cameras: [1, 2, 3], off: [4])
        func check(
            _ op: ZoomRoomSpotlight.Operation, role: ZoomRoomSpotlight.Role? = .cohost, inMeeting: Bool = true,
            roster r: ZoomRoster? = nil, current: [UInt32] = []
        ) -> ZoomRoomSpotlight.Failure? {
            ZoomRoomSpotlight.blocker(for: op, role: role, inMeeting: inMeeting, roster: r ?? full, current: current)
        }
        #expect(check(.replace(1), inMeeting: false) == .notInMeeting)
        #expect(check(.replace(1), role: nil) == .bridgeOutdated)
        #expect(check(.replace(1), role: .attendee) == .noPrivilege)
        #expect(check(.clear, role: .attendee) == .noPrivilege)
        #expect(check(.replace(4)) == .cameraOff)
        #expect(check(.replace(9)) == .notAllowed)
        #expect(check(.replace(1), roster: roster(cameras: [1, 2], off: [3])) == .notEnoughCameras)
        #expect(check(.add(1), current: Array(10...18)) == .full)
        #expect(check(.replace(1), current: Array(10...18)) == nil)
        #expect(check(.replace(1), role: .host) == nil)
        #expect(check(.remove(4)) == nil)
        #expect(ZoomRoomSpotlight.globalBlocker(role: .host, inMeeting: true) == nil)
        #expect(ZoomRoomSpotlight.globalBlocker(role: nil, inMeeting: true) == .bridgeOutdated)
    }

    @Test("Danh sách sau thao tác; thêm trùng không lặp, không quá 9")
    func applying() {
        #expect(ZoomRoomSpotlight.applying(.replace(5), to: [1, 2]) == [5])
        #expect(ZoomRoomSpotlight.applying(.add(2), to: [1, 2]) == [1, 2])
        #expect(ZoomRoomSpotlight.applying(.add(3), to: [1, 2]) == [1, 2, 3])
        #expect(ZoomRoomSpotlight.applying(.add(99), to: Array(1...9)).count == 9)
        #expect(ZoomRoomSpotlight.applying(.remove(1), to: [1, 2]) == [2])
        #expect(ZoomRoomSpotlight.applying(.clear, to: [1, 2]).isEmpty)
    }

    @Test("Đọc lý do từ Cầu nối: lạ hoặc thiếu thành lỗi SDK; bỏ người không được tiêu điểm không cần báo")
    func failureWire() {
        #expect(ZoomRoomSpotlight.Failure(wire: "noPrivilege") == .noPrivilege)
        #expect(ZoomRoomSpotlight.Failure(wire: "lạ") == .sdk)
        #expect(ZoomRoomSpotlight.Failure(wire: nil) == .sdk)
        #expect(ZoomRoomSpotlight.Failure.notSpotlighted.isBenign)
        #expect(!ZoomRoomSpotlight.Failure.full.isBenign)
        #expect(ZoomRoomSpotlight.Role(rawValue: "cohost")?.canSpotlight == true)
    }
}
