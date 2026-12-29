import SwiftUI

enum SettingsKeys {
    static let detectsRidesAutomatically = "settings.rides.detectAutomatically"
    static let isPhoneMounted = "settings.rides.phoneMounted"
    static let voiceGuidance = "settings.navigation.voiceGuidance"
    static let avoidsTolls = "settings.navigation.avoidTolls"
    static let avoidsHighways = "settings.navigation.avoidHighways"
    static let haptics = "settings.general.haptics"
    static let fuelTankCapacityLitres = "settings.fuel.tankCapacityLitres"
    static let fuelReserveLitres = "settings.fuel.reserveLitres"
    static let fuelCurrencyCode = "settings.fuel.currencyCode"
    // The batch id of the last CSV import into the fuel and service log, so it can be undone after a restart.
    // Only the id is kept, never anything from the file.
    static let fuelLastImportBatch = "settings.fuel.lastImportBatchID"
    static let watchSendsRides = "settings.watch.sendRides"
    static let watchHapticCues = "settings.watch.hapticCues"
    static let notifiesRideRecorded = "settings.notifications.rideRecorded"
    static let notifiesDocuments = "settings.notifications.documents"
    static let notifiesService = "settings.notifications.service"
    // Which distance-based service reminders were shown, so none repeats. Kept on this device only.
    static let serviceReminderLedger = "garage.serviceReminderLedger"
    static let locksDocumentScans = "settings.documents.lockScans"
    // Set once the owner answers or closes the Home card that offers notifications; it is not shown again.
    static let notificationCardDismissed = "settings.notifications.homeCardDismissed"
    static let appearance = "settings.general.appearance"
    static let colorTheme = "settings.general.colorTheme"
    static let displayTypeface = "settings.general.displayTypeface"
    // The switch only. Demo mode's sample data and settings are made again each time.
    static let demoMode = "settings.demo.isOn"
    static let developerMode = "settings.developer.isOn"
    // Demo data ("mock") is only honoured while Developer mode is on; otherwise Kestrel uses the real bike.
    static let bikeSource = "settings.developer.bikeSource"
    static let runsOpeningSequence = "settings.developer.openingSequence.runAfterConnecting"
    static let openingSequenceGap = "settings.developer.openingSequence.gapMilliseconds"
    static let realBikePeripheral = "bike.real.peripheralIdentifier"
    static let bikePaired = "bike.real.paired"
    static let connectsAutomatically = "bike.real.connectAutomatically"
    static let openingSequenceRanOnLink = "bike.real.openingSequenceRanOnLink"
    static let lastKnownBike = "bike.lastKnown"
    // The rider name typed for the cluster greeting and when one was last sent (time only). Kept in this
    // device's UserDefaults only: never in SwiftData or iCloud, logs or exports.
    static let riderName = "bike.clusterGreeting.riderName"
    static let riderNameLastSentAt = "bike.clusterGreeting.lastSentAt"
    // Settings, Cluster phone status: what the opening sequence's X carries. Off and Off keep 58 00 04 00 00 00.
    static let clusterSignalBars = "bike.clusterPhoneStatus.signalBars"
    static let clusterNetworkType = "bike.clusterPhoneStatus.networkType"
    static let clusterFiveGPolicy = "bike.clusterPhoneStatus.fiveGPolicy"
}

enum AppearancePreference: String, CaseIterable, Identifiable {
    case dark
    case system

    var id: Self { self }

    var title: String {
        switch self {
        case .dark: "Dark"
        case .system: "Follow system"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .system: nil
        }
    }
}
