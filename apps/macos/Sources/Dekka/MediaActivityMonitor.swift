import CoreAudio
import CoreMediaIO
import Foundation

/// Detects whether any app is using the microphone or the camera right now:
/// the most reliable "I'm on a call" signal, independent of the calendar.
final class MediaActivityMonitor {
    struct Snapshot: Equatable {
        var micActive: Bool
        var micApps: [String]
        var cameraActive: Bool
    }

    func snapshot(ignoring ignored: Set<String>) -> Snapshot {
        let apps = processesUsingMicrophone().filter { !ignored.contains($0) }
        let ownID = Bundle.main.bundleIdentifier ?? ""
        let others = apps.filter { $0 != ownID }
        return Snapshot(micActive: !others.isEmpty, micApps: others.sorted(), cameraActive: isCameraActive())
    }

    // MARK: Microphone

    /// Bundle IDs of processes currently capturing audio input (macOS 14.4+
    /// process objects). Per-process, so music playing on AirPods does not count.
    private func processesUsingMicrophone() -> [String] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }

        var result: Set<String> = []
        for process in processes where isRunningInput(process) {
            result.insert(bundleID(of: process) ?? "desconocida")
        }
        return Array(result)
    }

    private func isRunningInput(_ process: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    private func bundleID(of process: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &ref) == noErr,
              let value = ref?.takeRetainedValue() as String?, !value.isEmpty
        else { return nil }
        return value
    }

    // MARK: Camera

    private func isCameraActive() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == 0 else { return false }

        for device in devices {
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
            )
            var running: UInt32 = 0
            var dataUsed: UInt32 = 0
            let status = CMIOObjectGetPropertyData(
                device, &runningAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &dataUsed, &running
            )
            if status == 0 && running != 0 { return true }
        }
        return false
    }
}
