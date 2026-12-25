import Foundation

/// Giá trị đang ra của một đầu đèn, cho Sơ đồ sân khấu và ô Đèn.
public struct HeadMeter: Sendable, Hashable {
    public var ref: HeadRef
    /// Độ sáng cuối cùng (kênh độ sáng thật hoặc độ sáng ảo), sau cần tổng và Tắt đèn.
    public var intensity: Double
    /// Màu đã trộn, trước khi nhân độ sáng.
    public var color: LightColor
    public var pan: Double?
    public var tilt: Double?
}

/// Ảnh giá trị đang ra của mọi đầu đèn sau một nhịp.
public struct LightingMeter: Sendable, Hashable {
    public var heads: [HeadMeter] = []
    public init() {}
}

/// Máy đèn (TL.2 mục 1.2): biến ảnh chụp ``LightingSnapshot`` thành khung DMX. Không đọc đĩa, không chờ khoá; bảng
/// tra dựng lại ở ``update(_:)`` (ngoài đường nóng), ``render(at:)`` chỉ làm phép tính trên mảng đã cấp sẵn.
///
/// Không an toàn đa luồng: một luồng (vòng gửi) sở hữu máy.
///
/// Cách trộn (lệch đặc tả có chủ đích, xem mô tả PR TL.2): mỗi nguồn có "mức có mặt" `f` 0...1 (trễ, mờ vào, nhả).
/// Thuộc tính thường đi từ mặc định lên, mỗi nguồn theo thứ tự `(priority, activatedAt)` kéo giá trị về đích của nó
/// một đoạn `f`. Nhờ vậy nguồn bật giữa chừng bắt đầu đúng từ giá trị đang ra, không nhảy, mà máy không cần nhớ trạng
/// thái nhịp trước. Độ sáng: trong cùng mức ưu tiên lấy lớn nhất (HTP), mức cao hơn thay mức thấp.
public final class LightingEngine {
    // MARK: Bảng tra dựng ở update

    private enum KeyKind { case ltp, snap, dimmer, color }

    private struct KeyPlan {
        var kind: KeyKind
        var defaultValue: Double
    }

    private enum Role {
        case dimmer
        case emitter(LightAttribute)
        case pan, tilt, other
    }

    private struct ChannelPlan {
        var key: Int
        var role: Role
        var slot: Int
        var fineSlot: Int?
        var inverted: Bool
        var highlightValue: Double?
        /// Khoá của thuộc tính đối (tilt cho pan và ngược lại) khi đèn đổi pan, tilt.
        var swapKey: Int?
    }

    private struct EmitterSet {
        var rgb = false
        var white = false
        var amber = false
        var cmy = false
        var warmCool = false
    }

    private struct HeadPlan {
        var ref: HeadRef
        var colorKey: Int?
        var dimmerKey: Int?
        var virtualDimmerKey: Int?
        var panKey: Int?
        var tiltKey: Int?
        var redKey: Int?
        var greenKey: Int?
        var blueKey: Int?
        var emitters: EmitterSet
        var channels: [ChannelPlan]
        var highlighted = false
    }

    private struct FixturePlan {
        var frame: Int
        var keepsOnBlackout: Bool
        var invertPan: Bool
        var invertTilt: Bool
        var heads: [HeadPlan]
    }

    private var revision: UInt64?
    private var keys: [KeyPlan] = []
    private var fixtures: [FixturePlan] = []
    private var sourceIDs: [UUID] = []
    private var sources: [ActiveSource] = []
    /// Chỉ số nguồn theo `(priority, activatedAt)` tăng dần.
    private var order: [Int] = []
    /// `sourceLevels[s * keys.count + k]`, `NaN` là nguồn không đặt khoá này.
    private var sourceLevels: [Double] = []
    private var sourceColors: [LightColor?] = []
    private var grandMaster: Double = 1
    private var blackout = false
    private var highlighted: Set<HeadRef> = []

    // MARK: Bộ đệm dùng lại mỗi nhịp

    private var factors: [Double] = []
    private var resolved: [Double] = []
    private var resolvedColor: [LightColor] = []
    private var keySet: [Bool] = []
    private var frames: [UniverseFrame] = []

    /// Giá trị đang ra của từng đầu sau nhịp gần nhất.
    public private(set) var meter = LightingMeter()
    /// Nguồn đã nhả xong ở nhịp gần nhất; bộ điều phối gỡ chúng khỏi ảnh chụp.
    public private(set) var finishedReleases: [UUID] = []
    /// Đã nhận ảnh chụp nào chưa.
    public var hasSnapshot: Bool { revision != nil }

