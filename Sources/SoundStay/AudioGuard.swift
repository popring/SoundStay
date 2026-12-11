import Foundation
import CoreAudio

/// Thin CoreAudio wrappers: device list, names, output channels, default devices.
enum CoreAudioHW {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func addr(_ sel: AudioObjectPropertySelector,
                             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func devices() -> [AudioDeviceID] {
        var a = addr(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func name(_ id: AudioDeviceID) -> String {
        var a = addr(kAudioObjectPropertyName)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var name: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name) == noErr, let n = name else { return "?" }
        return n.takeRetainedValue() as String
    }

    static func channels(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
            .reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func isBuiltIn(_ id: AudioDeviceID) -> Bool {
        var a = addr(kAudioDevicePropertyTransportType)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var t: UInt32 = 0
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &t) == noErr && t == kAudioDeviceTransportTypeBuiltIn
    }

    static func getDefault(_ sel: AudioObjectPropertySelector) -> AudioDeviceID {
        var a = addr(sel)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var id = AudioDeviceID(0)
        AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id)
        return id
    }

    @discardableResult
    static func setDefault(_ sel: AudioObjectPropertySelector, _ id: AudioDeviceID) -> Bool {
        var a = addr(sel)
        var id = id
        return AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id) == noErr
    }

    static func listen(_ sel: AudioObjectPropertySelector, _ block: @escaping () -> Void) {
        var a = addr(sel)
        AudioObjectAddPropertyListenerBlock(system, &a, .main) { _, _ in block() }
    }

    /// Devices that can play sound, built-in first (the fallback when nothing better is around).
    static func outputs() -> [(id: AudioDeviceID, name: String)] {
        devices().filter { channels($0, kAudioObjectPropertyScopeOutput) > 0 }
            .sorted { isBuiltIn($0) && !isBuiltIn($1) }
            .map { ($0, name($0)) }
    }

    static func inputs() -> [(id: AudioDeviceID, name: String)] {
        devices().filter { channels($0, kAudioObjectPropertyScopeInput) > 0 }.map { ($0, name($0)) }
    }
}

/// Optional lock on the sound output and input. Off (default) = macOS behavior, untouched.
/// On: only a pick from this app's menu moves the lock. Every other switch — a device connecting,
/// AirPods going into your ears, a choice in Control Center or System Settings — gets switched back
/// to the most recent menu pick that's still connected. CoreAudio doesn't say who changed the
/// default, so guessing "by hand vs. by macOS" from timing let in-ear switches become the lock.
final class AudioGuard {
    private let defaults = UserDefaults.standard

    struct Side {
        let sel: AudioObjectPropertySelector
        let key: String   // "Output" / "Input": lockOutput, outputHistory, …
        var list: () -> [(id: AudioDeviceID, name: String)]
    }
    static let output = Side(sel: kAudioHardwarePropertyDefaultOutputDevice, key: "Output", list: CoreAudioHW.outputs)
    static let input = Side(sel: kAudioHardwarePropertyDefaultInputDevice, key: "Input", list: CoreAudioHW.inputs)

    func isLocked(_ side: Side) -> Bool { defaults.bool(forKey: "lock" + side.key) }

    func setLocked(_ side: Side, _ on: Bool) {
        defaults.set(on, forKey: "lock" + side.key)
        if on { remember(side, current(side)) }   // turning it on locks what's playing / recording now
        Log.write("\(side.key) lock \(on ? "on" : "off") at \(current(side))")
    }

    /// Picked in the menu, most recent first. Matched by name: stable across reconnects.
    func history(_ side: Side) -> [String] { defaults.stringArray(forKey: side.key.lowercased() + "History") ?? [] }
    private func remember(_ side: Side, _ name: String) {
        defaults.set(AudioGuard.remembering(name, in: history(side)), forKey: side.key.lowercased() + "History")
    }

    func current(_ side: Side) -> String { CoreAudioHW.name(CoreAudioHW.getDefault(side.sel)) }

