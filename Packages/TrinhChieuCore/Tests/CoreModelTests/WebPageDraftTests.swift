import Foundation
import Testing

@testable import CoreModel

@Suite("Hộp Thêm trang web")
struct WebPageDraftTests {
    @Test("Trang mới: dán địa chỉ là đủ, thiếu https thì tự thêm, tên trống lấy tên máy chủ")
    func newPage() throws {
        var draft = WebPageDraft()
        #expect(draft.addressProblem == nil)
        #expect(draft.source() == nil)
        draft.address = "kahoot.it"
        let source = try #require(draft.source())
        #expect(source.id.isWebPage)
        #expect(source.name == "kahoot.it")
        guard case .webPage(let page) = source.kind else {
            Issue.record("Phải là Nguồn trang web")
            return
        }
        #expect(page.url == "https://kahoot.it")
        #expect(page.viewport == WebPageRef.defaultViewport)
        #expect(!page.muted)
    }

    @Test("Địa chỉ không dùng được: báo cách sửa, không lưu")
    func badAddress() {
        var draft = WebPageDraft(address: "http://bangdiem.vn/tran-1")
        #expect(draft.addressProblem == WebPagePolicy.Rejection.insecureRemote.message)
        #expect(draft.source() == nil)
        draft.address = "file:///etc/hosts"
        #expect(draft.addressProblem != nil)
        draft.address = "http://192.168.1.20:8080/dong-ho"
        #expect(draft.addressProblem == nil)
    }

    @Test("Sửa trang có sẵn: giữ mã, khung cắt, tần số và nền trong suốt; đổi các ô của hộp")
    func editing() throws {
        var page = WebPageRef(url: "https://kahoot.it", pageZoom: 1.25)
        page.transparentBackground = true
        var original = InputSource(id: InputSource.newWebPageID(), name: "Đố vui", kind: .webPage(page))
        original.frameRate = 30
        var draft = try #require(WebPageDraft(editing: original))
        #expect(!draft.isNew)
        #expect(draft.pageZoom == 1.25)
        #expect(WebPageDraft(editing: InputSource(name: "Cửa sổ", kind: .display(stableID: "1"))) == nil)
        draft.name = "Đố vui Kinh Thánh"
        draft.playsSound = false
        draft.keepAlive = true
        draft.viewport = PixelSize(width: 1080, height: 1920)
        let saved = try #require(draft.source())
        #expect(saved.id == original.id)
        #expect(saved.frameRate == 30)
        #expect(saved.name == "Đố vui Kinh Thánh")
        guard case .webPage(let next) = saved.kind else {
            Issue.record("Phải là Nguồn trang web")
            return
        }
        #expect(next.muted && next.keepAlive && next.transparentBackground)
        #expect(next.viewport == PixelSize(width: 1080, height: 1920))
        #expect(draft.usesPresetViewport)
    }
}
