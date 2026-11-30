// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Picked capture areas and the nine overlay anchors, shared by the screenshot
/// tools. (They used to live with the screen recorder, which this build drops.)
enum CaptureRegionSupport {
    /// The area a recording covers, resolved once when the person confirms it
    /// and never recomputed: a window that moves keeps recording the region it
    /// was picked in, which is what the pointer track and the zoom assume.
    struct Region: Equatable {
        let displayID: CGDirectDisplayID
        /// Set only when a window was clicked, so the stream can follow that
        /// window's own buffer instead of a slice of the display.
        let windowID: CGWindowID?
        /// Top-left origin, in the display's pixels, already even on both axes.
        let pixelRect: CGRect
        /// The same area in Cocoa global points, for anchoring panels to it.
        let anchorRect: CGRect
        /// Pixels per point of the source display.
        let scale: CGFloat

        var pixelSize: CGSize { pixelRect.size }
    }

    /// Video encoders reject or silently adjust odd dimensions, so the picked
    /// area is snapped before anything else sees it and the badge the person
    /// reads is the snapped number.
    static let minimumSide: CGFloat = 32

    static func evenSize(_ size: CGSize) -> CGSize {
        CGSize(width: evenSide(size.width), height: evenSide(size.height))
    }

    private static func evenSide(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return minimumSide }
        let rounded = max(minimumSide, value.rounded(.down))
        return rounded.truncatingRemainder(dividingBy: 2) == 0 ? rounded : rounded - 1
    }

    /// The picked rectangle in whole, even pixels, kept inside the display it
    /// came from. Shrinks rather than shifts when it would overflow, so the
    /// area never silently covers something the person did not choose.
    static func snappedPixelRect(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        guard rect.width.isFinite, rect.height.isFinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite
        else { return CGRect(origin: bounds.origin, size: evenSize(bounds.size)) }

        let clamped = rect.intersection(bounds).isNull ? bounds : rect.intersection(bounds)
        var origin = CGPoint(x: clamped.origin.x.rounded(.down),
                             y: clamped.origin.y.rounded(.down))
        var size = evenSize(clamped.size)
        if origin.x + size.width > bounds.maxX {
            origin.x = max(bounds.minX, (bounds.maxX - size.width).rounded(.down))
        }
        if origin.y + size.height > bounds.maxY {
            origin.y = max(bounds.minY, (bounds.maxY - size.height).rounded(.down))
        }
        size = evenSize(CGSize(width: min(size.width, bounds.maxX - origin.x),
                               height: min(size.height, bounds.maxY - origin.y)))
        return CGRect(origin: origin, size: size)
    }
}

enum OverlayAnchor: String, Codable, CaseIterable {
    case topLeading, top, topTrailing
    case leading, center, trailing
    case bottomLeading, bottom, bottomTrailing

    /// Where the text sits, 0...1 with a top-left origin, before the
    /// margin is taken off.
    var unitPoint: CGPoint {
        switch self {
        case .topLeading: return CGPoint(x: 0, y: 0)
        case .top: return CGPoint(x: 0.5, y: 0)
        case .topTrailing: return CGPoint(x: 1, y: 0)
        case .leading: return CGPoint(x: 0, y: 0.5)
        case .center: return CGPoint(x: 0.5, y: 0.5)
        case .trailing: return CGPoint(x: 1, y: 0.5)
        case .bottomLeading: return CGPoint(x: 0, y: 1)
        case .bottom: return CGPoint(x: 0.5, y: 1)
        case .bottomTrailing: return CGPoint(x: 1, y: 1)
        }
    }

    /// Where something of `contentSize` sits on the canvas, in Core
    /// Image's bottom-left space, with a margin off every edge it touches.
    /// Captions and pictures place the same way, so the nine places mean
    /// the same thing whatever is put in them.
    func origin(of contentSize: CGSize, in canvas: CGSize) -> CGPoint {
        let margin = min(canvas.width, canvas.height) * 0.05
        let point = unitPoint
        let x = margin + (canvas.width - contentSize.width - margin * 2) * point.x
        // The anchor counts down from the top, the way the screen does.
        let topY = margin + (canvas.height - contentSize.height - margin * 2) * point.y
        return CGPoint(x: x, y: canvas.height - topY - contentSize.height)
    }
}
