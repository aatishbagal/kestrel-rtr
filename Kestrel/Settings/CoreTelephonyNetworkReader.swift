import BikeKit
import CoreTelephony

// The phone's current radio access technology, for the cluster's network type (prompt 3.8). Read only when
// asked: once when an opening sequence is built with Network type set to Automatic, and once per tap of the
// Developer test's "Use current phone network". Nothing else from CoreTelephony is read: no carrier, SIM,
// phone number or subscriber information. The value is mapped to a class at once and never stored or logged.
@MainActor
final class CoreTelephonyNetworkReader: PhoneNetworkReading {
    // Made on the first read, so CoreTelephony is not touched unless a read is asked for.
    private lazy var info = CTTelephonyNetworkInfo()

    func currentRadioAccessTechnology() -> String? {
        guard let technologies = info.serviceCurrentRadioAccessTechnology, !technologies.isEmpty else { return nil }
        // With several SIMs, the one carrying data; otherwise the first service, in a stable order.
        if let dataService = info.dataServiceIdentifier, let technology = technologies[dataService] {
            return technology
        }
        return technologies.sorted { $0.key < $1.key }.first?.value
    }
}
