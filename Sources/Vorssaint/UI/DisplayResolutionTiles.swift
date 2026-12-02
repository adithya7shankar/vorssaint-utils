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
    @State private var showsAll = false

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
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(display.allResolutionChoices) { mode in
                        allRow(mode)
                    }
                }
                .padding(.top, 4)
                .disabled(busy)
            } label: {
                Text(strings.showAllResolutions)
                    .font(.system(size: compact ? 11 : 12))
            }
        }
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
                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.15),
                                      lineWidth: selected ? 2 : 1)
                )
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
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
