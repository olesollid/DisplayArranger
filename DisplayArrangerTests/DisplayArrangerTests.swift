//
//  DisplayArrangerTests.swift
//  DisplayArrangerTests
//
//  Created by Ole Christian Sollid on 04/12/2025.
//

import CoreGraphics
import Foundation
import Testing
@testable import DisplayArranger

struct DisplayArrangementTests {
    // Primary 1512x982 at origin, A to the right, B below, C to the right of A.
    let displays: [DisplayInfo] = [
        DisplayInfo(id: 1, name: "Main", isPrimary: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
        DisplayInfo(id: 2, name: "A", isPrimary: false, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080)),
        DisplayInfo(id: 3, name: "B", isPrimary: false, frame: CGRect(x: 166, y: 982, width: 1180, height: 820)),
        DisplayInfo(id: 4, name: "C", isPrimary: false, frame: CGRect(x: 3432, y: 0, width: 1280, height: 720)),
    ]

    @Test func buildsTreeFromAdjacency() {
        let parents = DisplayArrangement.parents(for: displays)
        #expect(parents[2] == 1)
        #expect(parents[3] == 1)
        #expect(parents[4] == 2)
        #expect(DisplayArrangement.subtree(of: 2, parents: parents) == [2, 4])
    }

    @Test func snapsToCentredLeftOfPrimary() {
        let parents = DisplayArrangement.parents(for: displays)
        let proposed = CGRect(x: -1200, y: 100, width: 1180, height: 820)
        let frame = DisplayArrangement.snappedFrame(
            moving: 3, proposed: proposed, displays: displays, parents: parents, snapThreshold: 100
        )
        #expect(frame == CGRect(x: -1180, y: 81, width: 1180, height: 820))
    }

    @Test func slidesAlongEdgeOutsideSnapThreshold() {
        let parents = DisplayArrangement.parents(for: displays)
        let proposed = CGRect(x: -1200, y: 400, width: 1180, height: 820)
        let frame = DisplayArrangement.snappedFrame(
            moving: 3, proposed: proposed, displays: displays, parents: parents, snapThreshold: 10
        )
        #expect(frame == CGRect(x: -1180, y: 400, width: 1180, height: 820))
    }

    @Test func neverOverlapsOtherDisplays() {
        let parents = DisplayArrangement.parents(for: displays)
        // Drop B right on top of A; it must land somewhere free.
        let proposed = CGRect(x: 1700, y: 100, width: 1180, height: 820)
        let frame = try! #require(DisplayArrangement.snappedFrame(
            moving: 3, proposed: proposed, displays: displays, parents: parents, snapThreshold: 10
        ))
        for other in displays where other.id != 3 {
            #expect(!DisplayArrangement.overlaps(frame, other.frame))
        }
    }

    @Test func subtreeMovesWithoutOverlap() {
        let parents = DisplayArrangement.parents(for: displays)
        // Move A (with C attached) above the primary.
        let proposed = CGRect(x: 0, y: -1100, width: 1920, height: 1080)
        let frame = try! #require(DisplayArrangement.snappedFrame(
            moving: 2, proposed: proposed, displays: displays, parents: parents, snapThreshold: 10
        ))
        #expect(frame.maxY == 0)
    }

    @Test func quickSnapCentresOnFreeSide() {
        let parents = DisplayArrangement.parents(for: displays)
        let frame = DisplayArrangement.quickSnapFrame(moving: 3, to: .above, displays: displays, parents: parents)
        #expect(frame == CGRect(x: 166, y: -820, width: 1180, height: 820))
    }

    @Test func quickSnapFindsFreeSpotWhenSideIsTaken() {
        let parents = DisplayArrangement.parents(for: displays)
        // The right side is already taken by A, so B must land somewhere free.
        let frame = try! #require(DisplayArrangement.quickSnapFrame(moving: 3, to: .right, displays: displays, parents: parents))
        for other in displays where other.id != 3 {
            #expect(!DisplayArrangement.overlaps(frame, other.frame))
        }
    }
}

struct UpdateCheckerTests {
    @Test func comparesVersionsNumerically() {
        #expect(UpdateChecker.isVersion("v0.3.0", newerThan: "0.2.1"))
        #expect(UpdateChecker.isVersion("0.10.0", newerThan: "0.9.2"))
        #expect(UpdateChecker.isVersion("1.0", newerThan: "0.9.9"))
        #expect(UpdateChecker.isVersion("0.2.1.1", newerThan: "0.2.1"))
    }

    @Test func doesNotAnnounceSameOrOlderVersion() {
        #expect(!UpdateChecker.isVersion("v0.2.1", newerThan: "0.2.1"))
        #expect(!UpdateChecker.isVersion("0.2.1", newerThan: "0.2.1.0"))
        #expect(!UpdateChecker.isVersion("0.2.0", newerThan: "0.2.1"))
        #expect(!UpdateChecker.isVersion("v0.2.1-beta", newerThan: "0.2.1"))
    }
}

