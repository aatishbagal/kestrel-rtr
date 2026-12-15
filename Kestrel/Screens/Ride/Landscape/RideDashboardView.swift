import BikeKit
import RideActivity
import SwiftUI

// The ride screen for a phone mounted horizontally, layout A of docs/design/app/ride-dashboard-landscape.
// Nothing on it is a button: a tap anywhere shows the controls for a few seconds.
struct RideDashboardView: View {
    let content: RideDashboardContent
    let pace: DashboardPace
    let isRideShort: Bool
    let minimise: () -> Void
    let endRide: (_ saving: Bool) -> Void

    @State private var controls: DashboardControls
    @GestureState private var isTouchingControls = false

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        content: RideDashboardContent,
        pace: DashboardPace = .current,
        isRideShort: Bool = false,
        controls: DashboardControls = DashboardControls(),
        minimise: @escaping () -> Void = {},
        endRide: @escaping (_ saving: Bool) -> Void = { _ in }
    ) {
        self.content = content
        self.pace = pace
        self.isRideShort = isRideShort
        self.minimise = minimise
        self.endRide = endRide
        _controls = State(initialValue: controls)
    }

    private var fit: DashboardTextFit {
        DashboardTextFit(textSize)
    }

    private var animatesValues: Bool {
        pace.animatesValues && !reduceMotion
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = RideDashboardLayout(safeSize: proxy.size, bottomInset: proxy.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                Color.background
                    .ignoresSafeArea()
                    .onTapGesture(perform: tapped)
                dashboard(layout)
                    .padding(.top, RideDashboardLayout.topPadding)
                    .padding(.bottom, RideDashboardLayout.bottomPadding(bottomInset: proxy.safeAreaInsets.bottom))
                    .padding(.horizontal, RideDashboardLayout.sidePadding)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: tapped)
                if controls.isVisible {
                    Color.background
                        .opacity(LandscapeTokens.dashboardDim)
                        .ignoresSafeArea()
                        .onTapGesture(perform: tapped)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    controlBar
                        .padding(.bottom, RideDashboardLayout.bottomPadding(bottomInset: proxy.safeAreaInsets.bottom))
                        .padding(.horizontal, RideDashboardLayout.sidePadding)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.smooth, value: controls.isVisible)
            .animation(.smooth, value: controls.isConfirmingEnd)
        }
        .dynamicTypeSize(DashboardTextFit.textSizes)
        .background(Color.background)
        .persistentSystemOverlays(.hidden)
        .task(id: controls.hidesAt) {
            guard let hidesAt = controls.hidesAt else { return }
            try? await Task.sleep(for: .seconds(max(hidesAt.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            controls.advance(to: .now)
        }
        .onChange(of: isTouchingControls) { _, isTouching in
            if isTouching {
                controls.touchBegan()
            } else {
                controls.touchEnded(at: .now)
            }
        }
    }

    private func tapped() {
        controls.dashboardTapped(at: .now)
    }

    // MARK: Dashboard

    private func dashboard(_ layout: RideDashboardLayout) -> some View {
        VStack(spacing: RideDashboardLayout.headerGap) {
            header
                .frame(height: RideDashboardLayout.headerHeight)
                .accessibilitySortPriority(-1)
            HStack(spacing: BentoGrid.spacing) {
                VStack(spacing: BentoGrid.spacing) {
                    speedBox(layout)
                        .frame(height: layout.speedHeight)
                        .accessibilitySortPriority(3)
                    stats
                        .frame(height: RideDashboardLayout.statHeight)
                        .accessibilitySortPriority(1)
                }
                .frame(width: layout.grid.span(2))
                VStack(spacing: BentoGrid.spacing) {
                    Group {
                        if let turn = content.turn {
                            RideTurnCard(turn: turn, gridWidth: layout.gridWidth, animatesValues: animatesValues)
                        } else {
                            gearBox
                        }
                    }
                    .frame(height: layout.topBoxHeight)
                    .accessibilitySortPriority(2)
                    fuelBox
                        .frame(height: layout.fuelHeight)
                }
                .frame(width: layout.grid.unit)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            if fit.showsRideTitle {
                Text(content.rideTitle)
                    .font(.kestrelLabelEmphasized)
                    .fixedSize()
                Text(pace.isSlowed ? "Phone is hot: updates slowed" : content.rideDetail)
                    .font(.kestrelLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(content.statusText)
                .font(.kestrelLabelEmphasized)
                .foregroundStyle(content.isConnected ? Color.bone : Color.boneSecondary)
                .fixedSize()
            TimelineView(.everyMinute) { context in
                Text(context.date, style: .time)
                    .font(.kestrelBoxNumber(size: 22))
                    .monospacedDigit()
                    .fixedSize()
            }
        }
        .foregroundStyle(Color.bone)
    }

    private func speedBox(_ layout: RideDashboardLayout) -> some View {
        let heroHeight = LandscapeTokens.rideHero.value(gridWidth: layout.gridWidth)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(content.speedKmh.map(String.init) ?? "—")
                    .font(.kestrelRideHeroLandscape(speedKmh: content.speedKmh, gridWidth: layout.gridWidth))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(animatesValues ? .numericText(value: Double(content.speedKmh ?? 0)) : .identity)
                    .animation(animatesValues ? .snappy : nil, value: content.speedKmh)
                Text("km/h")
                    .font(.kestrelLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .fixedSize()
            }
            .frame(height: heroHeight)
            Spacer(minLength: 4).frame(maxHeight: 14)
            Tachometer(rpm: content.rpm ?? 0, size: .landscape(gridWidth: layout.gridWidth), showsLabels: fit.showsScaleDetails)
                .frame(height: Tachometer.landscapeHeight(gridWidth: layout.gridWidth, showsLabels: fit.showsScaleDetails))
                .animation(animatesValues ? .smooth(duration: 0.35) : nil, value: content.rpm)
            if fit.showsScaleDetails {
                Spacer(minLength: 4).frame(maxHeight: 14)
                // Keeps its room while the mode is hidden, so the speed stays where it is.
                Color.clear
                    .frame(height: LandscapeTokens.modeStripHeight)
                    .overlay(alignment: .leading) {
                        RidingModeStrip(mode: content.ridingMode, size: .landscape(gridWidth: layout.gridWidth))
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if content.turn != nil {
                gearChip
            }
        }
        .kestrelBox(glow: content.bike == .live ? .bottomLeading : nil, glowIntensity: glowIntensity)
        .animation(animatesValues ? .smooth(duration: 0.6) : nil, value: glowIntensity)
        .modifier(DashboardSummary(content: content, minimise: minimise) { controls.confirmEnd() })
    }

    private var glowIntensity: Double {
        Speedometer.glowIntensity(speedKmh: pace.isSlowed ? 0 : content.speedKmh)
    }

    private var gearChip: some View {
        VStack(spacing: 0) {
            Text(content.gearText)
                .font(.kestrelRideGearChipLandscape)
                .lineLimit(1)
                .fixedSize()
                .frame(height: LandscapeTokens.rideGearChip)
            Text("Gear")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.boxRaised, in: RoundedRectangle(cornerRadius: RideDashboardLayout.chipRadius, style: .continuous))
    }

    private var gearBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Gear")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
            Text(content.gearText)
                .font(.kestrelRideGearLandscape)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(animatesValues ? .numericText() : .identity)
                .animation(animatesValues ? .snappy : nil, value: content.gearText)
                .frame(maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox()
        .accessibilityHidden(true)
    }

    private var fuelBox: some View {
        TimelineView(.everyMinute) { context in
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Fuel")
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                    fuelGauge(now: context.date)
                }
                fuelGauge(now: context.date)
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .kestrelBox()
        }
        .accessibilityHidden(true)
    }

    private func fuelGauge(now: Date) -> some View {
        FuelGauge(reading: content.fuel, now: now, size: .landscape(gridWidth: 0))
    }

    private var stats: some View {
        let distance = RideActivityFormatting.rideDistanceParts(content.distanceMetres)
        return HStack(spacing: BentoGrid.spacing) {
            stat("Time") {
                Text(timerInterval: content.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
            }
            stat("Distance", unit: distance.unit) {
                Text(distance.value)
                    .contentTransition(animatesValues ? .numericText() : .identity)
                    .animation(animatesValues ? .snappy : nil, value: distance.value)
            }
            if fit.showsHeart, let heartRate = content.heartRate {
                stat("Heart", unit: "bpm") {
                    Text(String(heartRate))
                }
            }
        }
    }

    private func stat(_ title: String, unit: String? = nil, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                value()
                    .font(.kestrelBoxNumber(size: 28))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let unit {
                    Text(unit)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                        .fixedSize()
                }
            }
            if fit.showsStatTitles {
                Text(title)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxHeight: .infinity)
        .kestrelBox(cornerRadius: KestrelRadius.listRow, padding: 14)
        .accessibilityElement(children: .combine)
    }

    // MARK: Controls

    private var controlBar: some View {
        Group {
            if controls.isConfirmingEnd {
                EndRideConfirmation(
                    isShort: isRideShort,
                    distanceText: RideRecordingService.ActiveRide.formattedDistance(content.distanceMetres),
                    onSave: { endRide(true) },
                    onDiscard: { endRide(false) },
                    onCancel: { controls.keepRiding() }
                )
            } else {
                HStack(spacing: BentoGrid.spacing) {
                    Button(action: minimise) {
                        Image(systemName: "chevron.down")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Color.bone)
                            .frame(width: SlideToConfirm.height, height: SlideToConfirm.height)
                            .background(Color.box, in: Circle())
                    }
                    .accessibilityLabel("Minimise ride")
                    SlideToConfirm(title: "Slide to end ride", systemImage: "stop.fill") {
                        controls.confirmEnd()
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0).updating($isTouchingControls) { _, isTouching, _ in isTouching = true }
        )
    }
}

// One element that reads the whole dashboard, with both controls as named actions.
private struct DashboardSummary: ViewModifier {
    let content: RideDashboardContent
    let minimise: () -> Void
    let endRide: () -> Void

    func body(content view: Content) -> some View {
        view
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.summary(now: .now))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityAction(named: "Minimise ride", minimise)
            .accessibilityAction(named: "End ride", endRide)
    }
}
