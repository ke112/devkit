import Foundation

/// 只合并同一 iOS 版本的机型专用 Runtime，保留补丁版本和其他平台的完整标识。
nonisolated func simulatorVersionIdentifier(_ runtime: String) -> String {
    runtime.replacingOccurrences(
        of: #"^(com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9]+-[0-9]+(?:-[0-9]+)?)-(?:iPhone|iPad)[0-9]+-[0-9]+$"#,
        with: "$1", options: .regularExpression
    )
}

struct SimulatorVersionDeletion {
    let runtime: String
    let confirmedUDIDs: Set<String>
    let run: ([String], Double) throws -> Data

    func perform(includingRuntime: Bool) throws {
        // 不用缓存或文本中的占位 UDID 做破坏性操作。确认后新增的设备需要用户重新确认。
        let devices = try currentDevices()
        guard devices.allSatisfy({ UUID(uuidString: $0.udid) != nil && confirmedUDIDs.contains($0.udid) }) else {
            throw SimulatorError.commandExecutionFailed("模拟器列表已变化，请刷新后重新确认删除范围")
        }

        for device in devices {
            if device.state == "Booted" {
                _ = try run(["shutdown", device.udid], 30)
            }
            _ = try run(["delete", device.udid], 30)
        }
        let targets = includingRuntime ? try runtimeTargets() : []
        guard try currentDevices().isEmpty else {
            throw SimulatorError.commandExecutionFailed("该版本仍有模拟器设备，已停止删除")
        }
        guard !targets.isEmpty else { return }

        for target in targets.sorted() {
            do {
                _ = try run(["runtime", "delete", target], 120)
            } catch {
                // Xcode 可能在查询和删除之间已卸载镜像。仅在重新查询确认目标消失后继续。
                guard try !runtimeTargets().contains(target) else { throw error }
            }
        }

        let deadline = Date().addingTimeInterval(60)
        while try !runtimeTargets().isEmpty {
            guard Date() < deadline else {
                throw SimulatorError.commandExecutionFailed("删除命令已执行，但系统仍报告该版本的 Runtime 存在")
            }
            Thread.sleep(forTimeInterval: 1)
        }
        guard try currentDevices().isEmpty else {
            throw SimulatorError.commandExecutionFailed("卸载期间新增了模拟器设备，请刷新后确认")
        }
    }

    private func currentDevices() throws -> [DeviceInfo] {
        let data = try run(["list", "devices", "-j"], 8)
        let response = try JSONDecoder().decode(SimctlListResponse.self, from: data)
        return response.devices.filter { simulatorVersionIdentifier($0.key) == runtime }.flatMap(\.value)
    }

    private struct RuntimeList: Decodable {
        struct Runtime: Decodable {
            let identifier: String
        }
        let runtimes: [Runtime]
    }

    /// 镜像和 Runtime bundle 分开列举。两次查询都成功且都没有目标，才能判定已卸载。
    private func runtimeTargets() throws -> Set<String> {
        let images = try run(["runtime", "list", "-j"], 8)
        let bundles = try run(["list", "runtimes", "-j"], 8)
        let runtimes = try JSONDecoder().decode(RuntimeList.self, from: bundles).runtimes
        var targets = Set<String>()
        var imageRuntimes = Set<String>()
        for image in try Self.imageRecords(JSONSerialization.jsonObject(with: images)) {
            let identifiers = ["runtimeIdentifier", "bundleIdentifier", "identifier"].compactMap { image[$0] as? String }
            guard let identifier = identifiers.first(where: { $0.hasPrefix("com.apple.CoreSimulator.SimRuntime.") }) else {
                throw SimulatorError.commandExecutionFailed("无法识别 Runtime 镜像所属版本")
            }
            guard simulatorVersionIdentifier(identifier) == runtime else { continue }
            let uuid = ["uuid", "UUID", "imageIdentifier", "identifier"]
                .compactMap { image[$0] as? String }
                .first { UUID(uuidString: $0) != nil }
            targets.insert(uuid ?? identifier)
            imageRuntimes.insert(identifier)
        }
        for bundle in runtimes where simulatorVersionIdentifier(bundle.identifier) == runtime {
            if !imageRuntimes.contains(bundle.identifier) {
                targets.insert(bundle.identifier)
            }
        }
        return targets
    }

    /// 不同 Xcode 版本会返回 UUID 字典或嵌套数组。未知格式不能当作空列表。
    private nonisolated static func imageRecords(_ value: Any) throws -> [[String: Any]] {
        if let array = value as? [Any] {
            return try array.flatMap(imageRecords)
        }
        guard let record = value as? [String: Any] else {
            throw SimulatorError.commandExecutionFailed("无法解析 Runtime 镜像列表")
        }
        if record["runtimeIdentifier"] != nil || record["bundleIdentifier"] != nil || record["identifier"] != nil {
            return [record]
        }
        return try record.flatMap { key, child -> [[String: Any]] in
            if UUID(uuidString: key) != nil, var image = child as? [String: Any] {
                image["imageIdentifier"] = key
                return [image]
            }
            return try imageRecords(child)
        }
    }
}
