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
/// On: the device you picked stays put. When macOS switches on its own (a device just connected,
/// or one just went away), we switch back to the most recent device you picked by hand that is
/// still connected. Picks by hand — from this menu or System Settings — become the new lock.
final class AudioGuard {
    private let defaults = UserDefaults.standard
    private var firstSeen: [String: Date] = [:]
    private var lastRemoval = Date.distantPast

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
    }

    /// Picked by hand, most recent first. Matched by name: stable across reconnects.
    func history(_ side: Side) -> [String] { defaults.stringArray(forKey: side.key.lowercased() + "History") ?? [] }
    private func remember(_ side: Side, _ name: String) {
        defaults.set(AudioGuard.remembering(name, in: history(side)), forKey: side.key.lowercased() + "History")
    }

    func current(_ side: Side) -> String { CoreAudioHW.name(CoreAudioHW.getDefault(side.sel)) }

    func start() {
        migrate()
        for id in CoreAudioHW.devices() { firstSeen[CoreAudioHW.name(id)] = .distantPast }
        CoreAudioHW.listen(kAudioHardwarePropertyDevices) { [weak self] in self?.devicesChanged() }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.defaultChanged(AudioGuard.output) }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultInputDevice) { [weak self] in self?.defaultChanged(AudioGuard.input) }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultSystemOutputDevice) { [weak self] in self?.systemOutputChanged() }
    }

    /// A choice made from the menu: the new lock, never mistaken for a device grabbing the default.
    func pick(_ side: Side, _ id: AudioDeviceID) {
        let name = CoreAudioHW.name(id)
        firstSeen[name] = .distantPast
        remember(side, name)
        set(side, id)
    }

    private func set(_ side: Side, _ id: AudioDeviceID) {
        CoreAudioHW.setDefault(side.sel, id)
        if side.sel == kAudioHardwarePropertyDefaultOutputDevice {   // alert sounds follow the output
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, id)
        }
    }

    /// Inputs and outputs both: AirPods' mic is a separate CoreAudio device from their speaker.
    private func noteNewDevices() {
        let present = Set(CoreAudioHW.devices().map(CoreAudioHW.name))
        if firstSeen.keys.contains(where: { !present.contains($0) }) { lastRemoval = Date() }
        firstSeen = firstSeen.filter { present.contains($0.key) }   // forget unplugged ones: a reconnect counts as new again
        for name in present where firstSeen[name] == nil { firstSeen[name] = Date() }
    }

    /// A locked device came back: switch to it.
    private func devicesChanged() {
        noteNewDevices()
        enforce(AudioGuard.output)
        enforce(AudioGuard.input)
    }

    /// System switches (a device just connected, or one just went away) get corrected;
    /// a pick made by hand becomes the new lock.
    private func defaultChanged(_ side: Side) {
        noteNewDevices()
        let cur = current(side)
        let auto = Date().timeIntervalSince(firstSeen[cur] ?? Date()) < 10 || Date().timeIntervalSince(lastRemoval) < 3
        if auto { enforce(side) } else { remember(side, cur) }
    }

    private func enforce(_ side: Side) {
        guard isLocked(side) else { return }
        let devs = side.list()
        guard let target = AudioGuard.lockTarget(current: current(side), history: history(side), present: devs.map(\.name)),
              let id = devs.first(where: { $0.name == target })?.id else { return }
        set(side, id)
    }

    /// macOS moves the alert-sound device on its own too; keep it with the locked output.
    private func systemOutputChanged() {
        guard isLocked(AudioGuard.output) else { return }
        let sys = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultSystemOutputDevice)
        let def = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultOutputDevice)
        if sys != def, Date().timeIntervalSince(firstSeen[CoreAudioHW.name(sys)] ?? Date()) < 10 {
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, def)
        }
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

    /// Where a locked side goes: the most recent pick that's connected; nil = leave it.
    static func lockTarget(current: String, history: [String], present: [String]) -> String? {
        guard let t = history.first(where: present.contains) else { return nil }
        return t == current ? nil : t
    }

    static func remembering(_ name: String, in history: [String]) -> [String] {
        Array(([name] + history.filter { $0 != name }).prefix(8))
    }
}
