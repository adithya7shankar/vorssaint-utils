// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

struct MenuPanelFocusRequest: Equatable {
    let target: MenuPanelFocusTarget
    let serial: Int
}

enum MenuPanelFocusTarget: Hashable {
    case normal
    case section(PanelSectionID)
    case metric(MetricDetailKind)
}

final class MenuPanelFocus: ObservableObject {
    static let shared = MenuPanelFocus()

    @Published private(set) var request: MenuPanelFocusRequest?
    @Published private(set) var activeMetric: MetricDetailKind?
    @Published private(set) var isSwitchingMetricAnchor = false
    @Published private(set) var popoverIsVisible = false
    private var serial = 0

    private init() {}

    func showNormalPanel() {
        serial += 1
        activeMetric = nil
        request = MenuPanelFocusRequest(target: .normal, serial: serial)
    }

    func focus(_ section: PanelSectionID) {
        serial += 1
        activeMetric = nil
        request = MenuPanelFocusRequest(target: .section(section), serial: serial)
    }

    func focus(_ metric: MetricDetailKind) {
        serial += 1
        activeMetric = metric
        request = MenuPanelFocusRequest(target: .metric(metric), serial: serial)
    }

    func clearMetricFocus() {
        activeMetric = nil
    }

    func setSwitchingMetricAnchor(_ switching: Bool) {
        isSwitchingMetricAnchor = switching
    }

    func setPopoverVisible(_ visible: Bool) {
        guard popoverIsVisible != visible else { return }
        popoverIsVisible = visible
    }
}

/// Content of the menu bar popover: keep-awake controls, the volume mixer and
/// the system monitor.
struct MenuPanelView: View {
    @State private var mediaHost = MediaWorkspaceHost()
    var notchSize: CGSize? = nil
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var panelFocus = MenuPanelFocus.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(DefaultsKey.monitorShowMixer) private var showMixer = true
    @AppStorage(DefaultsKey.monitorShowSystem) private var showSystem = true
    @AppStorage(DefaultsKey.monitorShowNetwork) private var showNetwork = true
    @AppStorage(DefaultsKey.monitorShowDisk) private var showDisk = true
    @AppStorage(DefaultsKey.monitorShowPower) private var showPower = true
    @AppStorage(DefaultsKey.panelShowFanControl) private var showFanControl = true
    @AppStorage(DefaultsKey.panelShowKeepAwake) private var showKeepAwake = true
    @AppStorage(DefaultsKey.panelShowBrightness) private var showBrightness = true
    @AppStorage(DefaultsKey.panelShowAppleLogo) private var showAppleLogo = true
    @AppStorage(DefaultsKey.panelShowDisplayControl) private var showDisplayControl = true
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    @AppStorage(DefaultsKey.panelShowUtilities) private var showUtilities = true
    @AppStorage(DefaultsKey.panelShowControls) private var showControls = true
    @AppStorage(DefaultsKey.panelShowToggles) private var showToggles = true
    @AppStorage(DefaultsKey.panelShowWallpaper) private var showWallpaper = true
    @AppStorage(DefaultsKey.panelSectionOrder) private var sectionOrderRaw = ""
    @State private var contentHeights: [MenuPanelFocusTarget: CGFloat] = [:]
    @State private var selectedSection: PanelSectionID = PanelLayout.order.first ?? .keepAwake
    @State private var selectedMetric: MetricDetailKind?
    @FocusState private var focusedSection: PanelSectionID?

    /// Keep the navigation and footer within reach when a section is long.
    /// The screen cap is measured against the display the
    /// menu bar icon is on, which is not always the one holding the key window.
    /// The popover's window is the panel plus 13 pt for the arrow and 13 pt
    /// below it, and a window taller than the usable height makes AppKit open
    /// the popover beside the icon instead of under it. The cap leaves those
    /// 26 pt and 2 more.
    private var maxHeight: CGFloat {
        let anchored = PanelInteractionState.shared.anchorScreen
            .flatMap { anchor in anchor.isStillAttached ? anchor : nil }
        let availableHeight = ((anchored ?? NSScreen.withMenuBar)?.visibleFrame.height ?? 760) - 28
        return min(Layout.maximumHeight, max(220, availableHeight))
    }

    var body: some View {
        // Resolve feature flags and saved order just once per render. All parts
        // of the panel (including measurement) must agree on the same page.
        let page = Page(sections: visibleSections, selected: selectedSection,
                        metric: selectedMetric, embedded: notchSize != nil)
        let visible = notchSize != nil || panelFocus.popoverIsVisible || panelFocus.isSwitchingMetricAnchor
        let needs = visible ? page.monitorNeeds : .none
        Group {
            if let notchSize {
                embeddedPanel(size: notchSize, page: page)
            } else {
                popoverPanel(page)
            }
        }
        .onAppear {
            applyFocus(panelFocus.request)
            SystemMonitor.shared.setMenuPanelNeeds(needs)
        }
        .onDisappear {
            if !panelFocus.isSwitchingMetricAnchor {
                SystemMonitor.shared.setMenuPanelNeeds(.none)
            }
        }
        .onChange(of: needs) { _, newNeeds in
            SystemMonitor.shared.setMenuPanelNeeds(newNeeds)
        }
        .onChange(of: panelFocus.request) { _, request in
            applyFocus(request)
        }
    }

    private func applyFocus(_ request: MenuPanelFocusRequest?) {
        guard let request else { return }
        switch request.target {
        case .normal:
            selectedMetric = nil
        case .section(let section):
            guard PanelLayout.isVisibleInPanel(section) else { return }
            selectedMetric = nil
            selectedSection = section
            focusedSection = section
        case .metric(let metric):
            focusedSection = nil
            selectedMetric = metric
            selectedSection = metric.panelSection
        }
    }

    private enum Layout {
        static let width: CGFloat = 356
        static let maximumHeight: CGFloat = 660
        static let inset: CGFloat = 14
        static let spacing: CGFloat = 10
        static let headerHeight: CGFloat = 34
        static let footerHeight: CGFloat = 32
        static let navigationRowHeight: CGFloat = 32
        static let navigationInset: CGFloat = 4
        static let navigationGap: CGFloat = 3
        static let maxNavigationColumns = 7
    }

    private struct Page {
        let selection: PanelSectionID?
        let route: MenuPanelFocusTarget
        let rows: [[PanelSectionID]]

        init(sections: [PanelSectionID], selected: PanelSectionID, metric: MetricDetailKind?, embedded: Bool) {
            selection = sections.contains(selected) ? selected : sections.first
            if let metric {
                route = .metric(metric)
                rows = []
            } else if let selection {
                route = .section(selection)
                if embedded || sections.count <= Layout.maxNavigationColumns {
                    rows = [sections]
                } else {
                    let split = (sections.count + 1) / 2
                    rows = [Array(sections.prefix(split)), Array(sections.dropFirst(split))]
                }
            } else {
                route = .normal
                rows = []
            }
        }

        var navigationHeight: CGFloat {
            if case .metric = route { return Layout.navigationRowHeight }
            guard !rows.isEmpty else { return 0 }
            return CGFloat(rows.count) * Layout.navigationRowHeight
                + CGFloat(rows.count - 1) * Layout.navigationGap + 2 * Layout.navigationInset
        }

        var monitorNeeds: SystemMonitorPanelNeeds {
            switch route {
            case .metric(let metric): return metric.monitorNeeds
            case .section(.system): return SystemMonitorPanelNeeds(system: true)
            case .section(.network): return SystemMonitorPanelNeeds(network: true)
            case .section(.disk): return SystemMonitorPanelNeeds(disk: true)
            case .section(.power): return SystemMonitorPanelNeeds(power: true, powerCard: true)
            default: return .none
            }
        }
    }

    private func measuredHeight(for route: MenuPanelFocusTarget) -> Binding<CGFloat> {
        Binding(
            get: { contentHeights[route] ?? 0 },
            set: { contentHeights[route] = $0 }
        )
    }

