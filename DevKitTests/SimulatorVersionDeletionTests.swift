import Foundation
import Testing
@testable import devkit

struct SimulatorVersionDeletionTests {
    private let base = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
    private let duo = "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4"
    private let other = "com.apple.CoreSimulator.SimRuntime.iOS-27-3"

    private final class Simctl {
        var devices: [String: [DeviceInfo]] = [:]
        var images: [String: String] = [:]
        var commands: [[String]] = []
        var imageFailure = false
        var removedByXcode = false

        func run(_ args: [String], timeout: Double) throws -> Data {
            commands.append(args)
            switch args {
            case ["list", "devices", "-j"]:
                return try JSONEncoder().encode(SimctlListResponse(devices: devices))
            case ["runtime", "list", "-j"]:
                let records = images.mapValues { ["runtimeIdentifier": $0] }
                return try JSONSerialization.data(withJSONObject: records)
            case ["list", "runtimes", "-j"]:
                let bundles = images.values.map { ["identifier": $0] }
                return try JSONSerialization.data(withJSONObject: ["runtimes": bundles])
            default:
                if args.first == "delete" {
                    devices = devices.mapValues { $0.filter { $0.udid != args.last } }
                } else if args.starts(with: ["runtime", "delete"]), let id = args.last {
                    if !imageFailure || removedByXcode { images[id] = nil }
                    if imageFailure { throw SimulatorError.commandExecutionFailed("无法卸载") }
                } else {
                    Issue.record("意外命令 \(args)")
                }
                return Data()
            }
        }

        func device(_ name: String) -> DeviceInfo {
            DeviceInfo(udid: UUID().uuidString, name: name, state: "Shutdown", deviceTypeIdentifier: nil)
        }
    }

    @Test func groupsAndDeletesOnlyConfirmedDevicesWhenImagesAlreadyGone() throws {
        let simctl = Simctl()
        let phone = simctl.device("iPhone 18 Pro")
        let foldable = simctl.device("iPhone Duo")
        simctl.devices = [base: [phone], duo: [foldable], other: [simctl.device("iPhone Duo")]]
        simctl.images[UUID().uuidString] = other
        let devices = simctl.devices.flatMap { runtime, entries in
            entries.map { SimulatorDevice(udid: $0.udid, name: $0.name, state: $0.state, runtime: runtime) }
        }
        let groups = SimulatorManager().buildSortedDeviceGroups(from: devices, installedRuntimes: [other])
        #expect(groups.map(\.runtime) == [other, base])
        let group = try #require(groups.first { $0.runtime == base })
        #expect(Set(group.devices.map(\.runtime)) == [base, duo])
        let deletion = SimulatorVersionDeletion(
            runtime: group.runtime, confirmedUDIDs: Set(group.devices.map(\.udid)), run: simctl.run
        )
        try deletion.perform(includingRuntime: true)
        #expect(simctl.devices[base]?.isEmpty == true)
        #expect(simctl.devices[duo]?.isEmpty == true)
        #expect(simctl.devices[other]?.count == 1)
        #expect(!simctl.commands.contains { $0.starts(with: ["runtime", "delete"]) })
    }

    @Test func removesBothImageUUIDsAndPreservesOtherVersions() throws {
        let simctl = Simctl()
        let runtimes = [base, duo, other, base + "0", base + "-1", "com.apple.CoreSimulator.SimRuntime.tvOS-27-2"]
        for runtime in runtimes { simctl.images[UUID().uuidString] = runtime }
        let deletion = SimulatorVersionDeletion(runtime: base, confirmedUDIDs: [], run: simctl.run)
        try deletion.perform(includingRuntime: true)
        #expect(Set(simctl.images.values) == Set(runtimes.dropFirst(2)))
    }

    @Test func devicesOnlyNeverTouchesImagesOrNewlyAddedDevices() throws {
        let simctl = Simctl()
        let phone = simctl.device("iPhone Duo")
        simctl.devices[duo] = [phone]
        let deletion = SimulatorVersionDeletion(runtime: base, confirmedUDIDs: [], run: simctl.run)
        #expect(throws: SimulatorError.self) { try deletion.perform(includingRuntime: true) }
        #expect(simctl.commands == [["list", "devices", "-j"]])
        try SimulatorVersionDeletion(runtime: base, confirmedUDIDs: [phone.udid], run: simctl.run)
            .perform(includingRuntime: false)
        #expect(simctl.devices[duo]?.isEmpty == true)
        #expect(!simctl.commands.contains { $0.contains("runtime") || $0.contains("runtimes") })
    }

    @Test func failedDeletionRequiresVerifiedAbsence() throws {
        let simctl = Simctl()
        simctl.images[UUID().uuidString] = duo
        simctl.imageFailure = true
        let deletion = SimulatorVersionDeletion(runtime: base, confirmedUDIDs: [], run: simctl.run)
        #expect(throws: SimulatorError.self) { try deletion.perform(includingRuntime: true) }
        simctl.removedByXcode = true
        try deletion.perform(includingRuntime: true)
        #expect(simctl.images.isEmpty)
    }

    @Test func newDeviceDuringUnloadIsPreservedAndReported() {
        let simctl = Simctl()
        simctl.images[UUID().uuidString] = base
        let deletion = SimulatorVersionDeletion(runtime: base, confirmedUDIDs: []) { args, timeout in
            if args.starts(with: ["runtime", "delete"]) {
                simctl.devices[self.duo] = [simctl.device("iPhone Duo")]
            }
            return try simctl.run(args, timeout: timeout)
        }
        #expect(throws: SimulatorError.self) { try deletion.perform(includingRuntime: true) }
        #expect(simctl.devices[duo]?.count == 1)
        #expect(!simctl.commands.contains { $0.first == "delete" })
    }

    @Test func invalidInventoryDoesNotCountAsSuccess() {
        let simctl = Simctl()
        let deletion = SimulatorVersionDeletion(runtime: base, confirmedUDIDs: []) { args, timeout in
            if args == ["runtime", "list", "-j"] { return Data("invalid".utf8) }
            return try simctl.run(args, timeout: timeout)
        }
        #expect(throws: (any Error).self) { try deletion.perform(includingRuntime: true) }
        #expect(!simctl.commands.contains { $0.contains("delete") })
    }
}
