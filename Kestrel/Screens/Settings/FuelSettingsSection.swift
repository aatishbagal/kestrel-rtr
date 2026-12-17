import FuelKit
import SwiftUI
import UIKit

struct FuelSettingsSection: View {
    let openGarage: () -> Void

    @AppStorage(SettingsKeys.fuelTankCapacityLitres) private var tankCapacity = FuelPreferences.tankCapacityLitres
    @AppStorage(SettingsKeys.fuelReserveLitres) private var reserve: Double?
    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var tankText = ""
    @State private var reserveText = ""
    @FocusState private var isTankFocused: Bool
    @FocusState private var isReserveFocused: Bool

    var body: some View {
        SettingsGroup("Fuel") {
            ActionRow("Open Garage", action: openGarage)
            note("The fuel log, service, documents and costs are in the Garage tab.")
            FuelNumberRow(title: "Tank capacity", text: $tankText, unit: "L", isFocused: $isTankFocused)
                .onChange(of: tankText) {
                    if let litres = FuelEntry.positive(tankText) {
                        tankCapacity = litres
                    }
                }
            note("The RTR 200 4V figure is 12 L.")
            FuelNumberRow(title: "Reserve", text: $reserveText, unit: "L", prompt: "None", isFocused: $isReserveFocused)
                .onChange(of: reserveText) {
                    reserve = FuelEntry.positive(reserveText)
                }
            note("Not known for this bike, set it if you want the range to stop short of it.")
            NavigationLink {
                CurrencyPickerView(selection: $currencyCode)
            } label: {
                SettingsRow("Currency") {
                    HStack(spacing: 8) {
                        Text(currencyCode)
                        Image(systemName: "chevron.right")
                            .font(.kestrelMeta.weight(.semibold))
                            .foregroundStyle(Color.boneTertiary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .onChange(of: isTankFocused, initial: true) {
            if !isTankFocused {
                tankText = FuelText.editable(tankCapacity, places: 2)
            }
        }
        .onChange(of: isReserveFocused, initial: true) {
            if !isReserveFocused {
                reserveText = reserve.map { FuelText.editable($0, places: 2) } ?? ""
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isTankFocused || isReserveFocused {
                    Spacer()
                    Button("Done") {
                        isTankFocused = false
                        isReserveFocused = false
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CurrencyPickerView: View {
    @Binding var selection: String

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(codes, id: \.self) { code in
            Button {
                selection = code
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(code)
                            .font(.kestrelLabel)
                        Text(Self.name(of: code))
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                    }
                    Spacer(minLength: 8)
                    if code == selection {
                        Image(systemName: "checkmark")
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(Color.bone)
                .kestrelBox(cornerRadius: KestrelRadius.listRow)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(code == selection ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .kestrelListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.background)
        .searchable(text: $query, prompt: "Search currencies")
        .navigationTitle("Currency")
        .navigationBarTitleDisplayMode(.inline)
    }

    // The phone's own currency first, then every common one.
    private var codes: [String] {
        let local = FuelPreferences.defaultCurrencyCode
        let all = [local] + Locale.commonISOCurrencyCodes.filter { $0 != local }
        guard !query.isEmpty else { return all }
        return all.filter { $0.localizedStandardContains(query) || Self.name(of: $0).localizedStandardContains(query) }
    }

    private static func name(of code: String) -> String {
        Locale.current.localizedString(forCurrencyCode: code) ?? code
    }
}