    func start() {
        migrate()
        CoreAudioHW.listen(kAudioHardwarePropertyDevices) { [weak self] in self?.devicesChanged() }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.defaultChanged(AudioGuard.output) }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultInputDevice) { [weak self] in self?.defaultChanged(AudioGuard.input) }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultSystemOutputDevice) { [weak self] in self?.systemOutputChanged() }
    }

    /// A choice made from the menu: the only thing that moves the lock.
    func pick(_ side: Side, _ id: AudioDeviceID) {
        let name = CoreAudioHW.name(id)
        remember(side, name)
        Log.write("\(side.key) picked in menu: \(name)")
        set(side, id)
    }

    private func set(_ side: Side, _ id: AudioDeviceID) {
        CoreAudioHW.setDefault(side.sel, id)
        if side.sel == kAudioHardwarePropertyDefaultOutputDevice {   // alert sounds follow the output
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, id)
        }
    }

    /// A locked device came back, or the current one went away.
    private func devicesChanged() {
        enforce(AudioGuard.output, because: "devices changed")
        enforce(AudioGuard.input, because: "devices changed")
    }

    private func defaultChanged(_ side: Side) {
        enforce(side, because: "default became \(current(side))")
    }

    private func enforce(_ side: Side, because reason: String) {
        guard isLocked(side) else { return }
        let devs = side.list()
        let cur = current(side)
        guard let target = AudioGuard.lockTarget(current: cur, history: history(side), present: devs.map(\.name)),
              let id = devs.first(where: { $0.name == target })?.id else { return }
        Log.write("\(side.key) \(reason): \(cur) → back to \(target)")
        set(side, id)
    }

    /// macOS moves the alert-sound device on its own too; keep it with the locked output.
    private func systemOutputChanged() {
        guard isLocked(AudioGuard.output) else { return }
        let sys = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultSystemOutputDevice)
        let def = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultOutputDevice)
        if sys != def { CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, def) }
    }

    /// v0.1 "mic only" list and "built-in mic when headphones connect" → the two locks.
    private func migrate() {
        let micOnly = defaults.stringArray(forKey: "micOnly") ?? []
        let builtIn = defaults.bool(forKey: "preferBuiltInMic")
        defer { ["micOnly", "micOnlyDeclined", "preferBuiltInMic"].forEach(defaults.removeObject(forKey:)) }
        guard !micOnly.isEmpty || builtIn else { return }
        if !micOnly.isEmpty {
            let out = CoreAudioHW.outputs().map(\.name).filter { !micOnly.contains($0) }
            defaults.set(Array(out.prefix(1)), forKey: "outputHistory")   // built-in comes first in outputs()
            defaults.set(true, forKey: "lockOutput")
            if !micOnly.contains(current(AudioGuard.output)) { remember(AudioGuard.output, current(AudioGuard.output)) }
        }
        let mic = CoreAudioHW.inputs().first { CoreAudioHW.isBuiltIn($0.id) }?.name
        defaults.set(micOnly + (builtIn ? [mic].compactMap { $0 } : []), forKey: "inputHistory")
        setLocked(AudioGuard.input, true)   // also locks the input in use now, like turning it on by hand
    }

    /// Where a locked side goes: the most recent menu pick that's connected; nil = leave it.
    static func lockTarget(current: String, history: [String], present: [String]) -> String? {
        guard let t = history.first(where: present.contains) else { return nil }
        return t == current ? nil : t
    }

    static func remembering(_ name: String, in history: [String]) -> [String] {
        Array(([name] + history.filter { $0 != name }).prefix(8))
    }
}

/// Every lock decision, one line each, so "why did my mic switch?" has an answer.
/// ~/Library/Logs/SoundStay.log, rolled over to SoundStay.old.log at 1 MB.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SoundStay.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func write(_ line: String) {
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
            let old = url.deletingLastPathComponent().appendingPathComponent("SoundStay.old.log")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
        }
        let data = Data("\(stamp.string(from: Date())) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}