struct LayoutMemoryTests {
    let mac = DisplayIdentity(vendor: 0x610, model: 1, serial: 0)
    let ipad = DisplayIdentity(vendor: 0x610, model: 2, serial: 0)
    let monitor = DisplayIdentity(vendor: 0x10AC, model: 3, serial: 42)

    func display(_ id: CGDirectDisplayID, _ identity: DisplayIdentity?, primary: Bool = false,
                 at origin: CGPoint, size: CGSize = CGSize(width: 1000, height: 800)) -> DisplayInfo {
        DisplayInfo(id: id, name: "\(id)", isPrimary: primary,
                    frame: CGRect(origin: origin, size: size), identity: identity)
    }

    var main: DisplayInfo { display(1, mac, primary: true, at: .zero) }

    @Test func restoresDisplayThatComesBackWithANewID() {
        var memory = LayoutMemory()
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])

        // The ipad reconnects with a new display ID, placed to the right by mac
        let reconnected = [main, display(7, ipad, at: CGPoint(x: 1000, y: 0))]
        let restored = try! #require(memory.restoredLayout(for: reconnected))
        #expect(restored.first { $0.id == 7 }?.frame.origin == CGPoint(x: -1000, y: 0))
    }

    @Test func doesNothingWhenAlreadyInPlace() {
        var memory = LayoutMemory()
        let layout = [main, display(2, ipad, at: CGPoint(x: -1000, y: 0))]
        memory.record(layout)
        #expect(memory.restoredLayout(for: layout) == nil)
    }

    @Test func doesNothingForUnknownDisplays() {
        var memory = LayoutMemory()
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])
        #expect(memory.restoredLayout(for: [main, display(3, monitor, at: CGPoint(x: 1000, y: 0))]) == nil)
    }

    @Test func prefersTheWholeSavedArrangement() {
        var memory = LayoutMemory()
        // ipad alone: left. ipad with the monitor: ipad below, monitor left.
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])
        memory.record([main, display(2, ipad, at: CGPoint(x: 0, y: 800)),
                       display(3, monitor, at: CGPoint(x: -1000, y: 0))])

        let alone = try! #require(memory.restoredLayout(for: [main, display(5, ipad, at: CGPoint(x: 1000, y: 0))]))
        // The ipads last spot (below) is per display, the ipad-only arrangement wins
        #expect(alone.first { $0.id == 5 }?.frame.origin == CGPoint(x: -1000, y: 0))

        let both = try! #require(memory.restoredLayout(for: [
            main, display(5, ipad, at: CGPoint(x: 1000, y: 0)), display(6, monitor, at: CGPoint(x: 2000, y: 0)),
        ]))
        #expect(both.first { $0.id == 5 }?.frame.origin == CGPoint(x: 0, y: 800))
        #expect(both.first { $0.id == 6 }?.frame.origin == CGPoint(x: -1000, y: 0))
    }

    @Test func fallsBackToEachDisplaysLastSpot() {
        var memory = LayoutMemory()
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])
        // The monitor is new and stays where macos put it, ipad goes back left
        let restored = try! #require(memory.restoredLayout(for: [
            main, display(5, ipad, at: CGPoint(x: 1000, y: 0)), display(6, monitor, at: CGPoint(x: 0, y: 800)),
        ]))
        #expect(restored.first { $0.id == 5 }?.frame.origin == CGPoint(x: -1000, y: 0))
        #expect(restored.first { $0.id == 6 }?.frame.origin == CGPoint(x: 0, y: 800))
    }

    @Test func refusesToRestoreOntoAnOverlap() {
        var memory = LayoutMemory()
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])
        // A new monitor already sits where the iPad used to be.
        #expect(memory.restoredLayout(for: [
            main, display(5, ipad, at: CGPoint(x: 1000, y: 0)), display(6, monitor, at: CGPoint(x: -1000, y: 0)),
        ]) == nil)
    }

    @Test func ignoresDisplaysWithoutIdentity() {
        var memory = LayoutMemory()
        memory.record([main, display(2, nil, at: CGPoint(x: -1000, y: 0))])
        #expect(memory == LayoutMemory())
    }

    @Test func dropsIdentitiesThatAreNotUnique() {
        let twins = DisplayIdentity.unique([1: monitor, 2: monitor, 3: ipad])
        #expect(twins == [3: ipad])
    }

    @Test func survivesEncoding() throws {
        var memory = LayoutMemory()
        memory.record([main, display(2, ipad, at: CGPoint(x: -1000, y: 0))])
        let decoded = try JSONDecoder().decode(LayoutMemory.self, from: JSONEncoder().encode(memory))
        #expect(decoded == memory)
    }
}
