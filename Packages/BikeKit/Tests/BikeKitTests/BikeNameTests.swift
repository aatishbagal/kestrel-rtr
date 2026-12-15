import Testing
@testable import BikeKit

@Suite struct BikeNameTests {
    @Test func keepsAnOrdinaryName() {
        #expect(BikeName.cleaned("Test Bike") == "Test Bike")
    }

    @Test func trimsBothEndsButNotTheMiddle() {
        #expect(BikeName.cleaned("   Test Bike  ") == "Test Bike")
        #expect(BikeName.cleaned("Test\nBike\n") == "Test Bike")
    }

    @Test(arguments: ["", "   ", "\n", " \t "])
    func emptyMeansTheDefault(_ input: String) {
        #expect(BikeName.cleaned(input) == nil)
    }

    @Test func twentyFourCharactersAreTheLimit() {
        let longest = String(repeating: "A", count: 24)
        #expect(BikeName.cleaned(longest) == longest)
        #expect(BikeName.cleaned(longest + "B") == longest)
        #expect(BikeName.limited(longest + "B") == longest)
        #expect(BikeName.limited("Test ") == "Test ")
    }

    @Test func theLimitNeverLeavesATrailingSpace() {
        #expect(BikeName.cleaned(String(repeating: "A", count: 23) + " BC") == String(repeating: "A", count: 23))
    }
}
