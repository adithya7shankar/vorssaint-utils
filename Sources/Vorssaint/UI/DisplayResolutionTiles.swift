// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

// macOS can renumber mode IDs after a change. A resolution keeps its identity
// across refresh rates, but its HiDPI and unscaled versions are distinct.
private struct ResolutionID: Hashable {
    let width: Int
    let height: Int
    let isHiDPI: Bool
}

private extension DisplayModeOption {
    var resolutionID: ResolutionID {
        ResolutionID(width: width, height: height, isHiDPI: isHiDPI)
    }
}

struct DisplayResolutionTiles: View {
    let display: ControlledDisplay
    var compact = false
    @ObservedObject private var service = DisplayControlService.shared
    @State private var showsAll = false
    private let strings = DisplayControlStrings.shared

    var body: some View {
        let tiles = DisplayModeCatalog.scaledChoices(from: display.modes, current: display.current)
        VStack(spacing: compact ? 7 : 10) {
            if tiles.count > 1 {
                HStack(alignment: .top, spacing: compact ? 4 : 8) {
                    ForEach(Array(tiles.enumerated()), id: \.element.resolutionID) { index, mode in
                        tile(mode, index: index, count: tiles.count)
                    }
                }
                .disabled(service.busy.contains(display.id))
            }
            if let current = display.current {
                Text(String(format: strings.looksLikeFormat, current.sizeLabel))
                    .font(.system(size: compact ? 11 : 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if !display.allResolutionChoices.isEmpty {
                resolutionButton
            }
        }
    }

    private func tile(_ mode: DisplayModeOption, index: Int, count: Int) -> some View {
        let selected = display.current?.sameShape(as: mode) == true
        let isDefault = display.modes.contains { $0.isDefault && $0.sameShape(as: mode) }
        let caption = caption(index: index, count: count, isDefault: isDefault)
        let scale = CGFloat(index) / CGFloat(count - 1)
        return Button {
            if !selected { service.setResolution(mode, on: display.id) }
        } label: {
            VStack(spacing: 3) {
                ScalePreview(scale: scale, selected: selected)
                    .aspectRatio(1.5, contentMode: .fit)
                    .frame(maxWidth: compact ? 62 : 100)
                Text(caption ?? " ")
                    .font(.system(size: compact ? 9 : 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.83)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PanelButtonStyle(disabledOpacity: 1))
        .help(mode.sizeLabel)
        .accessibilityLabel(caption.map { "\($0), \(mode.sizeLabel)" } ?? mode.sizeLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func caption(index: Int, count: Int, isDefault: Bool) -> String? {
        if isDefault { return strings.defaultSize }
        if index == 0 { return strings.largerText }
        if index == count - 1 { return strings.moreSpace }
        return nil
    }

    // Present the long catalog outside the scrolling page. Opening and closing
    // the picker should never change the parent document's height or offset.
    private var resolutionButton: some View {
        Button {
            showsAll.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "list.bullet")
                Text(strings.showAllResolutions)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 20)
        }
        .buttonStyle(.bordered)
        .controlSize(compact ? .small : .regular)
        .popover(isPresented: $showsAll, arrowEdge: compact ? .trailing : .bottom) {
            DisplayResolutionPicker(display: display, compact: compact)
        }
    }
}

/// The desktop stays the same size while a sample text window scales down.
/// The selection ring has its own gutter so selecting a size never moves it.
private struct ScalePreview: View {
    let scale: CGFloat
    let selected: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let sampleWidth = width * (0.70 - scale * 0.32)
            let screen = RoundedRectangle(cornerRadius: width * 0.095, style: .continuous)
            ZStack {
                LinearGradient(colors: [Color(red: 0.35, green: 0.81, blue: 0.94),
                                        Color(red: 0.16, green: 0.43, blue: 0.91),
                                        Color(red: 0.28, green: 0.21, blue: 0.68)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Ellipse()
                    .fill(.white.opacity(0.18))
                    .frame(width: width * 1.5, height: width * 0.55)
                    .rotationEffect(.degrees(-26))
                    .offset(x: width * 0.22, y: width * 0.25)
                    .frame(width: 0, height: 0)
                Text(verbatim: "Aa")
                    .font(.system(size: sampleWidth * 0.44, weight: .medium))
                    .foregroundStyle(Color(white: 0.15))
                    .frame(width: sampleWidth, height: sampleWidth * 0.69)
                    .background(.white.opacity(0.96), in: RoundedRectangle(cornerRadius: sampleWidth * 0.1))
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            }
            .clipShape(screen)
        }
        .padding(3)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
        }
    }
}

struct DisplayResolutionPicker: View {
    let display: ControlledDisplay
    let compact: Bool
    @ObservedObject private var service = DisplayControlService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pending: ResolutionID?
    private let strings = DisplayControlStrings.shared
    private var rowHeight: CGFloat { compact ? 28 : 30 }
    private var busy: Bool { service.busy.contains(display.id) }

    var body: some View {
        let choices = display.allResolutionChoices
        let sharp = choices.filter { $0.isHiDPI || $0.isNative }
        let lowResolution = choices.filter { !$0.isHiDPI && !$0.isNative }
        let grouped = !sharp.isEmpty && !lowResolution.isEmpty
        let rowCount = choices.count + (grouped ? 1 : 0)

        VStack(spacing: 6) {
            HStack {
                Text(display.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(PanelButtonStyle())
                .accessibilityLabel(L10n.shared.s.menuClose)
            }
            .padding(.leading, 8)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(sharp, id: \.resolutionID) { mode in
                            row(mode, tag: mode.isHiDPI ? strings.hiDPITag : strings.nativeTag)
                        }
                        if grouped {
                            Text(strings.lowResolutionTag)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .frame(height: rowHeight)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(lowResolution, id: \.resolutionID) { mode in
                            row(mode, tag: grouped ? nil : strings.lowResolutionTag)
                        }
                    }
                    .padding(.trailing, 6)
                }
                .frame(height: rowHeight * CGFloat(min(rowCount, compact ? 9 : 11)))
                .scrollBounceBehavior(.basedOnSize)
                .onAppear {
                    if let current = display.current {
                        proxy.scrollTo(current.resolutionID, anchor: .center)
                    }
                }
            }
        }
        .padding(10)
        .frame(width: compact ? 248 : 280)
        .onChange(of: busy) { _, isBusy in
            if !isBusy { pending = nil }
        }
    }

    private func row(_ mode: DisplayModeOption, tag: String?) -> some View {
        let selected = display.current?.sameShape(as: mode) == true
        return Button {
            guard !selected, !busy else { return }
            service.setResolution(mode, on: display.id)
            if busy { pending = mode.resolutionID }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    if busy && pending == mode.resolutionID {
                        ProgressView().controlSize(.mini)
                    } else if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .frame(width: 14, height: 16)
                .accessibilityHidden(true)
                Text(mode.sizeLabel)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .monospacedDigit()
                Spacer(minLength: 6)
                if let tag {
                    Text(tag)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: rowHeight)
        }
        .buttonStyle(PanelButtonStyle(fill: selected ? Color.accentColor.opacity(0.16) : .clear,
                                      disabledOpacity: 1))
        .disabled(busy)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
