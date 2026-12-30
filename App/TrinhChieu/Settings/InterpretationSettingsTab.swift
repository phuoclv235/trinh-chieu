import CoreModel
import LiveCaption
import SwiftUI

/// Cài đặt > Phiên dịch > Nguồn tiếng (mẫu `design/settings-translation.html`): thiết bị và kênh phiên dịch nghe.
/// Đổi khi đang dịch thì gắn lại ngay, không cần Tắt Bật.
struct InterpretationSettingsTab: View {
    @Environment(InterpretationController.self) private var controller
    @State private var devices: [AudioInputDevice] = []
    /// Thử nguồn tiếng khi phiên dịch đang tắt: mức âm đo được và việc thử đang chạy.
    @State private var testLevel = 0.0
    @State private var tester: Task<Void, Never>?
    /// Số lần bấm thử micrô, để kết quả của lần cũ không đè lần sau (E24).
    @State private var testRun = 0
    @State private var testNote: String?
    /// Có khoá Anthropic (đọc ở nền); `nil` khi chưa đọc xong.
    @State private var hasAnthropicKey: Bool?
    /// Có khoá Gemini (đọc ở nền); `nil` khi chưa đọc xong.
    @State private var hasGeminiKey: Bool?
    /// Kết quả nút "Kiểm tra kết nối" của từng dịch vụ (TP.4m); xoá khi khoá đổi.
    @State private var checks: [InterpretationService: ServiceCheckResult] = [:]
    @State private var checking: Set<InterpretationService> = []

