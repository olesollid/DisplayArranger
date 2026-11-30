//
//  LayoutMemory.swift
//  DisplayArranger
//
//  
//  Remembers where each display was placed, so the arrangement can be put back
//  when macOS forgets it after a display (or a Sidecar iPad) reconnects.
//

import CoreGraphics
import Foundation

struct LayoutMemory: Codable, Equatable {
    struct Origin: Codable, Equatable {
        let x: Double
        let y: Double

        init(_ point: CGPoint) {
            x = Double(point.x)
            y = Double(point.y)
        }

        var point: CGPoint { CGPoint(x: x, y: y) }
    }

    /// Whole arrangements, keyed by the set of connected displays
    /// (see `configurationKey`), then by display identity key
    private(set) var configurations: [String: [String: Origin]] = [:]

    /// The last origin of each display, keyed by the main display's identity key,
    /// then by the display's identity key. Used when a display comes back in a
    /// combination of displays that hasn't been saved as a whole
    private(set) var placements: [String: [String: Origin]] = [:]

    /// Saves the arrangement. Origins are global display coordinates, which are
    /// relative to the main display (always at 0,0)
    mutating func record(_ displays: [DisplayInfo]) {
        guard let primary = displays.first(where: { $0.isPrimary }),
              let primaryKey = primary.identity?.key else { return }

        let externals = displays.filter { !$0.isPrimary }
        for display in externals {
            guard let key = display.identity?.key else { continue }
            placements[primaryKey, default: [:]][key] = Origin(display.frame.origin)
        }

        if let configKey = Self.configurationKey(for: displays) {
            var origins: [String: Origin] = [:]
            for display in externals {
                if let key = display.identity?.key { origins[key] = Origin(display.frame.origin) }
            }
            configurations[configKey] = origins
        }
    }

    /// The remembered arrangement for the connected displays, with each display's
    /// current size. Returns nil when nothing is remembered, when the result
    /// would have displays overlapping, or when the displays are already there
    func restoredLayout(for displays: [DisplayInfo]) -> [DisplayInfo]? {
        guard let primary = displays.first(where: { $0.isPrimary }),
              let primaryKey = primary.identity?.key else { return nil }

        // The same set of displays as a saved arrangement: put all of them back
        if let configKey = Self.configurationKey(for: displays),
           let origins = configurations[configKey],
           let restored = place(displays, using: origins) {
            return restored == displays ? nil : restored
        }

        // Otherwise put back each display that has a remembered spot
        guard let origins = placements[primaryKey],
              let restored = place(displays, using: origins) else { return nil }
        return restored == displays ? nil : restored
    }

    /// Moves each display that has an entry in `origins`, keeping the rest where
    /// they are. Nil if nothing would move from memory, or if any two overlap
    private func place(_ displays: [DisplayInfo], using origins: [String: Origin]) -> [DisplayInfo]? {
        var placedAny = false
        let placed = displays.map { display -> DisplayInfo in
            guard !display.isPrimary,
                  let key = display.identity?.key,
                  let origin = origins[key] else { return display }
            placedAny = true
            var copy = display
            copy.frame.origin = origin.point
            return copy
        }
        guard placedAny else { return nil }

        for (index, a) in placed.enumerated() {
            for b in placed[(index + 1)...] where DisplayArrangement.overlaps(a.frame, b.frame) {
                return nil
            }
        }
        return placed
    }

    /// Identifies a combination of connected displays, including which one is
    /// the main display. Nil if any display has no identity.
    static func configurationKey(for displays: [DisplayInfo]) -> String? {
        guard let primary = displays.first(where: { $0.isPrimary })?.identity else { return nil }
        var externals: [String] = []
        for display in displays where !display.isPrimary {
            guard let identity = display.identity else { return nil }
            externals.append(identity.key)
        }
        return ([primary.key] + externals.sorted()).joined(separator: "|")
    }
}

/// Keeps a LayoutMemory in UserDefaults.
struct LayoutMemoryStore {
    private let defaults: UserDefaults
    private let key = "savedDisplayLayouts"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> LayoutMemory {
        guard let data = defaults.data(forKey: key) else { return LayoutMemory() }
        do {
            return try JSONDecoder().decode(LayoutMemory.self, from: data)
        } catch {
            log("Could not read saved layouts: \(error)")
            return LayoutMemory()
        }
    }

    func save(_ memory: LayoutMemory) {
        do {
            defaults.set(try JSONEncoder().encode(memory), forKey: key)
        } catch {
            log("Could not save layouts: \(error)")
        }
    }
}
