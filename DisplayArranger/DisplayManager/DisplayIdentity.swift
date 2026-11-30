//
//  DisplayIdentity.swift
//  DisplayArranger
//
//  A display's identity that survives reconnects. CGDirectDisplayID can change
//  each time a display connects, so saved layouts are keyed by the manufacturer,
//  model and serial number the display reports instead.
//

import CoreGraphics

struct DisplayIdentity: Codable, Hashable {
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32

    /// Stable text form, used as a dictionary key in saved layouts
    var key: String { "\(vendor)-\(model)-\(serial)" }

    /// Reads the identity of a connected display. Returns nil when the display
    /// reports nothing useful (all zeros), which some virtual displays do
    static func of(_ id: CGDirectDisplayID) -> DisplayIdentity? {
        let identity = DisplayIdentity(
            vendor: CGDisplayVendorNumber(id),
            model: CGDisplayModelNumber(id),
            serial: CGDisplaySerialNumber(id)
        )
        return identity.isEmpty ? nil : identity
    }

    /// Identities for the given displays. Displays that can't be told apart
    /// (for example two identical monitors that report no serial number) get no
    /// identity, so a layout is never restored onto the wrong one
    static func identities(for ids: [CGDirectDisplayID]) -> [CGDirectDisplayID: DisplayIdentity] {
        var found: [CGDirectDisplayID: DisplayIdentity] = [:]
        for id in ids {
            if let identity = of(id) { found[id] = identity }
        }
        return unique(found)
    }

    /// Drops every identity that appears more than once
    static func unique<K>(_ identities: [K: DisplayIdentity]) -> [K: DisplayIdentity] {
        var counts: [DisplayIdentity: Int] = [:]
        for identity in identities.values { counts[identity, default: 0] += 1 }
        return identities.filter { counts[$0.value] == 1 }
    }

    private var isEmpty: Bool { vendor == 0 && model == 0 && serial == 0 }
}
