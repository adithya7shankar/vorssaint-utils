// SPDX-License-Identifier: MIT
// Adapted from Crisp (https://github.com/didriksg/Crisp), Copyright (c) 2026 Didrik Galteland.
// See LICENSE-Crisp.txt in this folder.

import AppKit
import CoreGraphics
import IOKit
import IOKit.graphics

/// The display override file that gives a monitor sharp HiDPI resolutions,
/// in /Library/Displays (protected, so writing it asks for the administrator
/// password once). Takes effect when macOS re-reads the display.
enum HiDPIOverride {
    enum Ladder {
        /// Native, 3/4, 5/8 and 1/2 of the panel: the usual scaled set.
        case standard
        /// Every 16 points from native down to half: fine scaling steps.
        case smooth
    }

    private static let base = "/Library/Displays/Contents/Resources/Overrides"

    static func path(vendor: UInt32, product: UInt32) -> String {
        "\(base)/DisplayVendorID-\(String(vendor, radix: 16))/DisplayProductID-\(String(product, radix: 16))"
    }

    static func isInstalled(vendor: UInt32, product: UInt32) -> Bool {
        FileManager.default.fileExists(atPath: path(vendor: vendor, product: product))
    }

    /// The logical sizes a ladder adds, native first.
    static func logicalSizes(_ ladder: Ladder, nativeWidth: Int, nativeHeight: Int) -> [(Int, Int)] {
        guard nativeWidth > 0, nativeHeight > 0 else { return [] }
        switch ladder {
        case .standard:
            var sizes = [(nativeWidth, nativeHeight)]
            for scale in [0.75, 0.625, 0.5] {
                let width = Int((Double(nativeWidth) * scale).rounded()) & ~1
                let height = Int((Double(nativeHeight) * scale).rounded()) & ~1
                if width >= 800, height >= 600 { sizes.append((width, height)) }
            }
            return sizes
        case .smooth:
            var sizes: [(Int, Int)] = []
            var width = nativeWidth
            while width >= nativeWidth / 2 {
                let height = Int((Double(width) * Double(nativeHeight) / Double(nativeWidth)).rounded())
                if width >= 800, height >= 600 { sizes.append((width, height)) }
                width -= 16
            }
            return sizes
        }
    }

    /// Writes the override (one administrator prompt) and asks macOS to
    /// re-read the display. Returns an error message, or nil on success.
    static func install(_ ladder: Ladder, vendor: UInt32, product: UInt32,
                        nativeWidth: Int, nativeHeight: Int) async -> String? {
        // Each entry is the backing size, twice the logical one, as two
        // big-endian 32-bit numbers.
        let entries = logicalSizes(ladder, nativeWidth: nativeWidth, nativeHeight: nativeHeight).map { size in
            var bytes = [UInt8]()
            for value in [UInt32(size.0 * 2), UInt32(size.1 * 2)] {
                bytes += [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
            }
            return Data(bytes)
        }
        guard !entries.isEmpty,
              let data = try? PropertyListSerialization.data(
                fromPropertyList: ["scale-resolutions": entries], format: .xml, options: 0)
        else { return "Could not build the display override." }
        let directory = "\(base)/DisplayVendorID-\(String(vendor, radix: 16))"
        let destination = path(vendor: vendor, product: product)
        // Only numbers and Base64 reach the shell.
        let command = """
        set -eu
        /bin/mkdir -p '\(directory)'
        stage=$(/usr/bin/mktemp '\(directory)/.vorssaint-override.XXXXXXXX')
        trap '/bin/rm -f "$stage"' EXIT
        /usr/bin/printf '%s' '\(data.base64EncodedString())' | /usr/bin/base64 -D > "$stage"
        /usr/bin/plutil -lint -s "$stage"
        /bin/chmod 644 "$stage"
        /bin/mv -f "$stage" '\(destination)'
        """
        if let error = await runAsAdministrator(command) { return error }
        requestProbe(vendor: vendor, product: product)
        return nil
    }

    static func remove(vendor: UInt32, product: UInt32) async -> String? {
        let target = path(vendor: vendor, product: product)
        guard FileManager.default.fileExists(atPath: target) else { return nil }
        if let error = await runAsAdministrator("/bin/rm -f '\(target)'") { return error }
        requestProbe(vendor: vendor, product: product)
        return nil
    }

    private static let scriptQueue = DispatchQueue(label: "com.vorssaint.utils.display-override")

    private static func runAsAdministrator(_ command: String) async -> String? {
        let literal = command.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        await MainActor.run { NSApp.activate(ignoringOtherApps: true) }
        return await withCheckedContinuation { continuation in
            scriptQueue.async {
                guard let script = NSAppleScript(source: "do shell script \"\(literal)\" with administrator privileges") else {
                    continuation.resume(returning: "Could not prepare the administrator prompt.")
                    return
                }
                var error: NSDictionary?
                script.executeAndReturnError(&error)
                guard let error else { return continuation.resume(returning: nil) }
                let message = error[NSAppleScript.errorMessage] as? String ?? "Unknown error"
                continuation.resume(returning: message.localizedCaseInsensitiveContains("cancel") ? nil : message)
            }
        }
    }

    /// Asks the display's IOKit service to re-read itself so new modes appear.
    private static func requestProbe(vendor: UInt32, product: UInt32) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IODisplayConnect"), &iterator)
                == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let info = IODisplayCreateInfoDictionary(service, IOOptionBits(kIODisplayOnlyPreferredName))?
                    .takeRetainedValue() as? [String: Any],
                  (info["DisplayVendorID"] as? NSNumber)?.uint32Value == vendor,
                  (info["DisplayProductID"] as? NSNumber)?.uint32Value == product else { continue }
            IOServiceRequestProbe(service, 0)
            break
        }
    }
}
