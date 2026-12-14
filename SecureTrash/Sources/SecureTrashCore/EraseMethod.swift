import Foundation

public enum PassPattern: Sendable, Equatable {
    case byte(UInt8)
    case random

    public var label: String {
        switch self {
        case .byte(let value):
            return String(format: "0x%02X", value)
        case .random:
            return "Random"
        }
    }
}

public enum EraseMethod: String, CaseIterable, Identifiable, Codable, Sendable {
    case onePassRandom
    case onePassZero
    case threePassDoD
    case sevenPass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .onePassRandom:
            return "1-Pass Random"
        case .onePassZero:
            return "1-Pass Zero"
        case .threePassDoD:
            return "3-Pass DoD-Style"
        case .sevenPass:
            return "7-Pass Thorough"
        }
    }

    public var subtitle: String {
        switch self {
        case .onePassRandom:
            return "Fast single cryptographic random overwrite + full fsync + rename + unlink"
        case .onePassZero:
            return "Single zero-fill pass + full fsync + rename + unlink"
        case .threePassDoD:
            return "0x00, 0xFF, and random passes + full fsync + rename + unlink"
        case .sevenPass:
            return "7 alternating fixed and random passes + full fsync + rename + unlink"
        }
    }

    public var passes: [PassPattern] {
        switch self {
        case .onePassRandom:
            return [.random]
        case .onePassZero:
            return [.byte(0x00)]
        case .threePassDoD:
            return [.byte(0x00), .byte(0xFF), .random]
        case .sevenPass:
            return [
                .byte(0xF6),
                .byte(0x00),
                .byte(0xFF),
                .random,
                .byte(0x00),
                .byte(0xFF),
                .random
            ]
        }
    }

    public var passCount: Int { passes.count }
}
