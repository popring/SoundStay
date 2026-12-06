import Foundation
import IOBluetooth
import CoreBluetooth
import IOKit.ps

struct BatteryLevel {
    var label: String      // "" for single-battery devices, left / right / case for AirPods-style
    var percent: Int
    var isCase = false
    var alerts: Bool { !isCase }   // a draining case isn't worth a nag
}

struct DeviceBattery {
    var name: String
    var levels: [BatteryLevel]
    var charging = false
    var notify = true   // the Mac warns about its own battery; don't double up

    var lowest: Int? { levels.filter(\.alerts).map(\.percent).min() }
    var summary: String {
        levels.isEmpty ? "—" : levels.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: " · ")
    }
}

enum Battery {
    static var macName: String { L("这台 Mac", "This Mac") }

    /// The Mac's internal battery; nil on desktops.
    static func mac() -> DeviceBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return DeviceBattery(name: macName, levels: [BatteryLevel(label: "", percent: cur * 100 / max)],
                                 charging: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                                 notify: false)
        }
        return nil
    }

    /// Connected Bluetooth devices, with what macOS itself knows about their battery.
    /// The batteryPercent* properties are private (they back the Control Center readout):
    /// they cover AirPods and HFP headsets such as the DJI Mic. Guarded by responds(to:)
    /// so a future macOS that drops them degrades to "—" instead of crashing.
    static func classic() -> [DeviceBattery] {
        // Before the Bluetooth permission is granted, IOBluetooth blocks the calling thread until the
        // user answers the prompt — on the main thread that also freezes the audio guard.
        guard CBManager.authorization == .allowedAlways else { return [] }
        return (IOBluetoothDevice.pairedDevices() ?? []).compactMap { $0 as? IOBluetoothDevice }
            .filter { $0.isConnected() }
            .map { d in
                func v(_ key: String) -> Int {
                    guard d.responds(to: NSSelectorFromString(key)) else { return 0 }
                    return (d.value(forKey: key) as? NSNumber)?.intValue ?? 0
                }
                var levels: [BatteryLevel] = []
                for (key, label) in [("batteryPercentLeft", L("左", "L")), ("batteryPercentRight", L("右", "R")),
                                     ("batteryPercentCase", L("盒", "Case"))] where v(key) > 0 {
                    levels.append(BatteryLevel(label: label, percent: v(key), isCase: key == "batteryPercentCase"))
                }
                if levels.isEmpty, v("batteryPercentSingle") > 0 {
                    levels.append(BatteryLevel(label: "", percent: v("batteryPercentSingle")))
                }
                return DeviceBattery(name: d.name ?? d.addressString ?? "?", levels: levels)
            }
            .sorted { $0.name < $1.name }
    }

    /// BLE readings fill in devices macOS shows no battery for (third-party mice / keyboards).
    static func merge(classic: [DeviceBattery], ble: [String: Int]) -> [DeviceBattery] {
        classic.map { d in
            guard d.levels.isEmpty, let p = ble[d.name] else { return d }
            return DeviceBattery(name: d.name, levels: [BatteryLevel(label: "", percent: p)])
        }
    }

    /// Alerts fire at `line`% and again at half of it, once each; climbing back above line+5 (charged) re-arms them.
    /// Returns the threshold to alert for (nil = stay quiet) and the new remembered state.
    static func crossed(percent: Int, alreadyAt: Int?, line: Int = 20) -> (alert: Int?, state: Int?) {
        if percent > line + 5 { return (nil, nil) }
        guard let t = [line / 2, line].first(where: { percent <= $0 }) else { return (nil, alreadyAt) }
        if let a = alreadyAt, a <= t { return (nil, a) }
        return (t, t)
    }
}

/// Standard BLE Battery Service (0x180F / 0x2A19), which most third-party BLE mice and keyboards expose.
/// The device is already connected by the system; connecting here just gives this app a GATT handle.
final class BLEBattery: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private let service = CBUUID(string: "180F")
    private let level = CBUUID(string: "2A19")
    private(set) var readings: [String: Int] = [:]   // device name → percent
    var onUpdate: (() -> Void)?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func refresh() {
        guard central.state == .poweredOn else { return }
        for p in central.retrieveConnectedPeripherals(withServices: [service]) {
            if let known = peripherals[p.identifier], known.state == .connected,
               let c = known.services?.first(where: { $0.uuid == service })?
                   .characteristics?.first(where: { $0.uuid == level }) {
                known.readValue(for: c)
                continue
            }
            peripherals[p.identifier] = p
            p.delegate = self
            central.connect(p)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        refresh()
        onUpdate?()   // permission may have just been granted: classic devices are readable now
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([service])
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where s.uuid == service { p.discoverCharacteristics([level], for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] where c.uuid == level {
            p.readValue(for: c)
            if c.properties.contains(.notify) { p.setNotifyValue(true, for: c) }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == level, let byte = c.value?.first else { return }
        readings[p.name ?? "?"] = Int(byte)
        onUpdate?()
    }
}
