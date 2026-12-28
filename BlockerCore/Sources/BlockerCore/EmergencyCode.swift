/// The random code typed to end a block early.
public struct EmergencyCode: Equatable, Sendable {
    /// Lowercase letters and digits, minus look-alikes (0/o, 1/l/i).
    public static let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
    public static let length = 60

    public let value: String

    public init(value: String) { self.value = value }

    public static func random<G: RandomNumberGenerator>(using generator: inout G) -> EmergencyCode {
        EmergencyCode(value: String((0..<length).map { _ in alphabet.randomElement(using: &generator)! }))
    }

    public static func random() -> EmergencyCode {
        var g = SystemRandomNumberGenerator()
        return random(using: &g)
    }

    /// Shown in groups of five so it's easier to keep your place.
    public var grouped: String {
        stride(from: 0, to: value.count, by: 5).map { i in
            let start = value.index(value.startIndex, offsetBy: i)
            return String(value[start..<value.index(start, offsetBy: min(5, value.count - i))])
        }.joined(separator: " ")
    }

    public struct Progress: Equatable, Sendable {
        /// Characters typed so far (spaces ignored).
        public let typed: Int
        /// 1-based position of the first wrong character, if any.
        public let firstMistake: Int?
        public let isComplete: Bool
    }

    /// Compares typed text with the code, ignoring spaces and case.
    public func progress(of typed: String) -> Progress {
        let input = Array(typed.lowercased().filter { !$0.isWhitespace })
        let code = Array(value)
        let mistake = input.indices.first { $0 >= code.count || input[$0] != code[$0] }
        return Progress(typed: input.count,
                        firstMistake: mistake.map { $0 + 1 },
                        isComplete: mistake == nil && input.count == code.count)
    }
}
