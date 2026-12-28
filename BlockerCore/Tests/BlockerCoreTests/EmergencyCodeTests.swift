import Testing
@testable import BlockerCore

@Suite("Emergency code")
struct EmergencyCodeTests {
    @Test func randomCodeHasRightLengthAndAlphabet() {
        let code = EmergencyCode.random()
        #expect(code.value.count == 60)
        #expect(code.value.allSatisfy(EmergencyCode.alphabet.contains))
    }

    @Test func codesDiffer() {
        #expect(EmergencyCode.random() != EmergencyCode.random())
    }

    @Test func groupedInFives() {
        let code = EmergencyCode(value: "abcdefghjk")
        #expect(code.grouped == "abcde fghjk")
    }

    @Test func progress() {
        let code = EmergencyCode(value: "abcdefghjk")
        #expect(code.progress(of: "") == .init(typed: 0, firstMistake: nil, isComplete: false))
        #expect(code.progress(of: "abc") == .init(typed: 3, firstMistake: nil, isComplete: false))
        #expect(code.progress(of: "abx") == .init(typed: 3, firstMistake: 3, isComplete: false))
        #expect(code.progress(of: "abcde fghjk") == .init(typed: 10, firstMistake: nil, isComplete: true))
        #expect(code.progress(of: "ABCDEFGHJK").isComplete)
        #expect(code.progress(of: "abcdefghjkm") == .init(typed: 11, firstMistake: 11, isComplete: false))
    }
}