    var body: some View {
        SettingsPage {
            SectionHeader(title: "Nguồn tiếng", systemImage: "mic", detail: "Micro của người giảng đưa vào bộ dịch.")
            SettingsGroup {
                SettingsRow(
                    title: "Thiết bị",
                    detail: String(
                        localized: "Nên lấy lời nói khô từ bàn trộn; rút ra thì tạm nghe mặc định, cắm lại tự nghe lại")
                ) {
                    Picker(selection: deviceSelection) {
                        Text(verbatim: defaultTitle).tag(String?.none)
                        if let missing = missingDevice {
                            Text(verbatim: UIText.s("%@ (đang không cắm)", "\(missing)")).tag(String?.some(missing))
                        }
                        ForEach(devices) { device in
                            Text(verbatim: device.name).tag(String?.some(device.uniqueID))
                        }
                    } label: {
                        Text("Thiết bị")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(
                    title: "Kênh",
                    detail: String(localized: "Thiết bị nhiều kênh: chọn kênh mang bus \"Lời nói\" (ví dụ Wing USB 3).")
                ) {
                    Picker(selection: channelSelection) {
                        ForEach(0..<channelCount, id: \.self) { index in
                            Text(verbatim: channelTitle(index)).tag(index)
                        }
                    } label: {
                        Text("Kênh")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                SettingsRow(title: "Mức âm", detail: levelDetail, showsDivider: false) {
                    HStack(spacing: 10) {
                        InputLevelMeter(level: isListening ? controller.inputLevel : testLevel)
                        Button(action: toggleTest) {
                            Text(
                                verbatim: tester == nil
                                    ? String(localized: "Thử 5 giây") : String(localized: "Dừng thử"))
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        .disabled(isListening)
                    }
                    .frame(width: 280, alignment: .trailing)
                }
            }
            SectionHeader(
                title: "Dịch vụ", systemImage: "network",
                detail:
                    "Hai việc khác nhau, mỗi việc một dịch vụ và một khoá. Tiếng chỉ rời máy khi phiên dịch đang bật và có tiếng nói."
            )
            SettingsGroup {
                serviceRow(
                    title: String(localized: "Nhận dạng tiếng nói"),
                    detail: UIText.s(
                        "%@: nhận tiếng từ nguồn tiếng, trả lời gốc theo từng câu", GeminiLiveTranscriber.providerName),
                    hasKey: hasGeminiKey, showsDivider: true
                ) {
                    controller.askKey(name: "gemini", title: String(localized: "Khoá Gemini (nhận dạng giọng nói)"))
                }
                connectionRow(.speech, hasKey: hasGeminiKey)
            }
            SettingsGroup {
                serviceRow(
                    title: String(localized: "Dịch"),
                    detail: UIText.s(
                        "%@: dịch từng câu, giữ nguyên các câu Kinh Thánh đã chọn bản dịch",
                        ClaudeTranslator.providerName),
                    hasKey: hasAnthropicKey, showsDivider: true
                ) {
                    controller.askKey(name: "anthropic", title: String(localized: "Khoá Anthropic (dịch bằng Claude)"))
                }
                connectionRow(.translation, hasKey: hasAnthropicKey)
            }
            if let total = InterpretationCostEstimate.totalUSDPerHour(
                recognition: recognitionPerHour, translation: controller.measuredTranslationUSDPerHour)
            {
                Text(verbatim: UIText.s("Cộng hai dịch vụ: khoảng %@ USD mỗi giờ phiên dịch", Self.usd(total)))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .help(Text("Số ước, không phải hoá đơn: chưa gồm thuế, mức miễn phí hay giảm giá của tài khoản"))
            }
            SectionHeader(
                title: "Gợi ý Kinh Thánh", systemImage: "book",
                detail: "Nghe câu Kinh Thánh được đọc và gợi ý thẻ để bạn bấm.")
            SettingsGroup {
                SettingsRow(
                    title: "Gợi ý cả khi Mục sư diễn ý (dùng AI)", detail: paraphraseDetail, showsDivider: false
                ) {
                    Toggle(isOn: paraphraseBinding) { Text("Gợi ý khi diễn ý") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(hasAnthropicKey == false && !controller.suggestParaphrase)
                }
            }
            SectionHeader(
                title: "Lời buổi nhóm", systemImage: "text.quote", detail: "Bản chữ của buổi nhóm, lưu trên máy này.")
            SettingsGroup {
                SettingsRow(
                    title: "Lưu lời buổi nhóm",
                    detail:
                        String(
                            localized:
                                "Ghi lời gốc và bản dịch có mốc giờ vào Tài liệu › TrinhChieu › Phiên dịch, để xuất phụ đề .srt, .vtt hay văn bản song ngữ"
                        ),
                    showsDivider: false
                ) {
                    HStack(spacing: 10) {
                        Button {
                            if let folder = TranscriptLog.folder {
                                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                                FilePicker.revealInFinder(folder)
                            }
                        } label: {
                            Text("Mở thư mục")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        Toggle(isOn: saveTranscriptBinding) { Text("Lưu lời buổi nhóm") }
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }
        }
        .onAppear { devices = AudioDevices.inputs() }
        .task(id: controller.keysRevision) {
            checks = [:]
            hasAnthropicKey = await KeychainSecrets.value("anthropic") != nil
            hasGeminiKey = await KeychainSecrets.value("gemini") != nil
        }
        .onDisappear { stopTest() }
    }

    private var isListening: Bool { controller.isRunning || controller.listensOnly }

    /// Một dịch vụ (TP.4m mục 1): tên nhà cung cấp trong dòng mô tả; khoá đã lưu chỉ hiện "Đã lưu" và nút "Thay khoá",
    /// không bao giờ hiện lại khoá.
    private func serviceRow(
        title: String, detail: String, hasKey: Bool?, showsDivider: Bool, setKey: @escaping () -> Void
    ) -> some View {
        SettingsRow(title: "", verbatimTitle: title, detail: detail, showsDivider: showsDivider) {
            HStack(spacing: 8) {
                if let hasKey {
                    Lamp(style: hasKey ? .steady(Palette.ok) : .idle)
                    Text(verbatim: hasKey ? String(localized: "Đã lưu") : String(localized: "Chưa có khoá"))
                        .font(Typography.caption)
                        .foregroundStyle(hasKey ? Palette.text2 : Palette.text3)
                }
                Button {
                    setKey()
                } label: {
                    Text(verbatim: hasKey == true ? String(localized: "Thay khoá…") : String(localized: "Đặt khoá…"))
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            // Không cho bố trí bóp nút ("Đặt kho…", "Set Ke…", Mac Studio 30/12): phần mô tả bên trái xuống dòng.
            .fixedSize()
        }
    }

    private var recognitionPerHour: Double? {
        InterpretationCostEstimate.recognitionUSDPerHour(model: GeminiLiveMessages.defaultModel)
    }

    nonisolated static func usd(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }

    /// Hàng "Kết nối" dưới mỗi dịch vụ (mẫu TP.4m): ước chi phí mỗi giờ ở dòng mô tả, kết quả kiểm và nút bên phải.
    private func connectionRow(_ service: InterpretationService, hasKey: Bool?) -> some View {
        let result = checks[service]
        let isChecking = checking.contains(service)
        return SettingsRow(
            title: "Trạng thái kết nối", detail: connectionDetail(service, hasKey: hasKey, result: result),
            detailColor: result == .keyRejected ? Palette.warn : Palette.text3, showsDivider: false
        ) {
            HStack(spacing: 8) {
                Lamp(style: isChecking ? .breathing(Palette.text3) : Self.lamp(result))
                Text(verbatim: isChecking ? String(localized: "Đang kiểm…") : Self.resultText(result))
                    .font(Typography.caption)
                    .foregroundStyle(result == nil || isChecking ? Palette.text3 : Palette.text2)
                    .help(Text(service == .speech ? speechCostHelp : translationCostHelp))
                Button {
                    runCheck(service)
                } label: {
                    Text("Kiểm tra kết nối")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(isChecking || hasKey != true)
            }
            .fixedSize()
        }
    }

    private var speechCostHelp: String {
        UIText.s(
            "Giá Gemini 3.5 Transcribe Live của Google, khoảng 0,009 USD mỗi phút tiếng, tra ngày %@. Tiếng gửi liên tục khi phiên dịch bật. Chưa gồm thuế, mức miễn phí hay giảm giá của tài khoản",
            InterpretationCostEstimate.recognitionPriceCheckedOn)
    }

    private var translationCostHelp: String {
        String(
            localized:
                "Tính từ token thật của buổi phiên dịch gần nhất dài từ 10 phút; buổi nói nhiều thì tốn hơn. Chưa gồm thuế hay giảm giá của tài khoản"
        )
    }

    private func connectionDetail(_ service: InterpretationService, hasKey: Bool?, result: ServiceCheckResult?)
        -> String
    {
        if result == .keyRejected {
            return String(localized: "Kiểm tra lại khoá trong trang quản lý của dịch vụ rồi dán lại")
        }
        if hasKey == false { return String(localized: "Đặt khoá rồi bấm Kiểm tra kết nối") }
        switch service {
        case .speech:
            guard let perHour = recognitionPerHour else { return String(localized: "Chưa có giá cho model này") }
            return UIText.s("Ước chi phí: khoảng %@ USD mỗi giờ, theo bảng giá của Google", Self.usd(perHour))
        case .translation:
            guard let perHour = controller.measuredTranslationUSDPerHour else {
                return String(localized: "Ước chi phí hiện sau buổi phiên dịch đầu tiên dài từ 10 phút")
            }
            return UIText.s("Ước chi phí: khoảng %@ USD mỗi giờ, theo buổi gần nhất", Self.usd(perHour))
        }
    }

    static func lamp(_ result: ServiceCheckResult?) -> Lamp.Style {
        switch result {
        case nil, .missingKey: .idle
        case .connected: .steady(Palette.ok)
        case .keyRejected: .steady(Palette.warn)
        case .offline, .noResponse: .steady(Palette.late)
        }
    }

    nonisolated static func resultText(_ result: ServiceCheckResult?) -> String {
        switch result {
        case nil: String(localized: "Chưa kiểm")
        case .connected(let latency):
            UIText.s("Đã kết nối · trễ %@ ms", Int(saturating: (latency * 1000).rounded()).formatted())
        case .missingKey: String(localized: "Chưa có khoá")
        case .keyRejected: String(localized: "Khoá bị từ chối")
        case .offline: String(localized: "Không có mạng")
        case .noResponse: String(localized: "Dịch vụ không trả lời")
        }
    }

    private func runCheck(_ service: InterpretationService) {
        guard !checking.contains(service) else { return }
        checking.insert(service)
        Task {
            let result = await controller.checkConnection(service: service)
            checks[service] = result
            checking.remove(service)
        }
    }

    private var paraphraseBinding: Binding<Bool> {
        Binding(get: { controller.suggestParaphrase }, set: { controller.suggestParaphrase = $0 })
    }

    private var paraphraseDetail: String {
        if hasAnthropicKey == false { return String(localized: "Cần khoá Anthropic: đặt ở Dịch vụ › Dịch") }
        return String(
            localized: """
                Chỉ câu có dấu hiệu nhắc Kinh Thánh mới được gửi tới Claude để đoán câu, tối đa 120 lần mỗi giờ, \
                dưới vài nghìn đồng mỗi buổi. Thẻ gợi ý ghi nhãn \"Diễn ý\". Có hiệu lực từ lần Bật nghe kế tiếp.
                """)
    }

    private var saveTranscriptBinding: Binding<Bool> {
        Binding(get: { controller.saveTranscript }, set: { controller.saveTranscript = $0 })
    }

    private var levelDetail: String {
        if let testNote { return testNote }
        if isListening { return String(localized: "Đang nghe: nói vào micro bục giảng, vạch phải lên tới giữa") }
        return String(localized: "Bấm Thử rồi nói vào micro bục giảng. Chỉ đo mức âm, không gửi tiếng đi đâu")
    }

    private func toggleTest() {
        if tester != nil {
            stopTest()
            return
        }
        testNote = nil
        let capture = MicrophoneCapture(input: controller.captureInput)
        testRun &+= 1
        let run = testRun
        tester = Task {
            defer {
                capture.stop()
                // E24: lần thử cũ kết thúc muộn không xoá lần thử mới.
                if testRun == run {
                    testLevel = 0
                    tester = nil
                }
            }
            guard await MicrophoneCapture.requestAccess() else {
                if testRun == run {
                    testNote = String(
                        localized: "Chưa được phép dùng micrô (Cài đặt hệ thống › Quyền riêng tư › Micrô)")
                }
                return
            }
            guard await capture.start() else {
                if testRun == run { testNote = String(localized: "Không mở được thiết bị này") }
                return
            }
            // Hết 5 giây thì dừng thu, dòng mẫu kết thúc kể cả khi thiết bị không gửi gì.
            let deadline = Task {
                try? await Task.sleep(for: .seconds(5))
                capture.stop()
            }
            defer { deadline.cancel() }
            var loudest: Int16 = 0
            for await samples in capture.samples {
                if Task.isCancelled { break }
                let peak = InterpretationController.peak(of: samples)
                loudest = max(loudest, peak)
                testLevel = Double(peak) / Double(Int16.max)
            }
            let name = capture.status.deviceName
            guard testRun == run, !Task.isCancelled else { return }
            testNote =
                loudest == 0
                ? UIText.s("\"%@\" không có tiếng ở kênh này: kiểm bàn trộn hoặc chọn kênh khác", "\(name)")
                : UIText.s("Có tiếng từ \"%@\"", "\(name)")
        }
    }

    private func stopTest() {
        tester?.cancel()
        tester = nil
        testLevel = 0
    }

    private var deviceSelection: Binding<String?> {
        Binding(
            get: { controller.inputDeviceUID },
            set: { uid in
                controller.inputDeviceUID = uid
                devices = AudioDevices.inputs()
                // E20: so với số kênh thật của thiết bị vừa chọn (`channelCount` luôn chứa kênh đang chọn nên không dùng
                // được ở đây); thiết bị đang không cắm thì giữ kênh cũ.
                if let device = selectedDevice, device.channelCount > 0, controller.inputChannel >= device.channelCount
                {
                    controller.inputChannel = 0
                }
            }
        )
    }

    private var channelSelection: Binding<Int> {
        Binding(get: { min(controller.inputChannel, channelCount - 1) }, set: { controller.inputChannel = $0 })
    }

    /// Thiết bị đang chọn (hoặc thiết bị mặc định khi theo hệ thống).
    private var selectedDevice: AudioInputDevice? {
        if let uid = controller.inputDeviceUID {
            return devices.first { $0.uniqueID == uid }
        }
        guard let id = AudioDevices.defaultInputID(), let uid = AudioDevices.uniqueID(of: id) else { return nil }
        return devices.first { $0.uniqueID == uid }
    }

    private var defaultTitle: String {
        guard let id = AudioDevices.defaultInputID(), let name = AudioDevices.name(of: id) else {
            return String(localized: "Theo hệ thống")
        }
        return UIText.s("Theo hệ thống (%@)", "\(name)")
    }

    /// Thiết bị đang rút vẫn giữ kênh đã chọn trong danh sách để không mất lựa chọn.
    private var channelCount: Int {
        max(selectedDevice?.channelCount ?? 0, controller.inputChannel + 1, 1)
    }

    private func channelTitle(_ index: Int) -> String {
        guard let device = selectedDevice, index < device.channelCount else {
            return UIText.s("Kênh %@", "\(index + 1)")
        }
        return device.channelTitle(index)
    }

    /// Thiết bị đã chọn nhưng đang không cắm.
    private var missingDevice: String? {
        guard let uid = controller.inputDeviceUID else { return nil }
        return devices.contains { $0.uniqueID == uid } ? nil : uid
    }
}

/// Vạch mức âm: 12 ô, xanh tới 70%, vàng tới 90%, hồng đỏ (cảnh báo) trên đó.
struct InputLevelMeter: View {
    let level: Double
    /// Bề rộng mỗi ô; bảng Phiên dịch dùng ô hẹp cho vừa hàng Nguồn tiếng.
    var segmentWidth: CGFloat = 8

    private static let segments = 12

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Self.segments, id: \.self) { index in
                let threshold = Double(index + 1) / Double(Self.segments)
                RoundedRectangle(cornerRadius: 1)
                    .fill(level >= threshold - 0.0001 ? color(threshold) : Palette.line)
                    .frame(width: segmentWidth, height: 12)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Mức âm nguồn tiếng"))
        .accessibilityValue(Text(verbatim: UIText.s("%@ phần trăm", "\(Int((level * 100).rounded()))")))
    }

    private func color(_ threshold: Double) -> Color {
        if threshold > 0.9 { return Palette.warn }
        if threshold > 0.7 { return Palette.late }
        return Palette.ok
    }
}