    public init() {}

    /// Nhận ảnh chụp mới. Dựng lại bảng tra khi `revision` đổi; cùng `revision` thì chỉ đổi cần tổng, Tắt đèn, làm nổi.
    public func update(_ snapshot: LightingSnapshot) {
        grandMaster = unitClamp(snapshot.grandMaster)
        blackout = snapshot.blackout
        if snapshot.revision != revision {
            revision = snapshot.revision
            buildPlan(rig: snapshot.rig, profiles: snapshot.profiles)
            buildSources(snapshot.sources, rig: snapshot.rig)
            highlighted = []
        }
        if snapshot.highlighted != highlighted {
            highlighted = snapshot.highlighted
            for f in fixtures.indices {
                for h in fixtures[f].heads.indices {
                    let ref = fixtures[f].heads[h].ref
                    fixtures[f].heads[h].highlighted =
                        highlighted.contains(ref) || highlighted.contains(HeadRef(fixtureID: ref.fixtureID))
                }
            }
        }
    }

    /// Các Đường DMX máy đang dựng khung, tăng dần.
    public var universes: [Int] { frames.map(\.universe) }

    /// Dựng khung cho thời điểm `now` (giây, đồng hồ đơn điệu của vòng gửi).
    public func render(at now: Double) -> [UniverseFrame] {
        let time = finiteOrZero(now)
        computeFactors(at: time)
        resolveKeys()
        writeFrames()
        return frames
    }

    // MARK: Dựng bảng tra

