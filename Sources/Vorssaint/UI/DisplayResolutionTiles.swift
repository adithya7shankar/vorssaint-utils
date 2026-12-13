// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A display's resolution the way System Settings shows it: a row of
/// scaled sizes from Larger Text to More Space, with Default marked, and
/// every size behind "Show all resolutions".
struct DisplayResolutionTiles: View {
    let display: ControlledDisplay
    /// The menu panel's smaller type.
    var compact = false
    @ObservedObject private var service = DisplayControlService.shared
    /// Opens with every resolution listed (previews and snapshots).
    var showsAllInitially = false
    @State private var showsAll = false
    @State private var hovered: DisplayModeOption.ID?

    /// Rows shown before the full list scrolls inside its own frame, so an
    /// external monitor's few dozen modes do not stretch the panel.
    private var visibleRows: Int { compact ? 8 : 12 }
    private var rowHeight: CGFloat { compact ? 20 : 22 }

    private let strings = DisplayControlStrings.shared

    private var tiles: [DisplayModeOption] {
        DisplayModeCatalog.scaledChoices(from: display.modes, current: display.current)
    }

    private var busy: Bool { service.busy.contains(display.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            let tiles = tiles
            if tiles.count > 1 {
                HStack(alignment: .top, spacing: compact ? 6 : 10) {
                    ForEach(Array(tiles.enumerated()), id: \.element.id) { index, mode in
                        tile(mode, index: index, count: tiles.count)
                    }
                }
                .disabled(busy)
            }
            if let current = display.current {
                Text(currentSummary(current))
                    .font(.system(size: compact ? 10 : 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            DisclosureGroup(isExpanded: $showsAll) {
                allResolutions
                    .padding(.top, 4)
                    .disabled(busy)
            } label: {
                Text(strings.showAllResolutions)
                    .font(.system(size: compact ? 11 : 12))
            }
        }
        .onAppear { if showsAllInitially { showsAll = true } }
    }

    // MARK: - Tiles

    private func tile(_ mode: DisplayModeOption, index: Int, count: Int) -> some View {
        let selected = display.current.map { mode.sameShape(as: $0) } ?? false
        let isDefault = display.modes.contains { $0.isDefault && $0.sameShape(as: mode) }
        // From the biggest window (Larger Text) to the smallest (More Space).
        let windowScale = count > 1 ? 0.78 - 0.4 * Double(index) / Double(count - 1) : 0.6
        let aspect = Double(mode.width) / Double(max(mode.height, 1))
        return Button {
            service.setResolution(mode, on: display.id)
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: compact ? 4 : 5)
                        .fill(Color.accentColor.opacity(selected ? 0.35 : 0.12))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: nil, height: nil)
                        .scaleEffect(x: windowScale, y: windowScale)
                        .padding(compact ? 5 : 7)
                }
                .aspectRatio(aspect, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 4 : 5)
                        .strokeBorder(selected ? Color.accentColor
                                      : Color.primary.opacity(hovered == mode.id ? 0.4 : 0.15),
                                      lineWidth: selected ? 2 : 1)
                )
                .scaleEffect(hovered == mode.id && !selected ? 1.04 : 1)
                .animation(.easeOut(duration: 0.12), value: hovered)
                Text(caption(index: index, count: count, isDefault: isDefault))
                    .font(.system(size: compact ? 9 : 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = mode.id } else if hovered == mode.id { hovered = nil }
        }
        .help(mode.sizeLabel)
    }

    private func caption(index: Int, count: Int, isDefault: Bool) -> String {
        if isDefault { return strings.defaultSize }
        if index == 0 { return strings.largerText }
        if index == count - 1 { return strings.moreSpace }
        return " "
    }

    private func currentSummary(_ mode: DisplayModeOption) -> String {
        let looksLike = String(format: strings.looksLikeFormat, mode.sizeLabel)
        return display.refreshChoices.count > 1 ? "\(looksLike) · \(mode.refreshLabel)" : looksLike
    }

    // MARK: - All resolutions

    /// Short lists sit inline; longer ones scroll in a fixed frame that
    /// opens on the current mode instead of the top of the list.
    @ViewBuilder private var allResolutions: some View {
        let choices = display.allResolutionChoices
        let rows = VStack(alignment: .leading, spacing: 0) {
            ForEach(choices) { mode in
                allRow(mode).id(mode.id)
            }
        }
        if choices.count <= visibleRows {
            rows
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    rows.padding(.trailing, 10)
                }
                .frame(height: rowHeight * CGFloat(visibleRows))
                .scrollIndicators(.visible)
                .mask(scrollFade)
                .onAppear { scrollToCurrent(proxy, in: choices, animated: false) }
                .onChange(of: display.current?.id) { _, _ in
                    scrollToCurrent(proxy, in: choices, animated: true)
                }
            }
        }
    }

    /// Soft top and bottom edges say the list goes on past the frame. A
    /// mask rather than a painted gradient, so it suits the panel's cards
    /// and the Settings window alike.
    private var scrollFade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0),
                               .init(color: .black, location: 0.08),
                               .init(color: .black, location: 0.92),
                               .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, in choices: [DisplayModeOption], animated: Bool) {
        guard let current = display.current,
              let match = choices.first(where: { $0.sameShape(as: current) }) else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(match.id, anchor: .center) }
        } else {
            proxy.scrollTo(match.id, anchor: .center)
        }
    }

    private func allRow(_ mode: DisplayModeOption) -> some View {
        let selected = display.current.map { mode.sameShape(as: $0) } ?? false
        return Button {
            service.setResolution(mode, on: display.id)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .opacity(selected ? 1 : 0)
                    .frame(width: 12)
                Text(mode.sizeLabel)
                    .font(.system(size: compact ? 11 : 12))
                    .monospacedDigit()
                Spacer(minLength: 0)
                if mode.isHiDPI {
                    Text(strings.hiDPITag).font(.system(size: compact ? 9 : 10)).foregroundStyle(.secondary)
                } else if mode.isNative {
                    Text(strings.nativeTag).font(.system(size: compact ? 9 : 10)).foregroundStyle(.secondary)
                } else {
                    Text(strings.lowResolutionTag).font(.system(size: compact ? 9 : 10)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(rowFill(selected: selected, hovered: hovered == mode.id))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = mode.id } else if hovered == mode.id { hovered = nil }
        }
    }

    private func rowFill(selected: Bool, hovered: Bool) -> Color {
        if selected { return Color.accentColor.opacity(0.16) }
        return hovered ? Color.primary.opacity(0.07) : .clear
    }
}