    private func embeddedPanel(size: CGSize, page: Page) -> some View {
        VStack(spacing: 12) {
            navigation(page)
                .frame(height: 38)
            scrollContent(route: page.route, width: size.width, height: max(0, size.height - 94))
            footer
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func popoverPanel(_ page: Page) -> some View {
        let navigationHeight = page.navigationHeight
        let chromeHeight = 2 * Layout.inset + 3 * Layout.spacing
            + Layout.headerHeight + navigationHeight + Layout.footerHeight
        let contentWidth = Layout.width - 2 * Layout.inset
        let measured = contentHeights[page.route] ?? estimatedContentHeight(for: page.selection)
        let scrollHeight = min(max(1, measured), maxHeight - chromeHeight)

        return VStack(alignment: .leading, spacing: Layout.spacing) {
            MenuPanelHeader()
                .frame(height: Layout.headerHeight)
            navigation(page)
                .frame(height: navigationHeight)
            scrollContent(route: page.route, width: contentWidth, height: scrollHeight)
            footer
        }
        .padding(Layout.inset)
        .frame(width: Layout.width)
        .panelGlassSurface()
    }

    private func scrollContent(route: MenuPanelFocusTarget, width: CGFloat, height: CGFloat) -> some View {
        OverlayScrollView(measuredHeight: measuredHeight(for: route)) {
            Group {
                switch route {
                case .metric(let metric):
                    MetricDetailView(kind: metric)
                case .section(let sectionID):
                    section(for: sectionID, collapsible: false)
                case .normal:
                    Text(l10n.s.panelNoSections)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 64)
                }
            }
            .frame(width: width, alignment: .leading)
            .environment(\.notchPresentation, notchSize != nil)
            .environment(\.colorScheme, notchSize == nil ? colorScheme : .dark)
        }
        .id(route)
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func navigation(_ page: Page) -> some View {
        if case .metric(let selectedMetric) = page.route {
            metricNavigationHeader(selectedMetric)
        } else if !page.rows.isEmpty {
            SectionNavigation(rows: page.rows, selection: page.selection,
                              rowHeight: notchSize == nil ? Layout.navigationRowHeight : 30,
                              tint: notchSize == nil ? .accentColor : .white,
                              focusedSection: $focusedSection) { id in
                selectedSection = id
                focusedSection = id
            }
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    /// The major sections in the user's saved order. Reading `sectionOrderRaw`
    /// (the @AppStorage backing) establishes the dependency so reordering in
    /// Settings refreshes the live panel; PanelLayout fills in any sections the
    /// saved order omits.
    private var orderedSections: [PanelSectionID] {
        _ = sectionOrderRaw
        return PanelLayout.order
    }

    private var visibleSections: [PanelSectionID] {
        // Observe the visibility preferences once for the whole list.
        _ = (showKeepAwake, showBrightness, brightnessEnabled, showAppleLogo, showDisplayControl,
             showMixer, showSystem, showNetwork, showDisk, showPower, showFanControl, showUtilities,
             showControls, showToggles, showWallpaper)
        return orderedSections.filter(PanelLayout.isVisibleInPanel)
    }

    private func estimatedContentHeight(for activeSection: PanelSectionID?) -> CGFloat {
        if let selectedMetric {
            switch selectedMetric {
            case .cpu, .gpu, .memory: return 430
            case .network: return 330
            case .disk, .battery, .power: return 360
            case .fan, .connectedDevices: return 240
            }
        }

        switch activeSection {
        case .keepAwake: return 285
        case .brightness: return 140
        case .appleLogo: return 150
        case .displayControl: return AppFeature.brightness.isAvailable ? 330 : 190
        case .mixer: return 250
        case .system: return 460
        case .network: return 190
        case .disk, .controls: return 360
        case .power: return 170
        case .utilities: return 500
        case .toggles: return 420
        case .wallpaper: return 480
        case nil: return 64
        }
    }

    /// Renders the section for an id, honoring its "show in panel" toggle. Each
    /// section self-hides when it has nothing to show, so the order is stable
    /// whether or not a section is currently populated.
    @ViewBuilder
    private func section(for id: PanelSectionID, collapsible: Bool = true) -> some View {
        switch id {
        case .keepAwake: KeepAwakeCard(collapsible: collapsible)
        case .brightness: if showBrightness, id.isAvailable { BrightnessSection(collapsible: collapsible) }
        case .appleLogo: if showAppleLogo { AppleLogoSection(collapsible: collapsible) }
        case .displayControl: if showDisplayControl { DisplayControlSection(collapsible: collapsible) }
        case .mixer: if showMixer { mixerOrPrioritySection(collapsible: collapsible) }
        case .system:
            if showSystem {
                SystemSection(collapsible: collapsible) {
                    focusedSection = nil
                    selectedMetric = .connectedDevices
                }
            }
        case .network: if showNetwork { NetworkSection(collapsible: collapsible) }
        case .disk: if showDisk { DiskSection(collapsible: collapsible) }
        case .power: if showPower { PowerSection(collapsible: collapsible) }
        case .utilities: UtilitiesSection(mediaHost: mediaHost, collapsible: collapsible, startCleaning: startCleaning)
        case .controls: QuickControlsSection(collapsible: collapsible)
        case .toggles: QuickTogglesSection(collapsible: collapsible)
        case .wallpaper: if showWallpaper { WallpaperSection(collapsible: collapsible) }
        }
    }

    /// Shows the full mixer when installed, or the priority lists on their own.
    @ViewBuilder
    private func mixerOrPrioritySection(collapsible: Bool) -> some View {
        if AppFeature.mixer.isAvailable {
            MixerSection(collapsible: collapsible)
        } else {
            AudioPrioritySection(collapsible: collapsible)
        }
    }

    private struct SectionNavigation: View {
        let rows: [[PanelSectionID]]
        let selection: PanelSectionID?
        let rowHeight: CGFloat
        let tint: Color
        @FocusState.Binding var focusedSection: PanelSectionID?
        let select: (PanelSectionID) -> Void

        @ObservedObject private var l10n = L10n.shared
        @Environment(\.colorScheme) private var colorScheme
        @Namespace private var bar
        @State private var frames: [PanelSectionID: CGRect] = [:]
        @GestureState private var contact: DragGesture.Value?

        private func moved(_ value: DragGesture.Value) -> Bool {
            hypot(value.translation.width, value.translation.height) >= 3
        }

        private var drag: DragGesture.Value? {
            guard let contact, moved(contact) else { return nil }
            return contact
        }

        var body: some View {
            let columns = rows.first?.count ?? 0
            let preview = drag.flatMap { target(at: $0.location) } ?? selection
            VStack(spacing: Layout.navigationGap) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: Layout.navigationGap) {
                        ForEach(row) { section in
                            sectionButton(section, highlighted: section == preview)
                        }
                        if row.count < columns {
                            Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
                        }
                    }
                    .frame(height: rowHeight)
                }
            }
            .padding(Layout.navigationInset)
            .coordinateSpace(name: bar)
            .onPreferenceChange(TabFrames.self) { frames = $0 }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .updating($contact) { value, state, _ in
                        if target(at: value.startLocation) != nil { state = value }
                    }
                    .onEnded { value in
                        // Commit once so page height stays fixed while scrubbing.
                        guard moved(value), target(at: value.startLocation) != nil,
                              let id = target(at: value.location) else { return }
                        select(id)
                    }
            )
            .background {
                GeometryReader { geometry in
                    if let selection, let frame = frames[selection] {
                        TabSelectionIndicator(bounds: indicatorFrame(frame, in: geometry.size),
                                              barSize: geometry.size, tint: tint,
                                              pressed: contact != nil, velocity: drag?.velocity ?? .zero)
                    }
                }
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background(PanelSurface.controlFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
        }

        // Include the small gaps between buttons, but never select a missing
        // cell at the end of an uneven second row.
        private func target(at point: CGPoint) -> PanelSectionID? {
            let reach = Layout.navigationGap / 2
            return frames.first { $0.value.insetBy(dx: -reach, dy: -reach).contains(point) }?.key
        }

        private func indicatorFrame(_ frame: CGRect, in size: CGSize) -> CGRect {
            guard let drag, let start = target(at: drag.startLocation),
                  let origin = frames[start]?.origin else { return frame }
            // Keep the grab point under the pointer even when grabbed near an edge.
            let inset = Layout.navigationInset
            let x = min(max(inset, origin.x + drag.translation.width), size.width - inset - frame.width)
            let y = min(max(inset, origin.y + drag.translation.height), size.height - inset - frame.height)
            return CGRect(origin: CGPoint(x: x, y: y), size: frame.size)
        }

        private func sectionButton(_ id: PanelSectionID, highlighted: Bool) -> some View {
            let title = id.title(l10n.s)
            return Button { select(id) } label: {
                Image(systemName: id.symbolName)
                    .font(.system(size: 14, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: rowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SectionTabStyle(isActive: highlighted, dragging: drag != nil, tint: tint))
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: TabFrames.self, value: [id: geometry.frame(in: .named(bar))])
                }
            }
            .focused($focusedSection, equals: id)
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { moveSelection(from: id, by: -1) }
            .onKeyPress(.rightArrow) { moveSelection(from: id, by: 1) }
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(id == selection ? .isSelected : [])
        }

        private func moveSelection(from id: PanelSectionID, by offset: Int) -> KeyPress.Result {
            let sections = rows.flatMap { $0 }
            guard sections.count > 1, let index = sections.firstIndex(of: id) else { return .ignored }
            select(sections[(index + offset + sections.count) % sections.count])
            return .handled
        }
    }

    private func metricNavigationHeader(_ kind: MetricDetailKind) -> some View {
        HStack(spacing: 8) {
            Button {
                selectedMetric = nil
                selectedSection = kind.panelSection
                if PanelLayout.isVisibleInPanel(kind.panelSection) {
                    focusedSection = kind.panelSection
                }
                panelFocus.clearMetricFocus()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.body.weight(.medium))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .help(l10n.s.actionBack)
            .accessibilityLabel(l10n.s.actionBack)

            Label(kind.title(l10n.s), systemImage: kind.symbolName)
                .font(.headline)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Starts cleaning mode and closes the panel so the lock overlay is the only
    /// thing on screen. The footer button and the right-click menu both call this.
    private func startCleaning() {
        // Close the panel first so, if activate() has to show the Accessibility
        // alert, it isn't stranded on top of the still-open panel.
        appDelegate()?.closePopover()
        CleaningModeManager.shared.activate()
    }

    private var footer: some View {
        HStack {
            Button {
                SettingsRouter.shared.page = PanelInteractionState.shared.hostedSettingsPage ?? .general
                appDelegate()?.openSettingsWindow()
            } label: {
                Label(l10n.s.panelSettings, systemImage: "gearshape")
            }

            Spacer(minLength: 8)

            Button {
                NSApp.terminate(nil)
            } label: {
                Label(l10n.s.panelQuit, systemImage: "power")
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .lineLimit(1)
        .frame(height: Layout.footerHeight)
    }
}

private struct TabFrames: PreferenceKey {
    static let defaultValue: [PanelSectionID: CGRect] = [:]

    static func reduce(value: inout [PanelSectionID: CGRect], nextValue: () -> [PanelSectionID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// A single lens lifts on contact, stretches along the drag and settles at
/// the selected tab. The buttons above it retain keyboard and pointer input.
private struct TabSelectionIndicator: View {
    let bounds: CGRect
    let barSize: CGSize
    let tint: Color
    let pressed: Bool
    let velocity: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    private var lens: CGRect {
        guard pressed, !reduceMotion else { return bounds }
        let x = min(abs(velocity.width) / 800, 1)
        let y = min(abs(velocity.height) / 800, 1)
        return bounds.insetBy(dx: -2 - 4 * x + y, dy: -2 - y + x)
    }

    private var motion: Animation? {
        guard !reduceMotion else { return nil }
        return pressed
            ? .interactiveSpring(duration: 0.12, extraBounce: 0.08, blendDuration: 0.04)
            : .spring(duration: 0.36, bounce: 0.32)
    }

    var body: some View {
        surface
            .overlay {
                if colorScheme == .dark {
                    Capsule(style: .circular).strokeBorder(.white.opacity(0.42), lineWidth: 1)
                }
            }
            .modifier(TabLensFrame(rect: lens, barSize: barSize))
            .animation(motion, value: lens)
    }

    @ViewBuilder
    private var surface: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency {
            Color.clear
                .glassEffect(.regular.tint(tint.opacity(colorScheme == .dark
                    ? (pressed ? 0.62 : 0.48) : (pressed ? 0.26 : 0.16)))
                    .interactive(!reduceMotion), in: Capsule(style: .circular))
        } else {
            solidSelection
        }
#else
        solidSelection
#endif
    }

    private var solidSelection: some View {
        Capsule(style: .circular)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(Capsule(style: .circular).fill(tint.opacity(colorScheme == .light ? 0.12 : 0.54)))
    }
}

/// Interpolate the local coordinates directly so SwiftUI doesn't animate
/// the backing layer's position relative to the resizing popover.
private struct TabLensFrame: ViewModifier, Animatable {
    var rect: CGRect
    let barSize: CGSize

    var animatableData: CGRect.AnimatableData {
        get { rect.animatableData }
        set { rect.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        // Constrain the spring on every frame, including its overshoot.
        let width = min(rect.width, barSize.width)
        let height = min(rect.height, barSize.height)
        content
            .frame(width: width, height: height)
            .offset(x: min(max(0, rect.minX), barSize.width - width),
                    y: min(max(0, rect.minY), barSize.height - height))
            .transaction { $0.animation = nil }
    }
}

private struct SectionTabStyle: ButtonStyle {
    let isActive: Bool
    let dragging: Bool
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var symbolColor: Color {
        if colorScheme == .dark {
            return isActive || hovered || isFocused ? .white : .white.opacity(0.80)
        }
        return isActive ? tint : (hovered || isFocused ? .primary : .secondary)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(symbolColor)
            .opacity(configuration.isPressed && !dragging ? 0.8 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.35)) { icon in
                icon.scaleEffect(dragging ? (isActive ? 1.08 : 1) : (configuration.isPressed ? 0.88 : 1))
            }
            .overlay(alignment: .bottom) {
                if isFocused && !isActive && !dragging {
                    Capsule().fill(tint).frame(width: 12, height: 2).padding(.bottom, 2)
                }
            }
            .onHover { hovered = $0 }
    }
}

private struct MenuPanelHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(spacing: 9) {
            BrandMark(width: 28, tint: colorScheme == .light ? .black : .white)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)

            Text(AppInfo.name)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            if AppInfo.isBeta {
                PanelBetaBadge(text: l10n.s.betaBadgeLabel)
            }
        }
    }
}

struct PanelButtonStyle: ButtonStyle {
    var fill: Color = .clear
    var cornerRadius: CGFloat = 8
    var inset: CGFloat = 0
    var disabledOpacity: Double = 0.5

    func makeBody(configuration: Configuration) -> some View {
        Surface(label: configuration.label, isPressed: configuration.isPressed, fill: fill,
                cornerRadius: cornerRadius, inset: inset, disabledOpacity: disabledOpacity)
    }

    private struct Surface<Label: View>: View {
        let label: Label
        let isPressed: Bool
        let fill: Color
        let cornerRadius: CGFloat
        let inset: CGFloat
        let disabledOpacity: Double
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            let highlight = isEnabled ? (isPressed ? 0.15 : (isHovered ? 0.075 : 0)) : 0

            label
                .background {
                    shape.fill(fill)
                        .overlay { shape.fill(.primary.opacity(highlight)) }
                        .padding(inset)
                        .animation(reduceMotion || isPressed ? nil : .easeOut(duration: 0.14), value: highlight)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: fill)
                }
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : disabledOpacity)
                .onHover { isHovered = $0 }
        }
    }
}

private enum UtilityPanelItem: String, PanelOrderItem, Identifiable {
    // Case order IS the default panel order (PanelLayout.itemOrder falls back
    // to allCases). Screenshot leads in 3.1.13; existing orders that predate it
    // are migrated once without disturbing the rest of the user's layout.
    case screenshot, quickLauncher, appUpdates, cleaner, homebrew, media, clipboard, windowLayout,
         uninstaller, cleanURL, cleaning, screenOCR, colorPicker, cameraPreview, scratchpad,
         commandBar, portManager

    var id: String { rawValue }

    /// The hub feature behind the tile; off in the hub removes it everywhere,
    /// including the edit and hidden lists.
    var feature: AppFeature {
        switch self {
        case .quickLauncher: return .quickLauncher
        case .cleaner: return .cleaner
        case .homebrew: return .homebrew
        case .appUpdates: return .appUpdates
        case .media: return .mediaTools
        case .clipboard: return .clipboardHistory
        case .windowLayout: return .windowLayout
        case .uninstaller: return .uninstaller
        case .cleanURL: return .urlCleaner
        case .cleaning: return .cleaningMode
        case .screenOCR: return .screenOCR
        case .colorPicker: return .colorPicker
        case .screenshot: return .screenshot
        case .cameraPreview: return .cameraPreview
        case .scratchpad: return .scratchpad
        case .commandBar: return .commandBar
        case .portManager: return .portManager
        }
    }
}

struct UtilitiesSection: View {
    let mediaHost: MediaWorkspaceHost
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @State private var showUninstaller = false
    @State private var showCleanerPanel = false
    @State private var showURLCleaner = false
    @State private var showHomebrewPanel = false
    @State private var showAppUpdatesPanel = false
    @State private var showMediaPanel = false
    @State private var showClipboardPanel = false
    @State private var showRecentCapturesPanel = false
    @State private var showWindowLayoutPanel = false
    @State private var showPortManagerPanel = false
    @AppStorage(DefaultsKey.panelUtilityCleaning) private var showCleaning = true
    @AppStorage(DefaultsKey.panelUtilityURLCleaner) private var showCleanURL = true
    @AppStorage(DefaultsKey.panelUtilityUninstaller) private var showUninstallerAction = true
    @AppStorage(DefaultsKey.panelUtilityCleaner) private var showCleanerAction = true
    @AppStorage(DefaultsKey.panelUtilityHomebrew) private var showHomebrew = true
    @AppStorage(DefaultsKey.panelUtilityAppUpdates) private var showAppUpdates = true
    @AppStorage(DefaultsKey.panelUtilityMedia) private var showMedia = true
    @AppStorage(DefaultsKey.panelUtilityClipboard) private var showClipboard = true
    @AppStorage(DefaultsKey.panelUtilityWindowLayout) private var showWindowLayout = true
    @AppStorage(DefaultsKey.panelUtilityScreenOCR) private var showScreenOCR = true
    @AppStorage(DefaultsKey.panelUtilityScreenshot) private var showScreenshot = true
    @AppStorage(DefaultsKey.panelUtilityQuickLauncher) private var showQuickLauncher = true
    @AppStorage(DefaultsKey.panelUtilityColorPicker) private var showColorPicker = true
    @AppStorage(DefaultsKey.panelUtilityCameraPreview) private var showCameraPreview = true
    @AppStorage(DefaultsKey.panelUtilityScratchpad) private var showScratchpad = true
    @AppStorage(DefaultsKey.panelUtilityCommandBar) private var showCommandBar = true
    @AppStorage(DefaultsKey.panelUtilityPortManager) private var showPortManager = true
    @AppStorage(DefaultsKey.clipboardHistoryEnabled) private var clipboardEnabled = false
    @AppStorage(DefaultsKey.panelUtilityOrder) private var utilityOrderRaw = ""
    @State private var draggingItem: UtilityPanelItem?
    var collapsible = true
    var startCleaning: () -> Void

