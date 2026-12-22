import Foundation

/// Dữ kiện Máy dự phòng lúc bấm "Kiểm tra" (TM.11 mục 9 điều 7). Tầng ứng dụng dựng từ tình trạng máy con; chỉ khi có máy
/// đang được đánh dấu dự phòng.
public struct PreflightStandbyFacts: Sendable, Equatable {
    public var name: String
    public var isConnected: Bool
    /// Hai máy khác bản Hệ thống, hay máy dự phòng không đọc được trạng thái buổi nhóm.
    public var isIncompatible: Bool
    /// Số tệp thư viện còn thiếu; `nil` khi chưa có báo cáo nào.
    public var missingFiles: Int?
    /// `nil` là không biết: không báo.
    public var hasAPIKeys: Bool?
    public var hasZoomBridge: Bool?
    /// Lần chuyển máy (diễn tập hay thật) gần nhất; `nil` là chưa lần nào.
    public var lastRehearsal: Date?

    public init(
        name: String, isConnected: Bool, isIncompatible: Bool = false, missingFiles: Int? = nil,
        hasAPIKeys: Bool? = nil, hasZoomBridge: Bool? = nil, lastRehearsal: Date? = nil
    ) {
        self.name = name
        self.isConnected = isConnected
        self.isIncompatible = isIncompatible
        self.missingFiles = missingFiles.map { max($0, 0) }
        self.hasAPIKeys = hasAPIKeys
        self.hasZoomBridge = hasZoomBridge
        self.lastRehearsal = lastRehearsal
    }
}

/// Một điểm cần xem về Máy dự phòng. Không điểm nào ở mức Chặn: máy dự phòng hỏng không cản buổi nhóm.
public enum PreflightStandbyIssue: Sendable, Hashable {
    /// Chưa nối.
    case offline
    /// Khác phiên bản.
    case version
    /// Còn thiếu tệp thư viện.
    case missingFiles(Int)
    /// Chưa báo tình trạng thư viện lần nào (vừa nối, hay chưa chọn thư mục).
    case libraryUnknown
    case noAPIKey
    case noZoomBridge
    /// Chưa diễn tập chuyển máy trong 30 ngày.
    case rehearsalDue

    /// Loại trong báo cáo Kiểm tra trước buổi nhóm.
    public var kind: PreflightFinding.Kind {
        switch self {
        case .offline: .standbyOffline
        case .version: .standbyVersion
        case .missingFiles: .standbyMissingFiles
        case .libraryUnknown: .standbyLibraryUnknown
        case .noAPIKey: .standbyNoAPIKey
        case .noZoomBridge: .standbyNoZoomBridge
        case .rehearsalDue: .standbyRehearsalDue
        }
    }

    public var severity: PreflightFinding.Severity {
        switch self {
        case .offline, .version, .missingFiles, .libraryUnknown: .shouldFix
        case .noAPIKey, .noZoomBridge, .rehearsalDue: .info
        }
    }
}

extension PreflightStandbyFacts {
    public static let rehearsalInterval: TimeInterval = 30 * 86_400

    /// Điểm cần xem, nặng trước. Rỗng là sẵn sàng.
    public func issues(now: Date) -> [PreflightStandbyIssue] {
        var found: [PreflightStandbyIssue] = []
        if !isConnected {
            // Mất liên lạc thì số liệu cũ không còn đáng tin: chỉ báo chưa nối.
            found.append(.offline)
        } else {
            if isIncompatible {
                found.append(.version)
            }
            if let missingFiles {
                if missingFiles > 0 {
                    found.append(.missingFiles(missingFiles))
                }
            } else {
                found.append(.libraryUnknown)
            }
            if hasAPIKeys == false {
                found.append(.noAPIKey)
            }
            if hasZoomBridge == false {
                found.append(.noZoomBridge)
            }
        }
        if lastRehearsal.map({ now.timeIntervalSince($0) > Self.rehearsalInterval }) ?? true {
            found.append(.rehearsalDue)
        }
        return found
    }
}
