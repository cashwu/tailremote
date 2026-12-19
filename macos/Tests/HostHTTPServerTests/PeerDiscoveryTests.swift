import Foundation
import XCTest

@testable import TailRemote

final class PeerDiscoveryTests: XCTestCase {
    private struct Result: Equatable {
        var snapshots: [[DesktopPeer]] = []
        var final: [DesktopPeer] = []
    }

    private func collect(
        _ input: [DesktopPeer], partial: Bool, original: Bool,
        sort: ([DesktopPeer]) -> [DesktopPeer] = PeerDiscovery.sortedPeers
    ) -> Result {
        var result = Result()
        var peers: [DesktopPeer] = []
        let callback: (([DesktopPeer]) -> Void)? = partial ? { result.snapshots.append($0) } : nil
        for peer in input {
            if original {
                peers.append(peer)
                if peer.available { callback?(sort(peers)) }
            } else {
                PeerDiscovery.accumulate(peer, into: &peers, onPartial: callback)
            }
        }
        result.final = original ? sort(peers) : PeerDiscovery.sortedPeers(peers)
        return result
    }

    private func referenceOrder(_ peers: [DesktopPeer]) -> [DesktopPeer] {
        peers.insertionSorted {
            if $0.available != $1.available { return $0.available }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func testSnapshotsAndFinalOrder() {
        let names = ["Mac 10", "Mac 2", "Mac 2", "mac 2", "Ｍａｃ ２", "工作室", "客廳", "Mac 2"]
        let online = names.enumerated().map {
            DesktopPeer(
                id: String($0.offset), name: $0.element, os: "macOS", available: true,
                viewing: $0.offset.isMultiple(of: 2))
        }
        let offline = online.map { DesktopPeer(id: "off-" + $0.id, name: $0.name, os: "macOS", available: false) }
        let mixed = zip(offline, online).flatMap { [$0, $1] }
        let cases = [
            [], [online[0]], [offline[0]], online, Array(referenceOrder(online).reversed()), offline,
            mixed, online + offline,
        ]
        for input in cases {
            for partial in [false, true] {
                let expected = collect(input, partial: partial, original: true, sort: referenceOrder)
                let actual = collect(input, partial: partial, original: false)
                XCTAssertEqual(actual.snapshots.count, expected.snapshots.count)
                for (snapshot, reference) in zip(actual.snapshots, expected.snapshots) {
                    XCTAssertEqual(snapshot, reference)
                }
                XCTAssertEqual(actual.final, expected.final)
            }
        }
    }

    func testBackgroundKeepsArrivalOrderUntilFinalSort() {
        var peers: [DesktopPeer] = []
        let input = [
            DesktopPeer(id: "1", name: "Z", os: "macOS", available: false),
            DesktopPeer(id: "2", name: "A", os: "macOS", available: true),
        ]
        for peer in input {
            PeerDiscovery.accumulate(peer, into: &peers, onPartial: nil)
        }
        XCTAssertEqual(peers, input)
    }

    func testDiscoveryBenchmark() {
        guard ProcessInfo.processInfo.environment["BENCH_PEER_DISCOVERY"] == "1" else { return }
        for size in [2, 10, 20, 50, 100] {
            var input = (0..<size).map { DesktopPeer(id: String($0), name: "Mac \($0)", os: "macOS", available: true) }
            var seed: UInt64 = 42
            for i in (1..<size).reversed() {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1
                input.swapAt(i, Int((seed >> 32) % UInt64(i + 1)))
            }
            for partial in [true, false] {
                let expected = collect(input, partial: partial, original: true, sort: referenceOrder)
                var times = [[Double](), [Double]()]
                for round in 0..<9 {
                    for index in [round % 2, 1 - round % 2] {
                        let start = DispatchTime.now().uptimeNanoseconds
                        let result = collect(input, partial: partial, original: index == 0)
                        let elapsed = DispatchTime.now().uptimeNanoseconds - start
                        XCTAssertEqual(result, expected)
                        times[index].append(Double(elapsed) / 1000)
                    }
                }
                let medians = times.map { $0.sorted()[4] }
                print("Discovery µs", size, partial, medians, medians[0] / medians[1])
            }
        }
    }
}