    var body: some View {
        PanelSection(.utilities, title: l10n.s.utilitiesSection, collapsible: collapsible,
                     supportsEditing: true,
                     editButtonVisible: !isHostingUtility,
                     resetAction: resetPanelDefaults) { editing in
            if showUninstaller {
                PanelUninstallerView {
                    showUninstaller = false
                }
            } else if showCleanerPanel {
                PanelCleanerView {
                    showCleanerPanel = false
                }
            } else if showURLCleaner {
                PanelURLCleanerView {
                    showURLCleaner = false
                }
            } else if showHomebrewPanel {
                PanelHomebrewView {
                    showHomebrewPanel = false
                }
            } else if showMediaPanel {
                PanelMediaView(host: mediaHost) {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showMediaPanel = false
                }
            } else if showClipboardPanel {
                PanelClipboardView {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showClipboardPanel = false
                }
            } else if showRecentCapturesPanel {
                PanelRecentCapturesView {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showRecentCapturesPanel = false
                }
            } else if showWindowLayoutPanel {
                PanelWindowLayoutView {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showWindowLayoutPanel = false
                }
            } else if showAppUpdatesPanel {
                PanelAppUpdatesView {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showAppUpdatesPanel = false
                }
            } else if showPortManagerPanel {
                PanelPortManagerView {
                    PanelInteractionState.shared.viewKeepsPopoverOpen = false
                    showPortManagerPanel = false
                }
            } else {
                PanelRowGroup(items: items(editing: editing), showsDragHandles: editing) { item in
                    PanelReorderableItem(item: item,
                                         isEnabled: editing,
                                         previewsAsCard: true,
                                         order: itemOrderBinding,
                                         dragging: $draggingItem) {
                        itemView(item, editing: editing)
                    }
                }
            }
        }
        .onChange(of: hostedUtilityKeepsPopoverOpen) { _, keepsOpen in
            PanelInteractionState.shared.viewKeepsPopoverOpen = keepsOpen
        }
        .onChange(of: hostedSettingsPage) { _, page in
            PanelInteractionState.shared.hostedSettingsPage = page
        }
        .onDisappear {
            // Another section, or a metric, replacing this one takes the
            // tool off screen with it; a closed panel does not, and keeps it.
            PanelInteractionState.shared.viewKeepsPopoverOpen = false
            PanelInteractionState.shared.hostedSettingsPage = nil
        }
    }

    /// The Settings page that belongs to whichever tool the section is
    /// showing, derived from the same state as `isHostingUtility` so every
    /// hosted tool is covered by the one list. Mirrored by the `onChange`
    /// beside it, and cleared only where this section leaves the screen.
    private var hostedSettingsPage: SettingsPage? {
        if showUninstaller { return .uninstaller }
        if showCleanerPanel { return .cleaner }
        if showURLCleaner { return .urlCleaner }
        if showHomebrewPanel { return .homebrew }
        if showMediaPanel { return .media }
        if showClipboardPanel { return .clipboard }
        if showRecentCapturesPanel { return .screenshot }
        if showWindowLayoutPanel { return .windowLayout }
        if showAppUpdatesPanel { return .appUpdates }
        if showPortManagerPanel { return .portManager }
        return nil
    }

    /// True while the section is showing one of the tools instead of its own
    /// list. A hosted tool turns the panel into a work surface, so clicks
    /// elsewhere in the app must not dismiss it.
    private var isHostingUtility: Bool {
        showUninstaller || showCleanerPanel || showURLCleaner || showHomebrewPanel
            || showMediaPanel || showClipboardPanel || showRecentCapturesPanel
            || showWindowLayoutPanel || showAppUpdatesPanel || showPortManagerPanel
    }

    /// Homebrew browsing behaves like an ordinary popover. Other hosted tools
    /// intentionally span interaction with apps and windows outside the panel.
    private var hostedUtilityKeepsPopoverOpen: Bool {
        isHostingUtility && !showHomebrewPanel
    }

    private var cleaningNeedsAccessibility: Bool {
        showCleaning && !permissions.accessibility
    }

    private var cleaningCaption: String {
        cleaningNeedsAccessibility
            ? "\(l10n.s.permissionRequired): \(l10n.s.permissionAccessibility)"
            : l10n.s.cleaningPanelCaption
    }

    private var orderedItems: [UtilityPanelItem] {
        _ = utilityOrderRaw
        return PanelLayout.itemOrder(UtilityPanelItem.self, key: DefaultsKey.panelUtilityOrder)
    }

    private var itemOrderBinding: Binding<[UtilityPanelItem]> {
        Binding {
            orderedItems
        } set: { newValue in
            PanelLayout.setItemOrder(newValue, key: DefaultsKey.panelUtilityOrder)
        }
    }

    private func items(editing: Bool) -> [UtilityPanelItem] {
        orderedItems.filter { $0.feature.isAvailable && (editing || isVisible($0)) }
    }

    private func isVisible(_ item: UtilityPanelItem) -> Bool {
        switch item {
        case .homebrew: return showHomebrew
        case .appUpdates: return showAppUpdates
        case .media: return showMedia
        case .clipboard: return showClipboard
        case .windowLayout: return showWindowLayout
        case .uninstaller: return showUninstallerAction
        case .cleaner: return showCleanerAction
        case .cleanURL: return showCleanURL
        case .cleaning: return showCleaning
        case .screenOCR: return showScreenOCR
        case .colorPicker: return showColorPicker
        case .cameraPreview: return showCameraPreview
        case .scratchpad: return showScratchpad
        case .commandBar: return showCommandBar
        case .quickLauncher: return showQuickLauncher
        case .screenshot: return showScreenshot
        case .portManager: return showPortManager
        }
    }

    @ViewBuilder
    private func itemView(_ item: UtilityPanelItem, editing: Bool) -> some View {
        switch item {
        case .homebrew:
            UtilityActionButton(title: l10n.s.homebrewName,
                                caption: l10n.s.homebrewEnableCaption,
                                systemImage: "shippingbox",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showHomebrew,
                                action: {
                                    showHomebrewPanel = true
                                })
        case .appUpdates:
            UtilityActionButton(title: FeatureStrings.appUpdates(l10n.language).pageTitle,
                                caption: FeatureStrings.appUpdates(l10n.language).panelCaption,
                                systemImage: "arrow.down.app",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showAppUpdates,
                                action: {
                                    showAppUpdatesPanel = true
                                })
        case .media:
            UtilityActionButton(title: l10n.s.mediaName,
                                caption: l10n.s.mediaEnableCaption,
                                systemImage: "photo.on.rectangle.angled",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showMedia,
                                action: {
                                    showMediaPanel = true
                                })
        case .clipboard:
            UtilityActionButton(title: FeatureStrings.clipboard(l10n.language).title,
                                caption: clipboardEnabled
                                    ? FeatureStrings.clipboard(l10n.language).caption
                                    : FeatureStrings.clipboard(l10n.language).disabled,
                                systemImage: "doc.on.clipboard",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showClipboard,
                                captionStaysVisible: !clipboardEnabled,
                                shortcutHint: shortcutHint(.clipboard),
                                action: {
                                    showClipboardPanel = true
                                })
        case .windowLayout:
            UtilityActionButton(title: FeatureStrings.windowLayout(l10n.language).title,
                                caption: FeatureStrings.windowLayout(l10n.language).caption,
                                systemImage: "rectangle.3.group",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showWindowLayout,
                                action: {
                                    showWindowLayoutPanel = true
                                })
        case .uninstaller:
            UtilityActionButton(title: l10n.s.uninstallerName,
                                caption: l10n.s.uninstallerEnableCaption,
                                systemImage: "trash",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showUninstallerAction,
                                action: {
                                    showUninstaller = true
                                })
        case .cleaner:
            UtilityActionButton(title: l10n.s.cleanerName,
                                caption: l10n.s.cleanerPanelCaption,
                                systemImage: "sparkle",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showCleanerAction,
                                action: {
                                    showCleanerPanel = true
                                })
        case .cleanURL:
            UtilityActionButton(title: l10n.s.urlCleanerName,
                                caption: l10n.s.urlCleanerEnableCaption,
                                systemImage: "link",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showCleanURL,
                                action: {
                                    showURLCleaner = true
                                })
        case .cleaning:
            UtilityActionButton(title: l10n.s.cleaningMenuItem,
                                caption: cleaningCaption,
                                systemImage: "keyboard",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showCleaning,
                                needsAttention: cleaningNeedsAccessibility,
                                permissionButtonTitle: l10n.s.permissionRequest,
                                permissionAction: cleaningNeedsAccessibility ? grantAccessibility : nil,
                                action: startCleaning)
        case .screenOCR:
            UtilityActionButton(title: l10n.s.ocrName,
                                caption: ocrCaption,
                                systemImage: "text.viewfinder",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showScreenOCR,
                                needsAttention: !permissions.screenRecording,
                                permissionButtonTitle: l10n.s.permissionRequest,
                                permissionAction: permissions.screenRecording ? nil : grantScreenRecordingPermission,
                                shortcutHint: shortcutHint(.screenOCR),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                        ScreenTextService.shared.capture()
                                    }
                                })
        case .screenshot:
            UtilityActionButton(title: FeatureStrings.screenshot(l10n.language).pageTitle,
                                caption: screenshotCaption,
                                systemImage: "camera.viewfinder",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showScreenshot,
                                needsAttention: !permissions.screenRecording,
                                permissionButtonTitle: l10n.s.permissionRequest,
                                permissionAction: permissions.screenRecording ? nil : grantScreenRecordingPermission,
                                shortcutHint: shortcutHint(.screenshot),
                                accessoryTitle: FeatureStrings.recentCaptures(l10n.language).title,
                                accessorySystemImage: "clock.arrow.circlepath",
                                accessoryAction: showRecentCaptures,
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                        ScreenshotService.shared.capture()
                                    }
                                })
        case .colorPicker:
            UtilityActionButton(title: l10n.s.colorPickerName,
                                caption: l10n.s.colorPickerCaption,
                                systemImage: "eyedropper",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showColorPicker,
                                shortcutHint: shortcutHint(.colorPicker),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        ColorSamplerService.shared.pick()
                                    }
                                })
        case .cameraPreview:
            UtilityActionButton(title: FeatureStrings.cameraPreview(l10n.language).pageTitle,
                                caption: cameraPreviewCaption,
                                systemImage: "web.camera",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showCameraPreview,
                                needsAttention: permissions.camera == .denied,
                                permissionButtonTitle: l10n.s.permissionOpenSettings,
                                permissionAction: permissions.camera == .denied
                                    ? { Permissions.shared.openCameraSettings() }
                                    : nil,
                                shortcutHint: shortcutHint(.cameraPreview),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        CameraPreviewService.shared.show()
                                    }
                                })
        case .scratchpad:
            UtilityActionButton(title: FeatureStrings.scratchpad(l10n.language).pageTitle,
                                caption: FeatureStrings.scratchpad(l10n.language).panelCaption,
                                systemImage: "note.text",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showScratchpad,
                                shortcutHint: shortcutHint(.scratchpad),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        ScratchpadService.shared.show()
                                    }
                                })
        case .quickLauncher:
            UtilityActionButton(title: l10n.s.launcherName,
                                caption: l10n.s.launcherCaption,
                                systemImage: "square.grid.2x2",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showQuickLauncher,
                                shortcutHint: shortcutHint(.quickLauncher),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        QuickLauncherService.shared.show()
                                    }
                                })
        case .commandBar:
            UtilityActionButton(title: FeatureStrings.commandBar(l10n.language).pageTitle,
                                caption: FeatureStrings.commandBar(l10n.language).panelCaption,
                                systemImage: "command",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showCommandBar,
                                shortcutHint: shortcutHint(.commandBar),
                                action: {
                                    appDelegate()?.closePopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        CommandBarService.shared.show()
                                    }
                                })
        case .portManager:
            UtilityActionButton(title: FeatureStrings.portManager(l10n.language).title,
                                caption: FeatureStrings.portManager(l10n.language).listeningCaption,
                                systemImage: "network",
                                isEditing: editing,
                                showsDragHandle: true,
                                visibility: $showPortManager,
                                action: { showPortManagerPanel = true })
        }
    }

    /// The row's key hint: only when the shortcut is actually REGISTERED,
    /// using the same gates the services use (the clipboard needs both the
    /// feature and its shortcut toggle), so the badge never advertises a
    /// combo that does nothing.
    private func shortcutHint(_ role: GlobalShortcutRole) -> String? {
        guard role.isAvailable(using: { $0.isAvailable }),
              role.requiredEnableKeys.allSatisfy({ UserDefaults.standard.bool(forKey: $0) })
        else { return nil }
        return role.assignedShortcut()?.displayString
    }

    private var ocrCaption: String {
        permissions.screenRecording
            ? l10n.s.ocrCaption
            : "\(l10n.s.permissionRequired): \(l10n.s.permissionScreenRecording)"
    }

    private var screenshotCaption: String {
        permissions.screenRecording
            ? FeatureStrings.screenshot(l10n.language).panelCaption
            : "\(l10n.s.permissionRequired): \(l10n.s.permissionScreenRecording)"
    }

    private var cameraPreviewCaption: String {
        permissions.camera == .denied
            ? "\(l10n.s.permissionRequired): \(FeatureStrings.cameraPreview(l10n.language).permName)"
            : FeatureStrings.cameraPreview(l10n.language).panelCaption
    }

    private func grantScreenRecordingPermission() {
        Permissions.shared.requestScreenRecording()
    }

    private func showRecentCaptures() {
        showRecentCapturesPanel = true
    }

    private func resetPanelDefaults() {
        PanelLayout.resetItemOrder(key: DefaultsKey.panelUtilityOrder)
        utilityOrderRaw = ""
        showHomebrew = true
        showAppUpdates = true
        showMedia = true
        showClipboard = true
        showWindowLayout = true
        showUninstallerAction = true
        showCleanerAction = true
        showCleanURL = true
        showCleaning = true
        showScreenOCR = true
        showScreenshot = true
        showColorPicker = true
        showCameraPreview = true
        showScratchpad = true
        showQuickLauncher = true
        showCommandBar = true
        showPortManager = true
    }

    private func grantAccessibility() {
        Permissions.shared.requestAccessibility()
        Permissions.shared.openAccessibilitySettings()
    }
}

