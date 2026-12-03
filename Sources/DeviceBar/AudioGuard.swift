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

/// Keeps "mic-only" devices (e.g. DJI Mic: Bluetooth headset profile, no speaker) from becoming the
/// sound output. macOS switches output to any headset that connects and has no setting to stop it,
/// so we watch the default output and switch it straight back.
/// The other half: when headphones connect, macOS also moves the *input* to them. If a mic-only
/// device is around, input goes back to it — but only for switches right after a device connects,
/// so picking another mic by hand later still sticks.
final class AudioGuard {
    private let defaults = UserDefaults.standard
    var onSuggest: ((String) -> Void)?
    var onRestore: ((String, String) -> Void)?   // (blocked device, restored to)

    private var lastGood: String?
    private var firstSeen: [String: Date] = [:]
    private var steal: (by: String, from: String, at: Date)?
    private var lastRemoval = Date.distantPast

    /// Matched by device name: readable in the menu, stable across reconnects.
    var micOnly: Set<String> {
        get { Set(defaults.stringArray(forKey: "micOnly") ?? ["DJI Mic Mini-22C75A"]) }
        set { defaults.set(newValue.sorted(), forKey: "micOnly") }
    }
    /// Devices the user said "no" to; never asked again.
    private var declined: Set<String> {
        get { Set(defaults.stringArray(forKey: "micOnlyDeclined") ?? []) }
        set { defaults.set(newValue.sorted(), forKey: "micOnlyDeclined") }
    }

    /// No mic-only device around: record with the built-in mic instead of the headphones' own,
    /// which keeps Bluetooth headphones out of the low-quality call profile. Off = macOS behavior.
    var preferBuiltInMic: Bool {
        get { defaults.bool(forKey: "preferBuiltInMic") }
        set { defaults.set(newValue, forKey: "preferBuiltInMic"); if newValue { applyInputRule() } }
    }

    var currentOutput: String { CoreAudioHW.name(CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultOutputDevice)) }

    func start() {
        for id in CoreAudioHW.devices() { firstSeen[CoreAudioHW.name(id)] = .distantPast }
        CoreAudioHW.listen(kAudioHardwarePropertyDevices) { [weak self] in self?.noteNewDevices() }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.outputChanged() }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultSystemOutputDevice) { [weak self] in self?.systemOutputChanged() }
        CoreAudioHW.listen(kAudioHardwarePropertyDefaultInputDevice) { [weak self] in self?.inputChanged() }
        outputChanged()
    }

    /// A choice made from the menu: never treat it as a newly connected device grabbing the default.
    func pick(_ sel: AudioObjectPropertySelector, _ id: AudioDeviceID) {
        firstSeen[CoreAudioHW.name(id)] = .distantPast
        CoreAudioHW.setDefault(sel, id)
        if sel == kAudioHardwarePropertyDefaultOutputDevice {
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, id)
        }
    }

    func setMicOnly(_ name: String, _ on: Bool) {
        if on { micOnly.insert(name) } else { micOnly.remove(name) }
        if on { outputChanged() }   // it may be the current output right now
    }

    func decline(_ name: String) { declined.insert(name) }

    /// Inputs and outputs both: AirPods' mic is a separate CoreAudio device from their speaker.
    private func noteNewDevices() {
        let present = Set(CoreAudioHW.devices().map(CoreAudioHW.name))
        if firstSeen.keys.contains(where: { !present.contains($0) }) { lastRemoval = Date() }
        firstSeen = firstSeen.filter { present.contains($0.key) }   // forget unplugged ones: a reconnect counts as new again
        for name in present where firstSeen[name] == nil { firstSeen[name] = Date() }
    }

    private func isNew(_ name: String, within seconds: TimeInterval) -> Bool {
        Date().timeIntervalSince(firstSeen[name] ?? Date()) < seconds
    }

    /// System switches (a device just connected, or one just went away) get corrected;
    /// a pick made by hand — from this menu or System Settings — is left alone.
    private func inputChanged() {
        noteNewDevices()
        let cur = CoreAudioHW.name(CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultInputDevice))
        applyInputRule(auto: isNew(cur, within: 10) || Date().timeIntervalSince(lastRemoval) < 3)
    }

    private func applyInputRule(auto: Bool = true) {
        let cur = CoreAudioHW.name(CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultInputDevice))
        let ins = CoreAudioHW.inputs()
        guard let target = AudioGuard.inputTarget(current: cur, auto: auto, inputs: ins.map(\.name),
                                                  builtIn: ins.first { CoreAudioHW.isBuiltIn($0.id) }?.name,
                                                  micOnly: micOnly, preferBuiltIn: preferBuiltInMic),
              let id = ins.first(where: { $0.name == target })?.id else { return }
        CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultInputDevice, id)
        onRestore?(cur, target)
    }

    private func outputChanged() {
        noteNewDevices()
        let cur = currentOutput
        let outs = CoreAudioHW.outputs()

        if micOnly.contains(cur) {
            guard let target = AudioGuard.restoreTarget(lastGood: lastGood, outputs: outs.map(\.name), micOnly: micOnly),
                  let id = outs.first(where: { $0.name == target })?.id else { return }
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultOutputDevice, id)
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, id)
            onRestore?(cur, target)
            return
        }

        // Learning: a device that just connected took the output, and within 10s the user put it
        // back by hand while that device is still connected → offer to mark it mic-only.
        let now = Date()
        if let s = steal, now.timeIntervalSince(s.at) < 10, cur == s.from,
           outs.contains(where: { $0.name == s.by }), !declined.contains(s.by) {
            steal = nil
            onSuggest?(s.by)
        } else if let prev = lastGood, prev != cur, isNew(cur, within: 5) {
            steal = (cur, prev, now)
        } else {
            steal = nil
        }
        lastGood = cur
    }

    /// Alert sounds follow a separate "system output" device; keep it off mic-only devices too.
    private func systemOutputChanged() {
        let sys = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultSystemOutputDevice)
        let def = CoreAudioHW.getDefault(kAudioHardwarePropertyDefaultOutputDevice)
        if micOnly.contains(CoreAudioHW.name(sys)), !micOnly.contains(CoreAudioHW.name(def)) {
            CoreAudioHW.setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, def)
        }
    }

    /// Input after a system switch: a connected mic-only device first, else the built-in mic if preferred.
    static func inputTarget(current: String, auto: Bool, inputs: [String], builtIn: String?,
                            micOnly: Set<String>, preferBuiltIn: Bool) -> String? {
        guard auto else { return nil }
        let target = inputs.first { micOnly.contains($0) } ?? (preferBuiltIn ? builtIn : nil)
        return target == current ? nil : target
    }

    /// Where to send the output instead: the previous device if still there, else the first non-mic-only one.
    static func restoreTarget(lastGood: String?, outputs: [String], micOnly: Set<String>) -> String? {
        let ok = outputs.filter { !micOnly.contains($0) }
        if let l = lastGood, ok.contains(l) { return l }
        return ok.first
    }
}