    private func buildPlan(rig: LightRig, profiles: [UUID: FixtureProfile]) {
        keys = []
        fixtures = []
        var keyIndex: [AttributeKey: Int] = [:]
        func key(_ attributeKey: AttributeKey, _ kind: KeyKind, _ defaultValue: Double) -> Int {
            if let existing = keyIndex[attributeKey] { return existing }
            keys.append(KeyPlan(kind: kind, defaultValue: unitClamp(defaultValue)))
            keyIndex[attributeKey] = keys.count - 1
            return keys.count - 1
        }
        let universeList = rig.universes
        frames = universeList.map { UniverseFrame(universe: $0) }
        let frameIndex = Dictionary(universeList.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

        for fixture in rig.fixtures {
            guard let address = fixture.address, let frame = frameIndex[address.universe],
                let mode = profiles[fixture.profileID]?.mode(fixture.modeID)
            else { continue }
            let base = address.channel - 1
            guard base + mode.channelCount <= 512 else { continue }
            // Đầu logic: `nil` cho kênh của cả đèn, rồi từng đầu có kênh riêng.
            var headOrder: [Int?] = []
            for channel in mode.channels where !headOrder.contains(channel.head) {
                headOrder.append(channel.head)
            }
            let fixtureHasDimmer = mode.channels.contains { $0.head == nil && $0.attribute == .dimmer }
            var heads: [HeadPlan] = []
            for head in headOrder {
                let channels = mode.channels.filter {
                    $0.head == head && $0.offset >= 0 && $0.offset < mode.channelCount
                }
                var emitters = EmitterSet()
                for channel in channels {
                    switch channel.attribute {
                    case .red, .green, .blue: emitters.rgb = true
                    case .white: emitters.white = true
                    case .amber: emitters.amber = true
                    case .cyan, .magenta, .yellow: emitters.cmy = true
                    case .warmWhite, .coolWhite: emitters.warmCool = true
                    default: break
                    }
                }
                let hasEmitters = emitters.rgb || emitters.cmy || emitters.warmCool || emitters.white || emitters.amber
                let ref = HeadRef(fixtureID: fixture.id, head: head)
                var plan = HeadPlan(ref: ref, emitters: emitters, channels: [])
                if hasEmitters {
                    plan.colorKey = key(AttributeKey(fixtureID: fixture.id, head: head, attribute: .color), .color, 0)
                    let headHasDimmer = channels.contains { $0.attribute == .dimmer }
                    if !headHasDimmer && !fixtureHasDimmer {
                        plan.virtualDimmerKey = key(
                            AttributeKey(fixtureID: fixture.id, head: head, attribute: .dimmer), .dimmer, 1)
                    }
                }
                for channel in channels {
                    let kind: KeyKind =
                        channel.attribute == .dimmer ? .dimmer : (channel.snaps ? .snap : .ltp)
                    let k = key(
                        AttributeKey(fixtureID: fixture.id, head: head, attribute: channel.attribute), kind,
                        channel.defaultValue)
                    let role: Role
                    switch channel.attribute {
                    case .dimmer:
                        role = .dimmer
                        plan.dimmerKey = k
                    case .pan:
                        role = .pan
                        plan.panKey = k
                    case .tilt:
                        role = .tilt
                        plan.tiltKey = k
                    case .red, .green, .blue, .white, .amber, .cyan, .magenta, .yellow, .warmWhite, .coolWhite:
                        role = .emitter(channel.attribute)
                    default:
                        role = .other
                    }
                    if channel.attribute == .red { plan.redKey = k }
                    if channel.attribute == .green { plan.greenKey = k }
                    if channel.attribute == .blue { plan.blueKey = k }
                    let fine = channel.fineOffset.flatMap { $0 >= 0 && $0 < mode.channelCount ? base + $0 : nil }
                    plan.channels.append(
                        ChannelPlan(
                            key: k, role: role, slot: base + channel.offset, fineSlot: fine,
                            inverted: channel.inverted, highlightValue: channel.highlightValue, swapKey: nil))
                }
                if fixture.swapPanTilt, let pan = plan.panKey, let tilt = plan.tiltKey {
                    for index in plan.channels.indices {
                        switch plan.channels[index].role {
                        case .pan: plan.channels[index].swapKey = tilt
                        case .tilt: plan.channels[index].swapKey = pan
                        default: break
                        }
                    }
                }
                heads.append(plan)
            }
            // Đầu chưa có kênh độ sáng riêng dùng kênh độ sáng của cả đèn (nếu có) cho Sơ đồ sân khấu.
            if let fixtureDimmer = heads.first(where: { $0.ref.head == nil })?.dimmerKey {
                for index in heads.indices where heads[index].dimmerKey == nil {
                    heads[index].dimmerKey = fixtureDimmer
                }
            }
            fixtures.append(
                FixturePlan(
                    frame: frame, keepsOnBlackout: fixture.keepsOnBlackout, invertPan: fixture.invertPan,
                    invertTilt: fixture.invertTilt, heads: heads))
        }
        resolved = keys.map(\.defaultValue)
        resolvedColor = [LightColor](repeating: .black, count: keys.count)
        keySet = [Bool](repeating: false, count: keys.count)
        meter.heads = fixtures.flatMap { fixture in
            fixture.heads.map { HeadMeter(ref: $0.ref, intensity: 0, color: .black, pan: nil, tilt: nil) }
        }
        keyLookup = keyIndex
    }

    private var keyLookup: [AttributeKey: Int] = [:]

    private func buildSources(_ list: [ActiveSource], rig: LightRig) {
        sources = list
        sourceIDs = list.map(\.id)
        order = list.indices.sorted { a, b in
            let left = list[a]
            let right = list[b]
            if left.priority != right.priority { return left.priority < right.priority }
            let leftTime = finiteOrZero(left.activatedAt)
            let rightTime = finiteOrZero(right.activatedAt)
            if leftTime != rightTime { return leftTime < rightTime }
            return a < b
        }
        let count = keys.count
        sourceLevels = [Double](repeating: .nan, count: list.count * count)
        sourceColors = [LightColor?](repeating: nil, count: list.count * count)
        for (s, source) in list.enumerated() {
            for (attributeKey, value) in source.values {
                // Giá trị đặt cho cả đèn áp cho mọi đầu chưa có giá trị riêng.
                var targets: [Int] = []
                if let exact = keyLookup[attributeKey] { targets.append(exact) }
                if attributeKey.head == nil {
                    for (candidate, index) in keyLookup
                    where candidate.fixtureID == attributeKey.fixtureID && candidate.head != nil
                        && candidate.attribute == attributeKey.attribute
                    {
                        let exact = AttributeKey(
                            fixtureID: candidate.fixtureID, head: candidate.head, attribute: candidate.attribute)
                        if source.values[exact] == nil { targets.append(index) }
                    }
                }
                for k in targets {
                    switch (value, keys[k].kind) {
                    case (.color(let color), .color):
                        sourceColors[s * count + k] = color.sanitized
                    case (.level(let level), .ltp), (.level(let level), .snap), (.level(let level), .dimmer):
                        sourceLevels[s * count + k] = unitClamp(level)
                    default:
                        // Thuộc tính đèn không có, hay sai loại giá trị: bỏ qua.
                        break
                    }
                }
            }
        }
        factors = [Double](repeating: 0, count: list.count)
        finishedReleases = []
        finishedReleases.reserveCapacity(list.count)
    }

    // MARK: Đường nóng

    private func computeFactors(at now: Double) {
        finishedReleases.removeAll(keepingCapacity: true)
        for s in sources.indices {
            factors[s] = sources[s].presence(at: now)
            if sources[s].isFinished(at: now) { finishedReleases.append(sourceIDs[s]) }
        }
    }

    private func resolveKeys() {
        let count = keys.count
        let sourceCount = order.count
        for k in 0..<count {
            let plan = keys[k]
            switch plan.kind {
            case .ltp, .snap:
                var value = plan.defaultValue
                var set = false
                for s in order {
                    let target = sourceLevels[s * count + k]
                    // Nguồn chưa có mặt hoặc đã nhả hết coi như vắng (TL.3: dọn nó đi không đổi byte nào).
                    if target.isNaN || factors[s] <= 0 { continue }
                    set = true
                    let f = factors[s]
                    if plan.kind == .snap {
                        if f > 0 { value = target }
                    } else {
                        value = lerp(value, target, f)
                    }
                }
                resolved[k] = value
                keySet[k] = set
            case .dimmer:
                var value = plan.defaultValue
                var set = false
                var i = 0
                while i < sourceCount {
                    let priority = sources[order[i]].priority
                    // HTP kiểu bàn đèn trong cùng mức ưu tiên: mỗi nguồn góp `mức × f` (tính từ 0), nhóm có mặt
                    // F = max f, đích nhóm H = max(mức × f) / F, rồi mờ từ giá trị nền về H theo F. Một nguồn: đúng
                    // lerp(nền, mức, f). Có mặt đủ: đúng HTP. Nguồn mới (f ≈ 0) góp ≈ 0 nên không làm kết quả nhảy.
                    var presence = 0.0
                    var highest = 0.0
                    var highestLevel = 0.0
                    var highestFactor = 0.0
                    var anyPresent = false
                    while i < sourceCount, sources[order[i]].priority == priority {
                        let s = order[i]
                        let target = sourceLevels[s * count + k]
                        // Nguồn vắng (f = 0) không giữ HTP ở giá trị nền.
                        if !target.isNaN && factors[s] > 0 {
                            set = true
                            let f = factors[s]
                            let level = target * unitClamp(sources[s].level)
                            presence = max(presence, f)
                            if level * f > highest || !anyPresent {
                                highest = level * f
                                highestLevel = level
                                highestFactor = f
                            }
                            anyPresent = true
                        }
                        i += 1
                    }
                    if anyPresent {
                        // Nguồn thắng cũng là nguồn có mặt nhiều nhất thì dùng thẳng mức của nó (tránh lệch làm tròn).
                        let groupTarget = highestFactor == presence ? highestLevel : min(1, highest / presence)
                        value = lerp(value, groupTarget, presence)
                    }
                }
                resolved[k] = value
                keySet[k] = set
            case .color:
                var color = LightColor.black
                var set = false
                for s in order {
                    guard let target = sourceColors[s * count + k], factors[s] > 0 else { continue }
                    set = true
                    color = LightColor.mix(color, target, factors[s])
                }
                resolvedColor[k] = color
                keySet[k] = set
            }
        }
    }

    /// Giá trị các bộ phát màu của một đầu từ màu trộn.
    private struct Emitted {
        var red = 0.0, green = 0.0, blue = 0.0, white = 0.0, amber = 0.0
        var cyan = 0.0, magenta = 0.0, yellow = 0.0, warmWhite = 0.0, coolWhite = 0.0

        init() {}

        init(_ color: LightColor, _ set: EmitterSet) {
            var r = color.red
            var g = color.green
            var b = color.blue
            if set.white {
                if let w = color.white {
                    white = w
                } else {
                    let w = min(r, g, b)
                    white = w
                    r -= w
                    g -= w
                    b -= w
                }
            }
            if set.amber {
                // Hổ phách ≈ đỏ cộng nửa lục: lấy phần chung rồi trừ khỏi đỏ và lục.
                let a = max(0, min(r, g * 2))
                amber = a
                r -= a
                g = max(0, g - a / 2)
            }
            red = r
            green = g
            blue = b
            cyan = 1 - color.red
            magenta = 1 - color.green
            yellow = 1 - color.blue
            if set.warmCool {
                let luminance = max(color.red, color.green, color.blue)
                let cool = unitClamp((color.blue - color.red + 1) / 2)
                let warmPart = 1 - cool
                let peak = max(warmPart, cool)
                warmWhite = peak > 0 ? luminance * warmPart / peak : 0
                coolWhite = peak > 0 ? luminance * cool / peak : 0
            }
        }

        func value(for attribute: LightAttribute) -> Double {
            switch attribute {
            case .red: return red
            case .green: return green
            case .blue: return blue
            case .white: return white
            case .amber: return amber
            case .cyan: return cyan
            case .magenta: return magenta
            case .yellow: return yellow
            case .warmWhite: return warmWhite
            case .coolWhite: return coolWhite
            default: return 0
            }
        }
    }

    private func applyMasters(_ value: Double, keeps: Bool) -> Double {
        if blackout && !keeps { return 0 }
        return value * grandMaster
    }

    private func writeFrames() {
        for index in frames.indices {
            frames[index].slots.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        }
        var meterIndex = 0
        for fixture in fixtures {
            for head in fixture.heads {
                let colorSet = head.colorKey.map { keySet[$0] } ?? false
                let color = head.colorKey.map { resolvedColor[$0] } ?? .black
                let emitted = colorSet ? Emitted(color, head.emitters) : Emitted()
                var virtual = 1.0
                if let k = head.virtualDimmerKey {
                    virtual = head.highlighted ? 1 : resolved[k]
                    virtual = applyMasters(virtual, keeps: fixture.keepsOnBlackout)
                }
                var pan: Double?
                var tilt: Double?
                for channel in head.channels {
                    var value: Double
                    switch channel.role {
                    case .dimmer:
                        value = head.highlighted ? 1 : resolved[channel.key]
                        value = applyMasters(value, keeps: fixture.keepsOnBlackout)
                    case .emitter(let attribute):
                        if colorSet && !keySet[channel.key] {
                            value = emitted.value(for: attribute)
                        } else {
                            value = resolved[channel.key]
                        }
                        if head.highlighted, let highlight = channel.highlightValue { value = highlight }
                        if head.virtualDimmerKey != nil {
                            // D27: kính lọc CMY trừ màu: tối là lọc hết cỡ, không phải mở hết (trắng).
                            switch attribute {
                            case .cyan, .magenta, .yellow: value = 1 - (1 - value) * virtual
                            default: value *= virtual
                            }
                        }
                    case .pan, .tilt:
                        value = resolved[channel.swapKey ?? channel.key]
                        if head.highlighted, let highlight = channel.highlightValue { value = highlight }
                        if case .pan = channel.role {
                            if fixture.invertPan { value = 1 - value }
                            pan = value
                        } else {
                            if fixture.invertTilt { value = 1 - value }
                            tilt = value
                        }
                    case .other:
                        value = resolved[channel.key]
                        if head.highlighted, let highlight = channel.highlightValue { value = highlight }
                    }
                    value = unitClamp(value)
                    if channel.inverted { value = 1 - value }
                    write(value, frame: fixture.frame, slot: channel.slot, fine: channel.fineSlot)
                }
                // Ảnh giá trị cho Sơ đồ sân khấu.
                var intensity = virtual
                if head.virtualDimmerKey == nil {
                    if let k = head.dimmerKey {
                        intensity = applyMasters(head.highlighted ? 1 : resolved[k], keeps: fixture.keepsOnBlackout)
                    } else {
                        intensity = applyMasters(1, keeps: fixture.keepsOnBlackout)
                    }
                }
                var shown = color
                if !colorSet {
                    shown = LightColor(
                        red: head.redKey.map { resolved[$0] } ?? 0, green: head.greenKey.map { resolved[$0] } ?? 0,
                        blue: head.blueKey.map { resolved[$0] } ?? 0)
                }
                if meterIndex < meter.heads.count {
                    meter.heads[meterIndex].intensity = unitClamp(intensity)
                    meter.heads[meterIndex].color = shown
                    meter.heads[meterIndex].pan = pan
                    meter.heads[meterIndex].tilt = tilt
                }
                meterIndex += 1
            }
        }
    }

    private func write(_ value: Double, frame: Int, slot: Int, fine: Int?) {
        guard slot >= 0, slot < 512 else { return }
        if let fine, fine >= 0, fine < 512 {
            let raw = Int((value * 65_535).rounded())
            frames[frame].slots[slot] = UInt8(truncatingIfNeeded: raw >> 8)
            frames[frame].slots[fine] = UInt8(truncatingIfNeeded: raw & 0xFF)
        } else {
            frames[frame].slots[slot] = UInt8(truncatingIfNeeded: Int((value * 255).rounded()))
        }
    }
}
