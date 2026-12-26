import Foundation
import Testing

@testable import CoreModel

// TZ.8 đợt 1: phòng Zoom đã lưu và đọc lời mời Zoom dán vào.

@Suite("Phòng Zoom đã lưu (TZ.8)")
struct ZoomRoomTests {
    @Test("Số phòng: bỏ dấu cách, gạch; 9 đến 11 số; nhóm như Zoom hiện")
    func numbers() {
        #expect(ZoomRoom.normalizedNumber("812 3456 7890") == "81234567890")
        #expect(ZoomRoom.normalizedNumber("812-345-6789") == "8123456789")
        #expect(ZoomRoom.normalizedNumber("12345678") == nil)
        #expect(ZoomRoom.normalizedNumber("812345678901") == nil)
        #expect(ZoomRoom.normalizedNumber("8123a567890") == nil)
        #expect(ZoomRoom.formatted("81234567890") == "812 3456 7890")
        #expect(ZoomRoom.formatted("8123456789") == "812 345 6789")
        #expect(ZoomRoom.formatted("812345678") == "812 345 678")
        #expect(ZoomRoom(name: "x", meetingNumber: "123") == nil)
        #expect(ZoomRoom(name: "  ", meetingNumber: "81234567890")?.name == "812 3456 7890")
    }

    @Test("Lưu cùng số thì cập nhật phòng cũ, giữ mã và mật khẩu đã cất; tên trùng thêm số; tối đa 50")
    func book() throws {
        var book = ZoomRoomBook()
        let sunday = try #require(ZoomRoom(name: "Chúa Nhật sáng", meetingNumber: "812 3456 7890", hasPasscode: true))
        book.save(sunday)
        let again = try #require(ZoomRoom(name: "Chúa Nhật", meetingNumber: "81234567890"))
        let result = book.save(again)
        let saved = try #require(result)
        #expect(saved.id == sunday.id && saved.hasPasscode && book.rooms.count == 1)
        #expect(book.rooms.first?.name == "Chúa Nhật")
        book.save(try #require(ZoomRoom(name: "Chúa Nhật", meetingNumber: "865 1102 4471")))
        #expect(book.rooms.map(\.name) == ["Chúa Nhật", "Chúa Nhật 2"])
        #expect(book.room(number: "865-1102-4471")?.name == "Chúa Nhật 2")
        book.markJoined(book.rooms[1].id, at: Date(timeIntervalSince1970: 100))
        #expect(book.recent.first?.meetingNumber == "86511024471")
        for index in 0..<60 {
            book.save(try #require(ZoomRoom(name: "P\(index)", meetingNumber: String(900_000_000 + index))))
        }
        #expect(book.rooms.count == ZoomRoomBook.maxRooms)
        book.remove(sunday.id)
        #expect(book[sunday.id] == nil)
        #expect(sunday.passcodeKey == "zoom.room.\(sunday.id.uuidString)")
    }

    @Test("L18: bỏ được dấu có mật khẩu của phòng đã lưu; lưu lại không gõ mật khẩu vẫn giữ dấu")
    func clearPasscode() throws {
        var book = ZoomRoomBook()
        let room = try #require(ZoomRoom(name: "Chúa Nhật", meetingNumber: "81234567890", hasPasscode: true))
        let stored = book.save(room)
        let saved = try #require(stored)
        var again = saved
        again.hasPasscode = false
        book.save(again)
        #expect(book[saved.id]?.hasPasscode == true)
        book.setHasPasscode(false, for: saved.id)
        #expect(book[saved.id]?.hasPasscode == false)
    }

    @Test("Mã hoá hai chiều; đọc khoan dung: phòng hỏng bị bỏ, thiếu phiên bản coi là 1, không có mật khẩu trong tệp")
    func coding() throws {
        let room = try #require(ZoomRoom(name: "Nhóm cầu nguyện", meetingNumber: "86511024471", hasPasscode: true))
        let book = ZoomRoomBook(rooms: [room])
        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(ZoomRoomBook.self, from: data) == book)
        #expect(!String(decoding: data, as: UTF8.self).lowercased().contains("\"passcode\""))
        let json = """
            {"rooms":[
              {"id":"8D0B1E2A-1111-4C3B-9A55-0F6E8C1D2A01","name":"Tốt","meetingNumber":"81234567890",
               "hasPasscode":"sai"},
              {"id":"8D0B1E2A-1111-4C3B-9A55-0F6E8C1D2A02","meetingNumber":"12"},
              {"name":"không mã","meetingNumber":"81234567891"},
              "rác"
            ]}
            """
        let lenient = try JSONDecoder().decode(ZoomRoomBook.self, from: Data(json.utf8))
        #expect(lenient.schemaVersion == 1)
        #expect(lenient.rooms.map(\.name) == ["Tốt"] && lenient.rooms.first?.hasPasscode == false)
        #expect((try? JSONDecoder().decode(ZoomRoomBook.self, from: Data("[1,2".utf8))) == nil)
    }
}

@Suite("Dán lời mời Zoom (TZ.8)")
struct ZoomInviteTests {
    @Test("Lời mời tiếng Anh: số từ đường dẫn, mật khẩu từ dòng Passcode, bỏ qua pwd")
    func english() throws {
        let text = """
            Oneway Studio is inviting you to a scheduled Zoom meeting.

            Join Zoom Meeting
            https://us06web.zoom.us/j/84522109731?pwd=aGVsbG8xMjM0NTY3ODkw.1

            Meeting ID: 845 2210 9731
            Passcode: Gs7#k2
            """
        let invite = try #require(ZoomInvite.parse(text))
        #expect(invite.meetingNumber == "84522109731")
        #expect(invite.passcode == "Gs7#k2" && !invite.passcodeOnlyInLink)
    }

    @Test("Lời mời tiếng Việt; chỉ số phòng; chỉ đường dẫn có pwd thì báo chưa chắc mật khẩu")
    func vietnameseAndBare() throws {
        let vi = try #require(ZoomInvite.parse("Mã cuộc họp: 812 3456 7890 (Chúa Nhật)\nMật mã: 246810"))
        #expect(vi.meetingNumber == "81234567890" && vi.passcode == "246810")
        #expect(ZoomInvite.parse("  812-3456-7890 \n")?.meetingNumber == "81234567890")
        let link = try #require(ZoomInvite.parse("https://zoom.us/j/8123456789?pwd=abc"))
        #expect(link.meetingNumber == "8123456789" && link.passcode == nil && link.passcodeOnlyInLink)
        #expect(ZoomInvite.parse("zoommtg://zoom.us/join?confno=812345678&uname=x")?.meetingNumber == "812345678")
    }

    @Test("Rác, số sai độ dài, chuỗi rất dài: không sập, trả nil")
    func garbage() {
        #expect(ZoomInvite.parse("") == nil)
        #expect(ZoomInvite.parse("xin chào") == nil)
        #expect(ZoomInvite.parse("Meeting ID: 123") == nil)
        #expect(ZoomInvite.parse(String(repeating: "Passcode: x\n", count: 50_000)) == nil)
    }
}
