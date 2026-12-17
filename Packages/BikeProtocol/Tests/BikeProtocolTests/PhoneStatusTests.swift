import Testing
@testable import BikeProtocol

@Suite struct PhoneStatusTests {
    @Test func theDefaultKeepsTheBytesTheOpeningSequenceAlwaysSent() {
        #expect(PhoneStatus.standard.bytes == [0x58, 0x00, 0x04, 0x00, 0x00, 0x00])
        #expect(PhoneStatus(signal: 0) == .standard)
        #expect(PhoneStatus.standard.summary == "signal 0, battery 4, class 0")
    }

    @Test func everyInRangeCombinationBuildsItsSixBytes() throws {
        var count = 0
        for signal in PhoneStatus.signalRange {
            for battery in PhoneStatus.batteryRange {
                for networkClass in PhoneNetworkClass.allCases {
                    let status = try #require(PhoneStatus(signal: signal, battery: battery, networkClass: networkClass))
                    #expect(status.bytes == [0x58, UInt8(signal), UInt8(battery), 0x00, 0x00, networkClass.rawValue])
                    count += 1
                }
            }
        }
        #expect(count == 5 * 6 * 4)
    }

    @Test(arguments: [-1, 5, 9, 255, Int.min, Int.max])
    func anOutOfRangeSignalCannotBeBuilt(signal: Int) {
        #expect(PhoneStatus(signal: signal) == nil)
        #expect(PhoneStatus(signal: signal, battery: 4, networkClassByte: 0) == nil)
    }

    @Test(arguments: [-1, 6, 9, 255, Int.min, Int.max])
    func anOutOfRangeBatteryCannotBeBuilt(battery: Int) {
        #expect(PhoneStatus(signal: 0, battery: battery) == nil)
        #expect(PhoneStatus(signal: 0, battery: battery, networkClassByte: 0) == nil)
    }

    @Test(arguments: [-1, 4, 5, 255, 256, Int.max])
    func anOutOfRangeClassCannotBeBuilt(networkClass: Int) {
        #expect(PhoneStatus(signal: 0, battery: 4, networkClassByte: networkClass) == nil)
        if let byte = UInt8(exactly: networkClass) {
            #expect(PhoneNetworkClass(rawValue: byte) == nil)
        }
    }

    @Test func classBytesZeroToThreeAreAccepted() throws {
        for byte in 0...3 {
            let status = try #require(PhoneStatus(signal: 4, battery: 5, networkClassByte: byte))
            #expect(status.bytes.last == UInt8(byte))
        }
        #expect(PhoneNetworkClass.allCases.map(\.rawValue) == [0, 1, 2, 3])
        #expect(PhoneNetworkClass.allCases.map(\.label) == ["none", "2G", "3G", "4G"])
    }

    @Test func missedCallsAndUnreadAreAlwaysZero() {
        for signal in PhoneStatus.signalRange {
            for battery in PhoneStatus.batteryRange {
                for networkClass in PhoneNetworkClass.allCases {
                    let bytes = PhoneStatus(signal: signal, battery: battery, networkClass: networkClass)?.bytes ?? []
                    #expect(bytes.count == 6)
                    #expect(bytes[3] == 0x00)
                    #expect(bytes[4] == 0x00)
                }
            }
        }
    }
}

@Suite struct PhoneNetworkClassMappingTests {
    @Test(arguments: [
        (PhoneRadioAccessTechnology.gprs, PhoneNetworkClass.twoG),
        (PhoneRadioAccessTechnology.edge, .twoG),
        (PhoneRadioAccessTechnology.cdma1x, .twoG),
        (PhoneRadioAccessTechnology.wcdma, .threeG),
        (PhoneRadioAccessTechnology.hsdpa, .threeG),
        (PhoneRadioAccessTechnology.hsupa, .threeG),
        (PhoneRadioAccessTechnology.cdmaEVDORev0, .threeG),
        (PhoneRadioAccessTechnology.cdmaEVDORevA, .threeG),
        (PhoneRadioAccessTechnology.cdmaEVDORevB, .threeG),
        (PhoneRadioAccessTechnology.eHRPD, .threeG),
        (PhoneRadioAccessTechnology.lte, .fourG),
    ])
    func everyTechnologyBelow5GMapsToItsClassWhateverThePolicy(technology: String, expected: PhoneNetworkClass) {
        for policy in FiveGNetworkPolicy.allCases {
            #expect(PhoneNetworkClass(radioAccessTechnology: technology, fiveG: policy) == expected)
        }
    }

    @Test(arguments: [PhoneRadioAccessTechnology.nr, PhoneRadioAccessTechnology.nrNSA])
    func fiveGFollowsThePolicy(technology: String) {
        #expect(PhoneNetworkClass(radioAccessTechnology: technology, fiveG: .showAsFourG) == .fourG)
        #expect(PhoneNetworkClass(radioAccessTechnology: technology, fiveG: .showNothing) == PhoneNetworkClass.none)
    }

    @Test(arguments: [nil, "", "CTRadioAccessTechnologyUnknown", "LTE", "ctradioaccesstechnologylte", "5G"] as [String?])
    func nothingOrAnUnknownValueIsNone(technology: String?) {
        for policy in FiveGNetworkPolicy.allCases {
            #expect(PhoneNetworkClass(radioAccessTechnology: technology, fiveG: policy) == PhoneNetworkClass.none)
        }
    }

    @Test func theDefaultPolicyShows5GAs4G() {
        #expect(FiveGNetworkPolicy.standard == .showAsFourG)
        #expect(FiveGNetworkPolicy.showAsFourG.networkClass == .fourG)
        #expect(FiveGNetworkPolicy.showNothing.networkClass == PhoneNetworkClass.none)
    }
}