private enum ControlPanelItem: String, PanelOrderItem, Identifiable {
    case mouseScroll, smoothScroll, linearScroll, focusFollowsMouse, mouseAcceleration, mouseNavigation, switcher, cutPaste, autoQuit, shelf, windowMaximize, dockPreview, keyDebounce,
         dockClick, dockClickHide, dockClickCycle, middleClick, textSnippets, radialMenu, mouseButtonShortcuts, superKey,
         mouseClickDebounce, spacesOrder

    var id: String { rawValue }

    /// The hub feature behind the toggle; off in the hub removes the row
    /// everywhere, including the edit and hidden lists.
    var feature: AppFeature {
        switch self {
        case .mouseScroll: return .scrollInverter
        case .smoothScroll: return .smoothScroll
        case .linearScroll: return .linearScroll
        case .focusFollowsMouse: return .focusFollowsMouse
        case .mouseAcceleration: return .mouseAcceleration
        case .mouseNavigation: return .mouseNavigation
        case .switcher: return .switcher
        case .cutPaste: return .finderCutPaste
        case .autoQuit: return .autoQuit
        case .shelf: return .shelf
        case .windowMaximize: return .windowMaximizer
        case .dockPreview: return .dockPreview
        case .keyDebounce: return .keyboardDebounce
        case .dockClick, .dockClickHide, .dockClickCycle: return .dockClick
        case .middleClick: return .middleClick
        case .textSnippets: return .textSnippets
        case .spacesOrder: return .spacesOrder
        case .radialMenu: return .radialMenu
        case .mouseButtonShortcuts: return .mouseButtonShortcuts
        case .superKey: return .superKey
        case .mouseClickDebounce: return .mouseClickDebounce
        }
    }
}

/// Groups the quick controls so the section stays short: categories start
/// collapsed and remember whether the user opened them.
private enum ControlCategory: String, CaseIterable, Identifiable {
    case windows, inputDevices, files

    var id: String { rawValue }

    static func category(for item: ControlPanelItem) -> ControlCategory {
        switch item {
        case .switcher, .dockPreview, .dockClick, .dockClickHide, .dockClickCycle, .windowMaximize, .autoQuit, .spacesOrder:
            return .windows
        case .mouseScroll, .smoothScroll, .linearScroll, .focusFollowsMouse, .mouseAcceleration, .mouseNavigation, .mouseButtonShortcuts, .middleClick, .keyDebounce,
             .textSnippets, .radialMenu, .superKey, .mouseClickDebounce:
            return .inputDevices
        case .cutPaste, .shelf:
            return .files
        }
    }
}

