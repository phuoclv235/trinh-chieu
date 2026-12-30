import AppKit

/// Chuyển động của lưới trang khi chuỗi trang của cùng một bài đổi thứ tự: sửa thứ tự hát trên dải chip, bật tắt
/// "Chiếu theo thứ tự" (Phuoc 2026-12-30, mẫu `design/song-order-chips.html`). Thẻ còn lại trượt từ chỗ cũ về chỗ
/// mới, thẻ mới hiện dần, thẻ bị bỏ mờ đi tại chỗ. Gắn theo từng thẻ, không theo nút đoạn. Chỉ ở màn điều khiển: đầu
/// ra không đổi. Máy bật Giảm chuyển động thì lưới đổi ngay.
@MainActor enum SlideGridMotion {
    static let duration: CFTimeInterval = 0.32
    static let timing = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)

    /// Ảnh và khung của các thẻ đang thấy, theo khoá lần xuất hiện.
    struct Snapshot {
        var frames: [String: NSRect] = [:]
        var images: [String: CGImage] = [:]
    }

    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Khoá của từng thẻ: mã trang và lần xuất hiện thứ mấy của trang đó (điệp khúc hát ba lần là ba khoá).
    static func keys(_ slideIDs: [UUID]) -> [String] {
        var seen: [UUID: Int] = [:]
        return slideIDs.map { id in
            let count = (seen[id] ?? 0) + 1
            seen[id] = count
            return "\(id.uuidString)#\(count)"
        }
    }

    static func capture(_ collectionView: NSCollectionView, keys: [String]) -> Snapshot {
        var snapshot = Snapshot()
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard keys.indices.contains(indexPath.item), let item = collectionView.item(at: indexPath) else {
                continue
            }
            let view = item.view
            let key = keys[indexPath.item]
            snapshot.frames[key] = view.frame
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                snapshot.images[key] = rep.cgImage
            }
        }
        return snapshot
    }

    /// Gọi ngay sau `reloadData()`: dựng bố cục mới rồi chạy chuyển động từ `snapshot`.
    static func animate(_ collectionView: NSCollectionView, keys: [String], from snapshot: Snapshot) {
        guard !snapshot.frames.isEmpty else { return }
        collectionView.layoutSubtreeIfNeeded()
        var present = Set<String>()
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard keys.indices.contains(indexPath.item), let item = collectionView.item(at: indexPath) else {
                continue
            }
            let key = keys[indexPath.item]
            present.insert(key)
            let view = item.view
            view.wantsLayer = true
            guard let layer = view.layer else { continue }
            if let old = snapshot.frames[key] {
                let dx = old.midX - view.frame.midX
                let dy = old.midY - view.frame.midY
                guard abs(dx) > 0.5 || abs(dy) > 0.5 else { continue }
                // Cộng dồn vào vị trí thật: thẻ đã ở chỗ mới, chỉ phần hiện ra trượt từ chỗ cũ về.
                let slide = CABasicAnimation(keyPath: "position")
                slide.isAdditive = true
                slide.fromValue = NSValue(point: NSPoint(x: dx, y: dy))
                slide.toValue = NSValue(point: .zero)
                slide.duration = duration
                slide.timingFunction = timing
                layer.add(slide, forKey: "songOrderSlide")
            } else {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = duration * 0.8
                fade.beginTime = CACurrentMediaTime() + duration * 0.35
                fade.fillMode = .backwards
                fade.timingFunction = timing
                layer.add(fade, forKey: "songOrderFade")
            }
        }
        fadeOutRemoved(in: collectionView, snapshot: snapshot, present: Set(keys))
    }

    /// Thẻ không còn trong chuỗi mới: ảnh chụp của nó mờ đi và thu nhẹ tại chỗ cũ rồi gỡ.
    private static func fadeOutRemoved(in collectionView: NSCollectionView, snapshot: Snapshot, present: Set<String>) {
        collectionView.wantsLayer = true
        guard let host = collectionView.layer else { return }
        for (key, frame) in snapshot.frames where !present.contains(key) {
            guard let image = snapshot.images[key] else { continue }
            let ghost = CALayer()
            ghost.contents = image
            ghost.frame = frame
            ghost.zPosition = 10
            host.addSublayer(ghost)
            CATransaction.begin()
            CATransaction.setCompletionBlock { ghost.removeFromSuperlayer() }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1
            shrink.toValue = 0.9
            let group = CAAnimationGroup()
            group.animations = [fade, shrink]
            group.duration = duration * 0.7
            group.timingFunction = CAMediaTimingFunction(name: .easeIn)
            group.fillMode = .forwards
            group.isRemovedOnCompletion = false
            ghost.add(group, forKey: "songOrderRemove")
            CATransaction.commit()
        }
    }
}
