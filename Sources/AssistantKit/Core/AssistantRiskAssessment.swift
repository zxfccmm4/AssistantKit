//
//  AssistantRiskAssessment.swift
//  AssistantKit
//
//  Generic risk level and approval metadata for tool execution cards.
//

import Foundation

public nonisolated enum AssistantRiskLevel: String, Codable, Comparable, CaseIterable, Hashable, Sendable {
    case readOnly = "read_only"
    case modify
    case destructive

    private var rank: Int {
        switch self {
        case .readOnly: 0
        case .modify: 1
        case .destructive: 2
        }
    }

    public static func < (lhs: AssistantRiskLevel, rhs: AssistantRiskLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    public var localizedLabel: String {
        switch self {
        case .readOnly: String(localized: "Read-only", bundle: .module)
        case .modify: String(localized: "Modify", bundle: .module)
        case .destructive: String(localized: "High Risk", bundle: .module)
        }
    }
}

public nonisolated struct AssistantRiskAssessment: Equatable, Hashable, Sendable {
    public let level: AssistantRiskLevel
    public let reasons: [String]

    public var isDestructive: Bool { level == .destructive }

    public init(level: AssistantRiskLevel, reasons: [String] = []) {
        self.level = level
        self.reasons = reasons
    }
}