struct QuickControlsSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var inverter = ScrollInverter.shared
    @ObservedObject private var switcher = AppSwitcher.shared
    @ObservedObject private var dockPreview = DockPreviewService.shared
    @ObservedObject private var cutPaste = FinderCutPaste.shared
    @ObservedObject private var autoQuit = AutoQuitService.shared
    @ObservedObject private var windowMaximizer = WindowMaximizer.shared
    @ObservedObject private var keyDebounce = KeyboardDebounceService.shared
    @ObservedObject private var middleClick = MiddleClickService.shared
    @ObservedObject private var shelf = ShelfService.shared
    @AppStorage(DefaultsKey.scrollInverterEnabled) private var invertVertical = false
    @AppStorage(DefaultsKey.scrollInverterHorizontalEnabled) private var invertHorizontal = false
    @AppStorage(DefaultsKey.focusFollowsMouseEnabled) private var focusFollowsMouseEnabled = false
    @AppStorage(DefaultsKey.mouseNavigationEnabled) private var mouseNavigationEnabled = false
    @AppStorage(DefaultsKey.switcherEnabled) private var switcherEnabled = true
    @AppStorage(DefaultsKey.switcherShortcut) private var switcherShortcutStorage = GlobalShortcut.switcherDefault.storageValue
    @AppStorage(DefaultsKey.switcherIconRowMode) private var switcherIconRowMode = false
    @AppStorage(DefaultsKey.switcherSimpleMode) private var switcherSimpleMode = false
    @AppStorage(DefaultsKey.dockPreviewEnabled) private var dockPreviewEnabled = false
    @AppStorage(DefaultsKey.finderCutPasteEnabled) private var cutPasteEnabled = false
    @AppStorage(DefaultsKey.autoQuitEnabled) private var autoQuitEnabled = false
    @AppStorage(DefaultsKey.shelfEnabled) private var shelfEnabled = false
    @AppStorage(DefaultsKey.windowMaximizeEnabled) private var windowMaximizeEnabled = false
    @AppStorage(DefaultsKey.keyboardDebounceEnabled) private var keyDebounceEnabled = false
    @AppStorage(DefaultsKey.keyboardDebounceWindowMs) private var keyDebounceWindow = Defaults.defaultKeyboardDebounceWindowMs
    @AppStorage(DefaultsKey.dockClickMinimize) private var dockClickEnabled = false
    @AppStorage(DefaultsKey.dockClickHide) private var dockClickHideEnabled = false
    @AppStorage(DefaultsKey.dockClickCycleWindows) private var dockClickCycleEnabled = false
    @AppStorage(DefaultsKey.spacesOrderEnabled) private var spacesOrderEnabled = false
    @AppStorage(DefaultsKey.middleClickEnabled) private var middleClickEnabled = false
    @AppStorage(DefaultsKey.textSnippetsEnabled) private var textSnippetsEnabled = false
    @AppStorage(DefaultsKey.notchEnabled) private var notchEnabled = false
    @AppStorage(DefaultsKey.panelControlNotch) private var showNotch = true
    @AppStorage(DefaultsKey.radialMenuEnabled) private var radialMenuEnabled = false
    @AppStorage(DefaultsKey.mouseButtonShortcutsEnabled) private var mouseButtonShortcutsEnabled = false
    @AppStorage(DefaultsKey.mouseSpacesGestureEnabled) private var spacesEnabled = false
    @AppStorage(DefaultsKey.superKeyEnabled) private var superKeyEnabled = false
    @AppStorage(DefaultsKey.mouseAccelerationDisabled) private var mouseAccelerationDisabled = false
    @AppStorage(DefaultsKey.linearScrollEnabled) private var linearScrollEnabled = false
    @AppStorage(DefaultsKey.smoothScrollEnabled) private var smoothScrollEnabled = false
    @AppStorage(DefaultsKey.mouseClickDebounceEnabled) private var mouseClickDebounceEnabled = false
    @AppStorage(DefaultsKey.superKeyModifiers) private var superKeyModifierStorage =
        SuperKeySupport.defaultModifierStorageValue
    @AppStorage(DefaultsKey.superKeySource) private var superKeySourceRaw =
        SuperKeySource.capsLock.rawValue
    @AppStorage(DefaultsKey.panelControlMouseScroll) private var showScroll = true
    @AppStorage(DefaultsKey.panelControlLinearScroll) private var showLinearScroll = true
    @AppStorage(DefaultsKey.panelControlSmoothScroll) private var showSmoothScroll = true
    @AppStorage(DefaultsKey.panelControlFocusFollowsMouse) private var showFocusFollowsMouse = true
    @AppStorage(DefaultsKey.panelControlMouseNavigation) private var showMouseNavigation = true
    @AppStorage(DefaultsKey.panelControlSwitcher) private var showSwitcher = true
    @AppStorage(DefaultsKey.panelControlDockPreview) private var showDockPreview = true
    @AppStorage(DefaultsKey.panelControlCutPaste) private var showCutPaste = true
    @AppStorage(DefaultsKey.panelControlAutoQuit) private var showAutoQuit = true
    @AppStorage(DefaultsKey.panelControlShelf) private var showShelf = true
    @AppStorage(DefaultsKey.panelControlWindowMaximize) private var showWindowMaximize = true
    @AppStorage(DefaultsKey.panelControlKeyDebounce) private var showKeyDebounce = true
    @AppStorage(DefaultsKey.panelControlDockClick) private var showDockClick = true
    @AppStorage(DefaultsKey.panelControlDockClickHide) private var showDockClickHide = true
    @AppStorage(DefaultsKey.panelControlDockClickCycle) private var showDockClickCycle = true
    @AppStorage(DefaultsKey.panelControlSpacesOrder) private var showSpacesOrder = true
    @AppStorage(DefaultsKey.panelControlMiddleClick) private var showMiddleClick = true
    @AppStorage(DefaultsKey.panelControlTextSnippets) private var showTextSnippets = true
    @AppStorage(DefaultsKey.panelControlRadialMenu) private var showRadialMenu = true
    @AppStorage(DefaultsKey.panelControlMouseButtonShortcuts) private var showMouseButtonShortcuts = true
    @AppStorage(DefaultsKey.panelControlSuperKey) private var showSuperKey = true
    @AppStorage(DefaultsKey.panelControlMouseAcceleration) private var showMouseAcceleration = true
    @AppStorage(DefaultsKey.panelControlMouseClickDebounce) private var showMouseClickDebounce = true
    @AppStorage(DefaultsKey.panelControlWindowsExpanded) private var windowsExpanded = false
    @AppStorage(DefaultsKey.panelControlInputExpanded) private var inputExpanded = false
    @AppStorage(DefaultsKey.panelControlFilesExpanded) private var filesExpanded = false
    @AppStorage(DefaultsKey.panelControlOrder) private var controlOrderRaw = ""
    @State private var draggingItem: ControlPanelItem?
    var collapsible = true

    var body: some View {
        PanelSection(.controls, title: l10n.s.quickControlsSection, collapsible: collapsible,
                     supportsEditing: true,
                     resetAction: resetPanelDefaults) { editing in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ControlCategory.allCases) { category in
                    categoryView(category, editing: editing)
                }
            }
            .onAppear {
                MiddleClickService.shared.refreshDragGestureConflict()
            }
        }
    }

    @ViewBuilder
    private func categoryView(_ category: ControlCategory, editing: Bool) -> some View {
        let categoryItems = items(editing: editing).filter { ControlCategory.category(for: $0) == category }
        if !categoryItems.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                categoryHeader(category, items: categoryItems, editing: editing)
                if editing || isExpanded(category) {
                    PanelRowGroup(items: categoryItems, showsDragHandles: editing) { item in
                        PanelReorderableItem(item: item,
                                             isEnabled: editing,
                                             previewsAsCard: true,
                                             order: itemOrderBinding,
                                             dragging: $draggingItem) {
                            itemView(item, editing: editing)
                        }
                    }
                }
            }
        }
    }

    private func categoryHeader(_ category: ControlCategory,
                                items categoryItems: [ControlPanelItem],
                                editing: Bool) -> some View {
        let enabledCount = categoryItems.filter(isEnabled).count
        return Button {
            guard !editing else { return }
            withAnimation(.easeOut(duration: 0.15)) {
                setExpanded(category, !isExpanded(category))
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(editing || isExpanded(category) ? 90 : 0))
                Text(title(for: category).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
                Spacer(minLength: 0)
                Text("\(enabledCount)/\(categoryItems.count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(enabledCount > 0 ? Color.accentColor : Color.secondary)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(editing)
    }

    private func title(for category: ControlCategory) -> String {
        switch category {
        case .windows: return l10n.s.panelCategoryWindows
        case .inputDevices: return l10n.s.panelCategoryInput
        case .files: return l10n.s.panelCategoryFiles
        }
    }

    private func isExpanded(_ category: ControlCategory) -> Bool {
        switch category {
        case .windows: return windowsExpanded
        case .inputDevices: return inputExpanded
        case .files: return filesExpanded
        }
    }

    private func setExpanded(_ category: ControlCategory, _ expanded: Bool) {
        switch category {
        case .windows: windowsExpanded = expanded
        case .inputDevices: inputExpanded = expanded
        case .files: filesExpanded = expanded
        }
    }

    private func isEnabled(_ item: ControlPanelItem) -> Bool {
        switch item {
        case .mouseScroll: return scrollDirectionEnabled
        case .smoothScroll: return smoothScrollEnabled
        case .linearScroll: return linearScrollEnabled
        case .focusFollowsMouse: return focusFollowsMouseEnabled
        case .mouseAcceleration: return mouseAccelerationDisabled
        case .mouseNavigation: return mouseNavigationEnabled
        case .switcher: return switcherEnabled
        case .cutPaste: return cutPasteEnabled
        case .autoQuit: return autoQuitEnabled
        case .shelf: return shelfEnabled
        case .windowMaximize: return windowMaximizeEnabled
        case .dockPreview: return dockPreviewEnabled
        case .keyDebounce: return keyDebounceEnabled
        case .dockClick: return dockClickEnabled
        case .dockClickHide: return dockClickHideEnabled
        case .dockClickCycle: return dockClickCycleEnabled
        case .spacesOrder: return spacesOrderEnabled
        case .middleClick: return middleClickEnabled
        case .textSnippets: return textSnippetsEnabled
        case .radialMenu: return radialMenuEnabled
        case .mouseButtonShortcuts: return mouseButtonShortcutsEnabled || spacesEnabled
        case .superKey: return superKeyEnabled
        case .mouseClickDebounce: return mouseClickDebounceEnabled
        }
    }

    /// The simple layout never captures the screen, so the panel must not
    /// nag for Screen Recording while it is active (the Settings page
    /// already follows the same rule).
    private var switcherNeedsScreenRecording: Bool {
        SwitcherSupport.needsScreenRecording(switcherEnabled: switcherEnabled,
                                             simpleMode: switcherSimpleMode,
                                             dockPreviewEnabled: false)
    }

    private var switcherCaption: String {
        guard switcherEnabled else { return l10n.s.switcherEnableCaption }
        if !permissions.accessibility { return missingPermission(l10n.s.permissionAccessibility) }
        if switcherNeedsScreenRecording, !permissions.screenRecording {
            return missingPermission(l10n.s.permissionScreenRecording)
        }
        return l10n.s.switcherEnableCaption
    }

    private var dockPreviewCaption: String {
        guard dockPreviewEnabled else { return l10n.s.dockPreviewEnableCaption }
        if !permissions.accessibility { return missingPermission(l10n.s.permissionAccessibility) }
        if !permissions.screenRecording { return missingPermission(l10n.s.permissionScreenRecording) }
        switch dockPreview.blockedReason {
        case .dockUnavailable: return l10n.s.dockPreviewDockUnavailable
        default:
            return l10n.s.dockPreviewEnableCaption
        }
    }

    private var dockPreviewNeedsAttention: Bool {
        !permissions.accessibility
            || !permissions.screenRecording
            || dockPreview.blockedReason != nil
    }

    private var orderedItems: [ControlPanelItem] {
        _ = controlOrderRaw
        return PanelLayout.itemOrder(ControlPanelItem.self, key: DefaultsKey.panelControlOrder)
    }

    private var itemOrderBinding: Binding<[ControlPanelItem]> {
        Binding {
            orderedItems
        } set: { newValue in
            PanelLayout.setItemOrder(newValue, key: DefaultsKey.panelControlOrder)
        }
    }

    private func items(editing: Bool) -> [ControlPanelItem] {
        orderedItems.filter { $0.feature.isAvailable && (editing || isVisible($0)) }
    }

    private func isVisible(_ item: ControlPanelItem) -> Bool {
        switch item {
        case .mouseScroll: return showScroll
        case .smoothScroll: return showSmoothScroll
        case .linearScroll: return showLinearScroll
        case .focusFollowsMouse: return showFocusFollowsMouse
        case .mouseAcceleration: return showMouseAcceleration
        case .mouseNavigation: return showMouseNavigation
        case .switcher: return showSwitcher
        case .keyDebounce: return showKeyDebounce
        case .cutPaste: return showCutPaste
        case .autoQuit: return showAutoQuit
        case .shelf: return showShelf
        case .windowMaximize: return showWindowMaximize
        case .dockPreview: return showDockPreview
        case .dockClick: return showDockClick
        case .dockClickHide: return showDockClickHide
        case .dockClickCycle: return showDockClickCycle
        case .spacesOrder: return showSpacesOrder
        case .middleClick: return showMiddleClick
        case .textSnippets: return showTextSnippets
        case .radialMenu: return showRadialMenu
        case .mouseButtonShortcuts: return showMouseButtonShortcuts
        case .superKey: return showSuperKey
        case .mouseClickDebounce: return showMouseClickDebounce
        }
    }

    @ViewBuilder
    private func itemView(_ item: ControlPanelItem, editing: Bool) -> some View {
        switch item {
        case .mouseScroll:
            PanelToggleRow(title: l10n.s.invertMouseScroll,
                           caption: caption(l10n.s.invertMouseScrollCaption,
                                            needsAccessibility: scrollDirectionEnabled),
                           systemImage: "computermouse",
                           isOn: scrollDirectionBinding,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showScroll,
                           needsAttention: scrollDirectionEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(scrollDirectionEnabled))
                .onChange(of: scrollDirectionEnabled) { _, enabled in
                    ScrollInverter.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .smoothScroll:
            PanelToggleRow(title: l10n.s.smoothScrollName,
                           caption: caption(l10n.s.smoothScrollCaption,
                                            needsAccessibility: smoothScrollEnabled),
                           systemImage: AppFeature.smoothScroll.symbolName,
                           isOn: $smoothScrollEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showSmoothScroll,
                           needsAttention: smoothScrollEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(smoothScrollEnabled))
                .onChange(of: smoothScrollEnabled) { _, enabled in
                    SmoothScrollService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .linearScroll:
            PanelToggleRow(title: l10n.s.linearScrollName,
                           caption: caption(l10n.s.linearScrollCaption,
                                            needsAccessibility: linearScrollEnabled),
                           systemImage: "arrow.up.and.down.text.horizontal",
                           isOn: $linearScrollEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showLinearScroll,
                           needsAttention: linearScrollEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(linearScrollEnabled))
                .onChange(of: linearScrollEnabled) { _, enabled in
                    ScrollInverter.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .focusFollowsMouse:
            PanelToggleRow(title: l10n.s.focusFollowsMouseName,
                           caption: caption(l10n.s.focusFollowsMouseCaption,
                                            needsAccessibility: focusFollowsMouseEnabled),
                           systemImage: "cursorarrow.and.square.on.square.dashed",
                           isOn: $focusFollowsMouseEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showFocusFollowsMouse,
                           needsAttention: focusFollowsMouseEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(focusFollowsMouseEnabled))
                .onChange(of: focusFollowsMouseEnabled) { _, enabled in
                    FocusFollowsMouseService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .mouseNavigation:
            PanelToggleRow(title: l10n.s.mouseNavigationEnable,
                           caption: caption(l10n.s.mouseNavigationCaption,
                                            needsAccessibility: mouseNavigationEnabled),
                           systemImage: "arrow.left.arrow.right",
                           isOn: $mouseNavigationEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showMouseNavigation,
                           needsAttention: mouseNavigationEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(mouseNavigationEnabled))
                .onChange(of: mouseNavigationEnabled) { _, enabled in
                    MouseNavigationService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .switcher:
            VStack(alignment: .leading, spacing: 0) {
                PanelToggleRow(title: l10n.s.switcherSection,
                               caption: switcherCaption,
                               systemImage: "rectangle.on.rectangle",
                               isOn: $switcherEnabled,
                               isEditing: editing,
                               showsDragHandle: true,
                               visibility: $showSwitcher,
                               needsAttention: switcherEnabled && (!permissions.accessibility
                                   || (switcherNeedsScreenRecording && !permissions.screenRecording)),
                               permissionButtonTitle: l10n.s.permissionRequest,
                               permissionAction: switcherPermissionAction)
                    .onChange(of: switcherEnabled) { _, enabled in
                        AppSwitcher.shared.syncWithPreferences()
                        guard enabled else { return }
                        if !permissions.accessibility {
                            grantAccessibility()
                        } else if switcherNeedsScreenRecording, !permissions.screenRecording {
                            grantScreenRecording()
                        }
                    }
                if switcherEnabled && !editing {
                    switcherIconRowOption
                }
            }
        case .keyDebounce:
            VStack(alignment: .leading, spacing: 0) {
                PanelToggleRow(title: l10n.s.keyDebounceName,
                               caption: keyDebounceCaption,
                               systemImage: "keyboard",
                               isOn: $keyDebounceEnabled,
                               isEditing: editing,
                               showsDragHandle: true,
                               visibility: $showKeyDebounce,
                               needsAttention: keyDebounceEnabled && !permissions.accessibility,
                               permissionButtonTitle: l10n.s.permissionRequest,
                               permissionAction: accessibilityPermissionAction(keyDebounceEnabled))
                    .onChange(of: keyDebounceEnabled) { _, enabled in
                        KeyboardDebounceService.shared.syncWithPreferences()
                        requestAccessibilityIfNeeded(enabled)
                    }
                if keyDebounceEnabled && !editing {
                    keyDebounceWindowControl
                }
            }
        case .cutPaste:
            PanelToggleRow(title: l10n.s.cutPasteName,
                           caption: caption(l10n.s.cutPasteEnableCaption, needsAccessibility: cutPasteEnabled),
                           systemImage: "scissors",
                           isOn: $cutPasteEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showCutPaste,
                           needsAttention: cutPasteEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(cutPasteEnabled))
                .onChange(of: cutPasteEnabled) { _, enabled in
                    FinderCutPaste.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .autoQuit:
            PanelToggleRow(title: l10n.s.autoQuitName,
                           caption: caption(l10n.s.autoQuitEnableCaption, needsAccessibility: autoQuitEnabled),
                           systemImage: "xmark.rectangle",
                           isOn: $autoQuitEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showAutoQuit,
                           needsAttention: autoQuitEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(autoQuitEnabled))
                .onChange(of: autoQuitEnabled) { _, enabled in
                    AutoQuitService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .shelf:
            PanelToggleRow(title: l10n.s.shelfName,
                           caption: l10n.s.shelfEnableCaption,
                           systemImage: "tray.full",
                           isOn: $shelfEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showShelf,
                           accessoryTitle: shelfEnabled && shelf.itemCount > 0
                               ? "\(l10n.s.shelfMenuItem) (\(shelf.itemCount))" : nil,
                           accessoryAction: {
                               appDelegate()?.closePopover()
                               ShelfService.shared.expandDocked()
                           })
                .onChange(of: shelfEnabled) { _, _ in
                    ShelfService.shared.syncWithPreferences()
                }
        case .windowMaximize:
            PanelToggleRow(title: l10n.s.windowMaximizeName,
                           caption: caption(l10n.s.windowMaximizeCaption, needsAccessibility: windowMaximizeEnabled),
                           systemImage: "arrow.up.left.and.arrow.down.right",
                           isOn: $windowMaximizeEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showWindowMaximize,
                           needsAttention: windowMaximizeEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(windowMaximizeEnabled))
                .onChange(of: windowMaximizeEnabled) { _, enabled in
                    WindowMaximizer.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .dockPreview:
            PanelToggleRow(title: l10n.s.dockPreviewName,
                           caption: dockPreviewCaption,
                           systemImage: "dock.rectangle",
                           isOn: $dockPreviewEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showDockPreview,
                           needsAttention: dockPreviewEnabled && dockPreviewNeedsAttention,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: dockPreviewPermissionAction)
                .onChange(of: dockPreviewEnabled) { _, enabled in
                    DockPreviewService.shared.syncWithPreferences()
                    guard enabled else { return }
                    if !permissions.accessibility {
                        grantAccessibility()
                    } else if !permissions.screenRecording {
                        grantScreenRecording()
                    }
                }
        case .dockClick:
            PanelToggleRow(title: l10n.s.dockClickMinimize,
                           caption: caption(l10n.s.dockClickMinimizeCaption, needsAccessibility: dockClickEnabled),
                           systemImage: "dock.arrow.down.rectangle",
                           isOn: $dockClickEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showDockClick,
                           needsAttention: dockClickEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(dockClickEnabled))
                .onChange(of: dockClickEnabled) { _, enabled in
                    if enabled { dockClickHideEnabled = false }
                    DockClickService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .dockClickHide:
            PanelToggleRow(title: l10n.s.dockClickHide,
                           caption: caption(l10n.s.dockClickHideCaption, needsAccessibility: dockClickHideEnabled),
                           systemImage: "eye.slash",
                           isOn: $dockClickHideEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showDockClickHide,
                           needsAttention: dockClickHideEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(dockClickHideEnabled))
                .onChange(of: dockClickHideEnabled) { _, enabled in
                    if enabled { dockClickEnabled = false }
                    DockClickService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .dockClickCycle:
            PanelToggleRow(title: l10n.s.dockClickCycleWindows,
                           caption: caption(l10n.s.dockClickCycleWindowsCaption, needsAccessibility: dockClickCycleEnabled),
                           systemImage: "dock.rectangle",
                           isOn: $dockClickCycleEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showDockClickCycle,
                           needsAttention: dockClickCycleEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(dockClickCycleEnabled))
                .onChange(of: dockClickCycleEnabled) { _, enabled in
                    DockClickService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .middleClick:
            PanelToggleRow(title: l10n.s.middleClickEnable,
                           caption: middleClickCaption,
                           systemImage: "cursorarrow.click.2",
                           isOn: $middleClickEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showMiddleClick,
                           needsAttention: middleClickEnabled
                               && (!permissions.accessibility || middleClick.touchDeviceMissing),
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(middleClickEnabled))
                .onChange(of: middleClickEnabled) { _, enabled in
                    MiddleClickService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .textSnippets:
            let snippetStrings = FeatureStrings.snippets(l10n.language)
            PanelToggleRow(title: snippetStrings.pageTitle,
                           caption: caption(snippetStrings.enableCaption, needsAccessibility: textSnippetsEnabled),
                           systemImage: "text.append",
                           isOn: $textSnippetsEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showTextSnippets,
                           needsAttention: textSnippetsEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(textSnippetsEnabled),
                           accessoryTitle: textSnippetsEnabled ? snippetStrings.manageButton : nil,
                           accessoryAction: {
                               SettingsRouter.shared.page = .textSnippets
                               appDelegate()?.openSettingsWindow()
                           })
                .onChange(of: textSnippetsEnabled) { _, enabled in
                    TextSnippetService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .radialMenu:
            let radialStrings = FeatureStrings.radialMenu(l10n.language)
            // Only wheels that press keys for the user (shortcut or media
            // slices) or watch a side button involve Accessibility.
            let needsAccessibility = RadialMenuSupport.needsAccessibility(
                RadialMenuSupport.decodeProfiles(UserDefaults.standard.data(forKey: DefaultsKey.radialMenuProfiles)))
            PanelToggleRow(title: radialStrings.pageTitle,
                           caption: radialMenuEnabled && needsAccessibility && !permissions.accessibility
                               ? missingPermission(l10n.s.permissionAccessibility)
                               : radialStrings.panelCaption,
                           systemImage: "circle.grid.cross",
                           isOn: $radialMenuEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showRadialMenu,
                           needsAttention: radialMenuEnabled && needsAccessibility
                               && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: needsAccessibility
                               ? accessibilityPermissionAction(radialMenuEnabled)
                               : nil,
                           accessoryTitle: radialMenuEnabled ? radialStrings.manageButton : nil,
                           accessoryAction: {
                               SettingsRouter.shared.page = .radialMenu
                               appDelegate()?.openSettingsWindow()
                           })
                .onChange(of: radialMenuEnabled) { _, enabled in
                    RadialMenuService.shared.syncWithPreferences()
                    if needsAccessibility {
                        requestAccessibilityIfNeeded(enabled)
                    }
                }
        case .mouseButtonShortcuts:
            let buttonStrings = FeatureStrings.mouseButtons(l10n.language)
            // Either switch drives the same tap and needs the same grant
            // (issue #1012), so every surface on this row reads them
            // together. Widening one and not the rest is what leaves the
            // row asking for a permission its own button cannot grant.
            let buttonsEngaged = mouseButtonShortcutsEnabled || spacesEnabled
            PanelToggleRow(title: buttonStrings.pageTitle,
                           caption: caption(buttonStrings.panelCaption,
                                            needsAccessibility: buttonsEngaged),
                           systemImage: "button.programmable",
                           isOn: $mouseButtonShortcutsEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showMouseButtonShortcuts,
                           needsAttention: buttonsEngaged && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(buttonsEngaged),
                           accessoryTitle: buttonsEngaged ? buttonStrings.manageButton : nil,
                           accessoryAction: {
                               SettingsRouter.shared.page = .mouse
                               appDelegate()?.openSettingsWindow()
                           })
                .onChange(of: mouseButtonShortcutsEnabled) { _, enabled in
                    MouseButtonShortcutService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .superKey:
            let superKeyStrings = FeatureStrings.superKey(l10n.language)
            let superKeySource = SuperKeySource.sanitized(superKeySourceRaw)
            let keyCaps = SuperKeySupport.modifiers(from: superKeyModifierStorage).keyCaps.joined()
            let modifierCaption = String(
                format: superKeyStrings.panelCaptionFormat,
                superKeyStrings.sourceLabel(superKeySource),
                keyCaps
            )
            // Issue #2896: while the key is on with Accessibility, the
            // Settings link names the mapping. Only the key and its key caps,
            // because the sentence gets cut in a mini button at the panel
            // width in several languages (in Italian the cut hides the key
            // caps). Without Accessibility nothing is mapped yet, so the link
            // keeps Set up… beside the warning, and a switched-off row shows
            // no link, like Text Snippets, Radial Menu and Mouse buttons.
            let mappingLabel = "\(superKeyStrings.sourceLabel(superKeySource)) \(keyCaps)"
            PanelToggleRow(title: superKeyStrings.pageTitle,
                           caption: caption(modifierCaption,
                                            needsAccessibility: superKeyEnabled),
                           systemImage: superKeySource.systemImage,
                           isOn: $superKeyEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showSuperKey,
                           needsAttention: superKeyEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(superKeyEnabled),
                           accessoryTitle: superKeyEnabled
                               ? (permissions.accessibility ? mappingLabel : superKeyStrings.manageButton)
                               : nil,
                           accessoryAction: {
                               SettingsRouter.shared.page = .superKey
                               appDelegate()?.openSettingsWindow()
                           })
                .onChange(of: superKeyEnabled) { _, enabled in
                    SuperKeyService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        case .mouseAcceleration:
            PanelToggleRow(title: l10n.s.mouseAccelerationName,
                           caption: l10n.s.mouseAccelerationCaption,
                           systemImage: "cursorarrow.rays",
                           isOn: $mouseAccelerationDisabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showMouseAcceleration)
                .onChange(of: mouseAccelerationDisabled) { _, _ in
                    MouseAccelerationService.shared.syncWithPreferences()
                }
        case .spacesOrder:
            PanelToggleRow(title: l10n.s.spacesOrderName,
                           caption: l10n.s.spacesOrderCaption,
                           systemImage: "rectangle.split.3x1",
                           isOn: $spacesOrderEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showSpacesOrder)
                .onChange(of: spacesOrderEnabled) { _, _ in
                    SpacesOrderHold.shared.syncWithPreferences()
                }
        case .mouseClickDebounce:
            let debounceStrings = FeatureStrings.mouseClickDebounce(l10n.language)
            PanelToggleRow(title: debounceStrings.title,
                           caption: caption(debounceStrings.caption,
                                            needsAccessibility: mouseClickDebounceEnabled),
                           systemImage: "cursorarrow.click",
                           isOn: $mouseClickDebounceEnabled,
                           isEditing: editing,
                           showsDragHandle: true,
                           visibility: $showMouseClickDebounce,
                           needsAttention: mouseClickDebounceEnabled && !permissions.accessibility,
                           permissionButtonTitle: l10n.s.permissionRequest,
                           permissionAction: accessibilityPermissionAction(mouseClickDebounceEnabled))
                .onChange(of: mouseClickDebounceEnabled) { _, enabled in
                    MouseClickDebounceService.shared.syncWithPreferences()
                    requestAccessibilityIfNeeded(enabled)
                }
        }
    }

    private var middleClickCaption: String {
        guard middleClickEnabled else { return l10n.s.middleClickEnableCaption }
        if !permissions.accessibility { return missingPermission(l10n.s.permissionAccessibility) }
        // Without a readable trackpad, turning off three-finger drag would not help yet.
        if middleClick.touchDeviceMissing { return l10n.s.middleClickNoTrackpad }
        if middleClick.systemDragGestureConflict { return l10n.s.middleClickDragConflict }
        return l10n.s.middleClickEnableCaption
    }

    private func resetPanelDefaults() {
        PanelLayout.resetItemOrder(key: DefaultsKey.panelControlOrder)
        controlOrderRaw = ""
        showScroll = true
        showFocusFollowsMouse = true
        showMouseNavigation = true
        showSwitcher = true
        showCutPaste = true
        showAutoQuit = true
        showShelf = true
        showWindowMaximize = true
        showDockPreview = true
        showKeyDebounce = true
        showDockClick = true
        showDockClickHide = true
        showDockClickCycle = true
        showSpacesOrder = true
        showMiddleClick = true
        showTextSnippets = true
        showRadialMenu = true
        showMouseButtonShortcuts = true
        showSuperKey = true
        showMouseAcceleration = true
        showLinearScroll = true
        showSmoothScroll = true
        showMouseClickDebounce = true
        windowsExpanded = false
        inputExpanded = false
        filesExpanded = false
    }

    private func caption(_ text: String, needsAccessibility: Bool) -> String {
        needsAccessibility && !permissions.accessibility
            ? missingPermission(l10n.s.permissionAccessibility)
            : text
    }

    private func missingPermission(_ name: String) -> String {
        "\(l10n.s.permissionRequired): \(name)"
    }

    private func requestAccessibilityIfNeeded(_ enabled: Bool) {
        guard enabled, !permissions.accessibility else { return }
        grantAccessibility()
    }

    private var keyDebounceCaption: String {
        guard keyDebounceEnabled else { return l10n.s.keyDebounceCaption }
        guard permissions.accessibility else { return missingPermission(l10n.s.permissionAccessibility) }
        let window = Defaults.sanitizedKeyboardDebounceWindow(keyDebounceWindow)
        return "\(l10n.s.keyDebounceGlobalWindow): \(window) ms"
    }

    private var keyDebounceWindowControl: some View {
        Stepper(value: keyDebounceWindowBinding,
                in: Defaults.allowedKeyboardDebounceWindowRange,
                step: Defaults.keyboardDebounceWindowStep) {
            HStack(spacing: 6) {
                Text(l10n.s.keyDebounceGlobalWindow)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("\(Defaults.sanitizedKeyboardDebounceWindow(keyDebounceWindow)) ms")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .controlSize(.small)
        .panelSubRowInsets()
    }

    private var keyDebounceWindowBinding: Binding<Int> {
        Binding {
            Defaults.sanitizedKeyboardDebounceWindow(keyDebounceWindow)
        } set: { value in
            keyDebounceWindow = Defaults.sanitizedKeyboardDebounceWindow(value)
            KeyboardDebounceService.shared.syncWithPreferences()
        }
    }

    private var scrollDirectionEnabled: Bool {
        invertVertical || invertHorizontal
    }

    private var scrollDirectionBinding: Binding<Bool> {
        Binding {
            scrollDirectionEnabled
        } set: { enabled in
            invertVertical = enabled
            invertHorizontal = enabled
        }
    }

    private func accessibilityPermissionAction(_ enabled: Bool) -> (() -> Void)? {
        guard enabled, !permissions.accessibility else { return nil }
        return { grantAccessibility() }
    }

    private var switcherShortcutDisplayString: String {
        (GlobalShortcut(storageValue: switcherShortcutStorage) ?? .switcherDefault).displayString
    }

    private var switcherIconRowOption: some View {
        HStack(spacing: 8) {
            let title = String(format: l10n.s.switcherIconRowMode, switcherShortcutDisplayString)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Toggle(title, isOn: $switcherIconRowMode)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(switcherSimpleMode)
                .accessibilityHint(l10n.s.switcherIconRowModeCaption)
                .onChange(of: switcherIconRowMode) { _, _ in
                    AppSwitcher.shared.syncWithPreferences()
                }
        }
        .help(l10n.s.switcherIconRowModeCaption)
        .panelSubRowInsets()
    }

    private var switcherPermissionAction: (() -> Void)? {
        guard switcherEnabled else { return nil }
        if !permissions.accessibility {
            return { grantAccessibility() }
        }
        if switcherNeedsScreenRecording, !permissions.screenRecording {
            return { grantScreenRecording() }
        }
        return nil
    }

    private var dockPreviewPermissionAction: (() -> Void)? {
        guard dockPreviewEnabled else { return nil }
        if !permissions.accessibility {
            return { grantAccessibility() }
        }
        if !permissions.screenRecording {
            return { grantScreenRecording() }
        }
        return nil
    }

    private func grantAccessibility() {
        Permissions.shared.requestAccessibility()
        Permissions.shared.openAccessibilitySettings()
    }

    private func grantScreenRecording() {
        Permissions.shared.requestScreenRecording()
        Permissions.shared.openScreenRecordingSettings()
    }
}

// Internal (not private): the quick toggles tab builds its rows from the same
// component, so every action row in the panel looks and behaves the same.
struct UtilityActionButton: View {
    let title: String
    let caption: String
    let systemImage: String
    var badge: String? = nil
    var isEditing = false
    var showsDragHandle = false
    var visibility: Binding<Bool>? = nil
    var needsAttention = false
    /// The caption reports something happening now or warns about a side
    /// effect (a recording's time, a failed action, the Finder restarting),
    /// so it stays on the row the way a permission note does. Any other
    /// caption only describes the tool.
    var captionStaysVisible = false
    var permissionButtonTitle: String? = nil
    var permissionAction: (() -> Void)? = nil
    /// The feature's enabled global shortcut, shown as a quiet key hint so
    /// the panel row doubles as a reminder that the keyboard path exists.
    var shortcutHint: String? = nil
    var accessoryTitle: String? = nil
    var accessorySystemImage: String? = nil
    var accessoryAction: (() -> Void)? = nil
    let action: () -> Void
    var body: some View {
        Group {
            if isEditing {
                rowContent(showChevron: false)
                    .panelRowInsets()
            } else if permissionAction != nil || accessoryAction != nil {
                VStack(alignment: .leading, spacing: 7) {
                    if permissionAction != nil {
                        rowContent(showChevron: false)
                    } else {
                        mainButton
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        if permissionAction != nil {
                            permissionButton
                        }
                        accessoryButton
                    }
                    .padding(.leading, 31)
                }
                .panelRowInsets()
            } else {
                Button(action: action) {
                    rowContent(showChevron: true)
                        .panelRowInsets()
                }
                .buttonStyle(PanelButtonStyle(inset: 3))
            }
        }
        .panelRowDescription(showsCaption ? nil : caption)
    }

    /// The panel is where tools are used, and the Features page and Settings
    /// explain them. A plain description waits in the tooltip and the
    /// VoiceOver help, so the list stays one line per tool. It comes back in
    /// edit mode, where deciding what to keep is the whole point.
    private var showsCaption: Bool {
        needsAttention || captionStaysVisible || isEditing
    }

    private var mainButton: some View {
        Button(action: action) {
            rowContent(showChevron: true)
        }
        .buttonStyle(PanelButtonStyle())
    }

    @ViewBuilder
    private var accessoryButton: some View {
        if let accessoryTitle, let accessoryAction {
            Button(action: accessoryAction) {
                Label(accessoryTitle, systemImage: accessorySystemImage ?? "clock")
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
    }

    private func rowContent(showChevron: Bool) -> some View {
        HStack(spacing: PanelRowMetrics.iconSpacing) {
            if isEditing && showsDragHandle {
                PanelDragHandle()
            }
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: PanelRowMetrics.iconWidth)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isHiddenInEditor ? Color.secondary : Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge {
                        PanelBetaBadge(text: badge)
                    }
                }
                if showsCaption {
                    Text(caption)
                        .font(.system(size: 10))
                        .foregroundStyle(captionColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if isEditing, let visibility {
                if !visibility.wrappedValue {
                    PanelHiddenBadge()
                }
                PanelInlineHideButton(isVisible: visibility)
            } else {
                if let shortcutHint {
                    Text(shortcutHint)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var permissionButton: some View {
        Button {
            permissionAction?()
        } label: {
            Label(permissionButtonTitle ?? "", systemImage: "hand.raised.fill")
                .font(.system(size: 10, weight: .semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private var iconColor: Color {
        if isHiddenInEditor { return .secondary }
        return needsAttention ? .orange : .accentColor
    }

    private var captionColor: Color {
        if isHiddenInEditor { return Color.secondary.opacity(0.55) }
        return needsAttention ? .orange : .secondary
    }

    private var isHiddenInEditor: Bool {
        isEditing && visibility?.wrappedValue == false
    }
}


/// Shared switch row used by Quick Controls and Quick toggles.
struct PanelToggleRow: View {
    let title: String
    let caption: String
    let systemImage: String
    @Binding var isOn: Bool
    var badge: String? = nil
    var isEditing = false
    var showsDragHandle = false
    var visibility: Binding<Bool>? = nil
    var isActive = false
    var activeText: String? = nil
    var needsAttention = false
    var permissionButtonTitle: String? = nil
    var permissionAction: (() -> Void)? = nil
    /// Optional inline action under the title (e.g. "Open the shelf (3)"),
    /// shown only outside edit mode.
    var accessoryTitle: String? = nil
    var accessoryAction: (() -> Void)? = nil

    var body: some View {
        rowContent
            .panelRowInsets()
            .panelRowDescription(showsCaption ? nil : caption)
    }

    /// Only a problem to fix is spelled out on the row, and every description
    /// in edit mode. Otherwise what the switch does is the tooltip, like on
    /// every other panel row.
    private var showsCaption: Bool {
        needsAttention || isEditing
    }

    private var rowContent: some View {
        HStack(spacing: PanelRowMetrics.iconSpacing) {
            if isEditing && showsDragHandle {
                PanelDragHandle()
            }
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: PanelRowMetrics.iconWidth)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isHiddenInEditor ? Color.secondary : Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge {
                        PanelBetaBadge(text: badge)
                    }
                }
                if showsCaption {
                    Text(caption)
                        .font(.system(size: 10))
                        .foregroundStyle(captionColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if isActive, let activeText {
                    Label(activeText, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
                if needsAttention, let permissionAction {
                    Button {
                        permissionAction()
                    } label: {
                        Label(permissionButtonTitle ?? "", systemImage: "hand.raised.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                if !isEditing, let accessoryTitle, let accessoryAction {
                    Button {
                        accessoryAction()
                    } label: {
                        Label(accessoryTitle, systemImage: "arrow.up.forward.square")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            Spacer(minLength: 0)
            trailingControl
        }
    }

    @ViewBuilder
    private var trailingControl: some View {
        if isEditing, let visibility {
            if !visibility.wrappedValue {
                PanelHiddenBadge()
            }
            PanelInlineHideButton(isVisible: visibility)
        } else {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .controlSize(.small)
                .toggleStyle(.switch)
                .accessibilityHint(showsCaption ? "" : caption)
        }
    }

    private var iconColor: Color {
        if isHiddenInEditor { return .secondary }
        if needsAttention { return .orange }
        return isOn ? .accentColor : .secondary
    }

    private var captionColor: Color {
        if isHiddenInEditor { return Color.secondary.opacity(0.55) }
        return needsAttention ? .orange : .secondary
    }

    private var isHiddenInEditor: Bool {
        isEditing && visibility?.wrappedValue == false
    }
}

// MARK: - Grouped rows

/// Spacing shared by the rows inside a `PanelRowGroup`. The insets match
/// the padding of the other panel cards, so a row's text lines up with
/// them, and separators start under the titles rather than the icons.
enum PanelRowMetrics {
    static let iconWidth: CGFloat = 22
    static let iconSpacing: CGFloat = 9
    static let dragHandleWidth: CGFloat = 16

    static func horizontalInset(island: Bool) -> CGFloat { island ? 12 : 10 }

    static func verticalInset(island: Bool) -> CGFloat { island ? 10 : 8 }

    static func separatorInset(island: Bool) -> CGFloat {
        horizontalInset(island: island) + iconWidth + iconSpacing
    }
}

/// One card for a list of panel rows, split by hairlines the way the mixer
/// lists its apps: a long list reads as one block instead of a stack of
/// separate boxes, and every row stays its own target.
struct PanelRowGroup<Item: Hashable, Row: View>: View {
    let items: [Item]
    /// Edit mode puts a drag handle before every icon, so the separators
    /// move over with the titles.
    var showsDragHandles = false
    @ViewBuilder let row: (Item) -> Row
    @Environment(\.notchPresentation) private var notchPresentation

    var body: some View {
        if !items.isEmpty {
            rows
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                if index > 0 {
                    Divider()
                        .padding(.leading, PanelRowMetrics.separatorInset(island: notchPresentation)
                                    + (showsDragHandles ? PanelRowMetrics.dragHandleWidth + PanelRowMetrics.iconSpacing : 0))
                        .padding(.trailing, PanelRowMetrics.horizontalInset(island: notchPresentation))
                        .accessibilityHidden(true)
                }
                row(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelCard(interactive: false, padded: false)
    }
}

private struct PanelRowInsets: ViewModifier {
    @Environment(\.notchPresentation) private var notchPresentation

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, PanelRowMetrics.horizontalInset(island: notchPresentation))
            .padding(.vertical, PanelRowMetrics.verticalInset(island: notchPresentation))
    }
}

private struct PanelSubRowInsets: ViewModifier {
    @Environment(\.notchPresentation) private var notchPresentation

    func body(content: Content) -> some View {
        content
            .padding(.leading, PanelRowMetrics.separatorInset(island: notchPresentation))
            .padding(.trailing, PanelRowMetrics.horizontalInset(island: notchPresentation))
            .padding(.bottom, PanelRowMetrics.verticalInset(island: notchPresentation))
    }
}

extension View {
    /// The padding a row gets inside a `PanelRowGroup`.
    func panelRowInsets() -> some View {
        modifier(PanelRowInsets())
    }

    /// An option that belongs to the row above it, such as the switcher's
    /// large icons, lined up under that row's title.
    func panelSubRowInsets() -> some View {
        modifier(PanelSubRowInsets())
    }

    /// A row's description as its tooltip, and through it the VoiceOver
    /// help, whenever the row does not print it. An empty help keeps the
    /// row one view while its caption comes and goes, so a switch that turns
    /// on into a permission note is not rebuilt mid-animation.
    func panelRowDescription(_ description: String?) -> some View {
        help(description ?? "")
    }
}

/// A small "Beta" pill, used to flag a control as still experimental.
struct PanelBetaBadge: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 8, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(.orange)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                Capsule(style: .continuous).fill(Color.orange.opacity(0.16))
            )
            .overlay(
                Capsule(style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.5)
            )
            .accessibilityLabel(text)
    }
}

// MARK: - Overlay scroll container

/// A vertical scroll container that always uses an overlay scroller, so it never
/// reserves a legacy gutter on the right (which, when the system is set to always
/// show scroll bars, would push the fixed-width panel content off-center). The
/// content is pinned to the full width and reports its natural height back after
/// every layout pass, so the popover sizes itself to fit and only scrolls once the
/// content is taller than the screen.
private struct OverlayScrollView<Content: View>: NSViewRepresentable {
    @Binding var measuredHeight: CGFloat
    let content: Content

    init(measuredHeight: Binding<CGFloat>, @ViewBuilder content: () -> Content) {
        _measuredHeight = measuredHeight
        self.content = content()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let host = HeightReportingHostingView(rootView: content)
        host.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = host
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: clip.topAnchor),
            host.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            host.widthAnchor.constraint(equalTo: clip.widthAnchor),
        ])
        context.coordinator.host = host
        installReporter(on: host)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        scroll.scrollerStyle = .overlay
        guard let host = context.coordinator.host else { return }
        host.rootView = content
        installReporter(on: host)               // re-bind to the latest measuredHeight
        let h = host.fittingSize.height          // catch content changes with no new layout pass
        if h > 1, abs(h - measuredHeight) > 0.5 {
            DispatchQueue.main.async { measuredHeight = h }
        }
    }

    /// Wire the hosting view to report its natural height into `measuredHeight`
    /// after every AppKit layout pass — including the frames of a collapse/expand
    /// animation — so the popover tracks the real content height instead of a
    /// single stale reading taken when SwiftUI happened to re-run updateNSView.
    /// The 0.5pt guard also breaks the measure → resize → measure feedback loop.
    private func installReporter(on host: HeightReportingHostingView<Content>) {
        let binding = $measuredHeight
        host.onLayout = { [weak host] in
            guard let host else { return }
            let h = host.fittingSize.height
            guard h > 1, abs(h - binding.wrappedValue) > 0.5 else { return }
            DispatchQueue.main.async { binding.wrappedValue = h }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var host: HeightReportingHostingView<Content>? }
}

/// An `NSHostingView` that fires `onLayout` after each AppKit layout pass. The
/// menu panel uses it because collapsing or expanding a section flips state inside
/// this view's own SwiftUI graph and never re-runs the surrounding `updateNSView`
/// — so the height has to be read from here, where the change actually lands.
private final class HeightReportingHostingView<Content: View>: NSHostingView<Content> {
    var onLayout: (() -> Void)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        onLayout?()
    }
}

private struct MenuPanelHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private extension View {
    func reportHeight(_ height: Binding<CGFloat>) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: MenuPanelHeightPreferenceKey.self,
                                       value: proxy.size.height)
            }
        )
        .onPreferenceChange(MenuPanelHeightPreferenceKey.self) { value in
            guard abs(value - height.wrappedValue) > 0.5 else { return }
            DispatchQueue.main.async {
                height.wrappedValue = value
            }
        }
    }
}

// MARK: - Keep awake

struct KeepAwakeCard: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var awake = KeepAwakeManager.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.defaultDuration) private var defaultDuration: Int = 0
    @AppStorage(DefaultsKey.keepAwakeAutoStart) private var keepAwakeAutoStart = false
    @AppStorage(DefaultsKey.keepAwakeAllowDisplaySleep) private var keepAwakeAllowDisplaySleep = false
    @AppStorage(DefaultsKey.keepAwakeExternalDisplay) private var keepAwakeExternalDisplay = false
    @AppStorage(DefaultsKey.keepAwakeConnectedToPower) private var keepAwakeConnectedToPower = false
    @AppStorage(DefaultsKey.keepAwakeRunningApps) private var keepAwakeRunningApps = false
    @AppStorage(DefaultsKey.keepAwakePauseWhenLocked) private var keepAwakePauseWhenLocked = false
    @AppStorage(DefaultsKey.keepAwakeIconTint) private var keepAwakeIconTint = KeepAwakeIconTint.orange.rawValue
    @AppStorage(DefaultsKey.keepAwakeActiveIcon) private var keepAwakeActiveIcon = KeepAwakeActiveIcon.vorssaint.rawValue
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleEnabled) private var keepAwakeMouseJiggle = false
    @AppStorage(DefaultsKey.keepAwakeMouseJiggleInterval) private var keepAwakeMouseJiggleInterval = 5
    @State private var optionsExpanded = false
    @State private var automationExpanded = false
    /// The last started end time, which the popover opens on.
    @AppStorage(DefaultsKey.keepAwakeUntilTime) private var savedUntilTime = 0.0
    /// An edit not started yet; only starting saves it, so the switch keeps
    /// restarting the session that actually ran.
    @State private var untilDraft: Date?

    /// Only the hour and minute matter; `resolvedUntilDate` picks the next one.
    private var untilTime: Binding<Date> {
        Binding(
            get: {
                untilDraft ?? (savedUntilTime > 0 ? Date(timeIntervalSinceReferenceDate: savedUntilTime)
                    : Date().addingTimeInterval(3600))
            },
            set: { untilDraft = $0 }
        )
    }
    var collapsible = true

    var body: some View {
        // The collapsible header supplies the "Keep awake" title, so the card's
        // first row is just the live status and the on/off switch.
        PanelSection(.keepAwake, title: l10n.s.keepAwakeTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if awake.isActive, awake.endDate != nil {
                        // Beside the extend chips a narrow panel has no room for the
                        // status; the highlighted chip already shows the countdown
                        // or the end time.
                        ViewThatFits(in: .horizontal) {
                            statusLine.fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            ForEach([15, 30, 60], id: \.self) { minutes in
                                Button("+" + DurationPicker.shortTitle(for: minutes, l10n.s, l10n.language)) {
                                    awake.extend(minutes: minutes)
                                }
                                .buttonStyle(KeepAwakeChipStyle())
                                .fixedSize()
                            }
                        }
                    } else {
                        // Without the extend chips a long status, such as the
                        // conditions of an automatic session, wraps instead.
                        statusLine
                        Spacer(minLength: 4)
                    }
                    Toggle(l10n.s.keepAwakeTitle, isOn: activeBinding)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                // One click starts (or switches) a session; clicking the
                // highlighted chip stops it. The switch reuses the last pick.
                // The menu bar panel is narrower than the island, so the row
                // folds into two rows of four when a single row would truncate.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        ForEach(DurationPicker.choices, id: \.self, content: durationChip)
                        untilChip
                    }
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            ForEach(DurationPicker.choices.prefix(4), id: \.self, content: durationChip)
                        }
                        HStack(spacing: 4) {
                            ForEach(DurationPicker.choices.dropFirst(4), id: \.self, content: durationChip)
                            untilChip
                        }
                    }
                }

                // Shown in both states so starting or stopping never changes
                // the card's height (the panel would jump). Battery protection
                // ends a session the moment it starts, so say why a chip
                // seems to do nothing.
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    if let percent = awake.batteryProtectionPercent() {
                        Label(batteryNote(percent), systemImage: "battery.25percent")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    } else {
                        Text(chipHint)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                optionRow(title: displaySleepStrings.allowDisplaySleep,
                          caption: displaySleepStrings.allowDisplaySleepCaption,
                          isOn: $keepAwakeAllowDisplaySleep,
                          disabled: false)

                optionsDisclosure

                Divider()

                optionRow(title: l10n.s.clamshellTitle,
                          caption: clamshellCaption,
                          isOn: $awake.clamshellPreferred,
                          disabled: awake.clamshellSetupInProgress,
                          captionIsError: awake.clamshellSetupFailed)
            }
            .panelCard()
        }
        .onAppear {
            awake.refreshPanelStatusIfNeeded()
            defaultDuration = Defaults.sanitizedDefaultDuration(defaultDuration)
            keepAwakeIconTint = Defaults.sanitizedKeepAwakeIconTint(keepAwakeIconTint).rawValue
            keepAwakeActiveIcon = Defaults.sanitizedKeepAwakeActiveIcon(keepAwakeActiveIcon).rawValue
            keepAwakeMouseJiggleInterval = Defaults.sanitizedKeepAwakeMouseJiggleInterval(keepAwakeMouseJiggleInterval)
        }
    }

    private var optionsDisclosure: some View {
        DisclosureGroup(l10n.s.keepAwakeOptions, isExpanded: $optionsExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                KeepAwakeIconPicker(iconValue: $keepAwakeActiveIcon,
                                    tintValue: $keepAwakeIconTint,
                                    compact: true)
                compactOptionToggle(
                    icon: "play.circle",
                    title: l10n.s.keepAwakeAutoStart,
                    isOn: $keepAwakeAutoStart
                )
                automationDisclosure
                compactOptionToggle(
                    icon: "cursorarrow.motionlines",
                    title: l10n.s.keepAwakeMouseJiggle,
                    isOn: $keepAwakeMouseJiggle,
                    errorText: mouseJiggleNeedsAccessibility ? mouseJiggleCaption : nil
                )
                if keepAwakeMouseJiggle {
                    mouseJiggleIntervalRow
                    if mouseJiggleNeedsAccessibility {
                        Button(l10n.s.permissionRequest) {
                            grantAccessibility()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(.top, 6)
        }
    }

    private var automationDisclosure: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                automationExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15)
                    Text(automationStrings.automationSection)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    automationSummaryBadges
                    Image(systemName: automationExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 4)
                .frame(minHeight: 26)
            }
            .buttonStyle(PanelButtonStyle())

            if automationExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    KeepAwakeAutomationEditor(compact: true)
                    compactOptionToggle(
                        icon: "lock.fill",
                        title: automationStrings.pauseWhenLockedToggle,
                        isOn: $keepAwakePauseWhenLocked
                    )
                }
                .padding(.leading, 22)
            }
        }
    }

    @ViewBuilder
    private var automationSummaryBadges: some View {
        if !keepAwakeExternalDisplay,
           !keepAwakeConnectedToPower,
           !keepAwakeRunningApps,
           !keepAwakePauseWhenLocked {
            Text(automationStrings.automationOff)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 4) {
                if keepAwakeExternalDisplay {
                    automationSystemBadge("display")
                }
                if keepAwakeConnectedToPower {
                    automationSystemBadge("powerplug.fill")
                }
                if keepAwakeRunningApps {
                    automationSystemBadge("app.fill")
                }
                if keepAwakePauseWhenLocked {
                    automationSystemBadge("lock.fill")
                }
            }
        }
    }

    private func automationSystemBadge(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 17, height: 17)
            .background(Circle().fill(Color.accentColor.opacity(0.12)))
    }

    private func compactOptionToggle(icon: String,
                                     title: String,
                                     isOn: Binding<Bool>,
                                     errorText: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 15)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Toggle(title, isOn: isOn)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.red)
                    .padding(.leading, 22)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var mouseJiggleIntervalRow: some View {
        HStack(spacing: 8) {
            Text(l10n.s.keepAwakeMouseJiggleInterval)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            KeepAwakeMouseJiggleIntervalPicker(selection: $keepAwakeMouseJiggleInterval)
        }
    }

    private var mouseJiggleNeedsAccessibility: Bool {
        keepAwakeMouseJiggle && !permissions.accessibility
    }

    private var mouseJiggleCaption: String {
        mouseJiggleNeedsAccessibility
            ? "\(l10n.s.permissionRequired): \(l10n.s.permissionAccessibility)"
            : l10n.s.keepAwakeMouseJiggleCaption
    }

    private var statusLine: some View {
        Group {
            if awake.isActive {
                if awake.sessionTrigger == .automation || awake.waitingForPower {
                    Text(automationStrings.activeStatus(for: awake.activeAutomationConditions,
                                                        waitingForPower: awake.waitingForPower))
                } else if let end = awake.endDate {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text("\(l10n.s.keepAwakeEndsIn) \(Self.remainingText(until: end))")
                    }
                } else {
                    Text(l10n.s.keepAwakeUntilDisabled)
                }
            } else {
                Text(l10n.s.keepAwakeNormalRules)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private func durationChip(_ minutes: Int) -> some View {
        let selected = showsSessionPick && awake.sessionMinutes == minutes
        return Button {
            if selected {
                awake.toggle()
            } else {
                awake.activate(minutes: minutes)
            }
        } label: {
            // Every timed chip reserves "0:00:00", so ViewThatFits measures the
            // countdown and neither a start nor an extend can overflow the row.
            ZStack {
                Text(DurationPicker.shortTitle(for: minutes, l10n.s, l10n.language))
                if minutes > 0 {
                    Text("0:00:00").hidden()
                }
            }
                .opacity(selected && awake.endDate != nil ? 0 : 1)
                .overlay {
                    if selected, let end = awake.endDate {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            Text(Self.countdownText(until: end))
                                .fixedSize()
                        }
                    }
                }
        }
        .buttonStyle(KeepAwakeChipStyle(isSelected: selected))
        .accessibilityLabel(DurationPicker.title(for: minutes, l10n.s))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var untilChip: some View {
        KeepAwakeEndTimePicker(selection: untilTime,
                               activeEnd: showsSessionPick && awake.sessionMinutes == nil ? awake.endDate : nil,
                               onStop: { awake.toggle() }) {
            awake.activate(until: KeepAwakeAutomationSupport.resolvedUntilDate(picked: untilTime.wrappedValue, now: Date()))
            untilDraft = nil
        }
    }

    private var showsSessionPick: Bool {
        awake.isActive && awake.sessionTrigger != .automation
    }

    /// "58:12" or "1:05:12" for the highlighted chip.
    static func countdownText(until end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSinceNow))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    private func batteryNote(_ percent: Int) -> String {
        switch l10n.language {
        case .enUS: return "Battery at \(percent)%. Plug in or lower the battery limit to start"
        case .nl: return "Batterij op \(percent)%. Sluit de netvoeding aan of verlaag de batterijlimiet om te starten"
        case .ptBR: return "Bateria em \(percent)%. Conecte o carregador ou reduza o limite de bateria para iniciar"
        case .tr: return "Pil %\(percent). Başlatmak için şarja takın veya pil sınırını düşürün"
        case .ru: return "Заряд \(percent)%. Подключите питание или снизьте порог заряда, чтобы начать"
        case .es: return "Batería al \(percent) %. Conecta el cargador o baja el límite de batería para empezar"
        case .ca: return "Bateria al \(percent)\u{00A0}%. Connecta el carregador o abaixa el límit de bateria per començar"
        case .sk: return "Batéria na \(percent) %. Pripojte napájanie alebo znížte limit batérie a spustite"
        case .cs: return "Baterie je na \(percent) %. Pro spuštění připojte napájení nebo snižte limit baterie"
        case .de: return "Batterie bei \(percent) %. Zum Starten Netzteil anschließen oder Batteriegrenze senken"
        case .fr: return "Batterie à \(percent)\u{00A0}%. Brancher le chargeur ou baisser la limite de batterie pour démarrer"
        case .it: return "Batteria al \(percent)%. Collega l’alimentatore o abbassa il limite della batteria per iniziare"
        case .ja: return "バッテリー残量 \(percent)%。電源に接続するかバッテリーの下限を下げると開始できます"
        case .ko: return "배터리 \(percent)%. 전원을 연결하거나 배터리 한도를 낮추면 시작할 수 있습니다"
        case .uk: return "Заряд \(percent)%. Підключіть живлення або знизьте поріг заряду, щоб почати"
        case .zhHans: return "电量 \(percent)%。接通电源或调低电量下限即可开始"
        case .zhTW, .zhHK: return "電量 \(percent)%。接上電源或調低電量下限即可開始"
        }
    }

    private var chipHint: String {
        switch l10n.language {
        case .enUS: return "Click a chip to start. Click it again to stop"
        case .nl: return "Klik op een knop om te starten. Klik opnieuw om te stoppen"
        case .ptBR: return "Clique em um chip para iniciar. Clique de novo para parar"
        case .tr: return "Başlatmak için bir çipe tıklayın. Durdurmak için tekrar tıklayın"
        case .ru: return "Нажмите на чип, чтобы начать. Нажмите снова, чтобы остановить"
        case .es: return "Haz clic en un chip para empezar. Vuelve a hacer clic para detener"
        case .ca: return "Fes clic a un xip per començar. Torna-hi a fer clic per aturar-lo"
        case .sk: return "Kliknutím na čip spustíte. Ďalším kliknutím zastavíte"
        case .cs: return "Kliknutím na tlačítko spustíte bdělý režim. Dalším kliknutím ho zastavíte"
        case .de: return "Chip anklicken zum Starten. Erneut anklicken zum Beenden"
        case .fr: return "Cliquer sur une puce pour démarrer. Cliquer à nouveau pour arrêter"
        case .it: return "Fai clic su un chip per iniziare. Fai di nuovo clic per fermare"
        case .ja: return "チップをクリックで開始、もう一度クリックで停止"
        case .ko: return "칩을 클릭하면 시작하고, 다시 클릭하면 멈춥니다"
        case .uk: return "Натисніть на чип, щоб почати. Натисніть ще раз, щоб зупинити"
        case .zhHans: return "点按一个标签即可开始，再次点按即可停止"
        case .zhTW, .zhHK: return "點按一個標籤即可開始，再次點按即可停止"
        }
    }

    private var automationStrings: KeepAwakeAutomationStrings {
        FeatureStrings.keepAwakeAutomation(l10n.language)
    }

    private var displaySleepStrings: KeepAwakeDisplaySleepStrings {
        FeatureStrings.keepAwakeDisplaySleep(l10n.language)
    }

    private var clamshellCaption: String {
        if awake.clamshellSetupInProgress {
            return l10n.s.configuring
        }
        if awake.clamshellSetupFailed {
            return l10n.s.sudoersFailed
        }
        if awake.clamshellActive {
            return l10n.s.clamshellOnCaption
        }
        if awake.clamshellPreferred {
            return l10n.s.clamshellNeedsSession
        }
        return awake.passwordlessClamshell ? l10n.s.clamshellReady : l10n.s.clamshellNeedsPassword
    }

    private var activeBinding: Binding<Bool> {
        Binding(
            get: { awake.isActive },
            set: { on in
                if on {
                    awake.startLastPick()
                } else if awake.isActive {
                    awake.toggle()
                }
            }
        )
    }

    private func grantAccessibility() {
        Permissions.shared.requestAccessibility()
        Permissions.shared.openAccessibilitySettings()
    }

    private func optionRow(title: String,
                           caption: String?,
                           isOn: Binding<Bool>,
                           disabled: Bool,
                           captionIsError: Bool = false) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.body)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(captionIsError ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(disabled)
        }
    }

    /// "1 h 05 min" style countdown, shared with the Energy page's status line.
    static func remainingText(until end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSinceNow))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d h %02d min", hours, minutes) }
        if minutes > 0 { return String(format: "%d min %02d s", minutes, seconds) }
        return "\(seconds) s"
    }
}

/// Session durations shared by the panel chips and Settings.
enum DurationPicker {
    /// The offered durations in minutes; 0 keeps the session open until it
    /// is switched off.
    static let choices = [15, 30, 60, 120, 240, 480, 0]

    static func title(for minutes: Int, _ s: Strings) -> String {
        switch minutes {
        case 15: return s.minutes15
        case 30: return s.minutes30
        case 60: return s.hour1
        case 120: return s.hours2
        case 240: return s.hours4
        case 480: return s.hours8
        default: return s.indefinite
        }
    }

    /// Chip-sized label ("15m", "1h" in English), localized by Foundation.
    static func shortTitle(for minutes: Int, _ s: Strings, _ language: AppLanguage) -> String {
        guard minutes > 0 else { return "∞" }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = Locale(identifier: language.rawValue)
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        return formatter.string(from: TimeInterval(minutes * 60)) ?? title(for: minutes, s)
    }
}

/// Capsule chip used for the Keep awake presets and extensions.
struct KeepAwakeChipStyle: PrimitiveButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        let button = Button(action: configuration.trigger) {
            configuration.label
                .monospacedDigit()
                .lineLimit(1)
                .font(.callout)
                .frame(maxWidth: .infinity, minHeight: 20)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.regular)

        if isSelected {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

struct KeepAwakeMouseJiggleIntervalPicker: View {
    @Binding var selection: Int

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(Defaults.allowedKeepAwakeMouseJiggleIntervals, id: \.self) { minutes in
                Text(Self.label(for: minutes)).tag(minutes)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .fixedSize()
    }

    static func label(for minutes: Int) -> String {
        "\(minutes) min"
    }
}
