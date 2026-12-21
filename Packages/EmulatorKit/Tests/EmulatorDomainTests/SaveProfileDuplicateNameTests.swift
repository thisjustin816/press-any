import EmulatorDomain
import Testing

struct SaveProfileDuplicateNameTests {
    @Test("a copy is numbered instead of nesting Copy")
    func copiesAreNumbered() {
        #expect(SaveProfileNaming.duplicateName(of: "Main", existing: ["Main"]) == "Main Copy")
        #expect(SaveProfileNaming.duplicateName(of: "Main", existing: ["Main", "Main Copy"]) == "Main Copy 2")
        #expect(SaveProfileNaming.duplicateName(of: "Main Copy", existing: ["Main", "Main Copy"]) == "Main Copy 2")
        #expect(SaveProfileNaming.duplicateName(of: "Main Copy 2", existing: ["Main", "Main Copy", "Main Copy 2"])
            == "Main Copy 3")
    }

    @Test("a name that only looks like a copy keeps its words")
    func otherEndingsStay() {
        #expect(SaveProfileNaming.duplicateName(of: "Copy", existing: []) == "Copy Copy")
        #expect(SaveProfileNaming.duplicateName(of: "Main Copycat", existing: []) == "Main Copycat Copy")
        #expect(SaveProfileNaming.duplicateName(of: "Main Copy B", existing: []) == "Main Copy B Copy")
    }

    @Test("an available name is numbered from 2")
    func availableNames() {
        #expect(SaveProfileNaming.availableName("New Save", existing: []) == "New Save")
        #expect(SaveProfileNaming.availableName("New Save", existing: ["New Save", "New Save 2"]) == "New Save 3")
    }
}
