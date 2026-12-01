// Live heart rate over Bluetooth: the standard Heart Rate service (0x180D) that the Fitbit Air,
// Charge 6, Pixel Watch and chest straps broadcast when heart rate sharing is on.

@preconcurrency import CoreBluetooth
import Foundation
import Observation

@MainActor
@Observable
final class HeartRateMonitor: NSObject {
    enum Status: Equatable {
        case off
        case bluetoothOff
        case notAllowed
        case searching
        case connecting(String)
        case connected(String)
    }

    private(set) var status: Status = .off
    private(set) var bpm: Int?
    private(set) var lastReading: Date?
    /// Called on every reading, including in the background, so a live session keeps recording.
    var onReading: ((Int) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wanted = false
    private var fakeTimer: Timer?

    static let heartRateService = CBUUID(string: "180D")
    static let measurement = CBUUID(string: "2A37")
    private static let savedDevice = "hrDeviceID"

    var deviceName: String? {
        switch status {
        case let .connected(n), let .connecting(n): n
        default: nil
        }
    }

    /// A reading in the last 5 seconds.
    var isLive: Bool { lastReading.map { Date.now.timeIntervalSince($0) < 5 } ?? false }

    func start() {
        wanted = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeHR") { startFake(); return }
        #endif
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            connectOrScan()
        }
    }

    func stop() {
        wanted = false
        fakeTimer?.invalidate()
        fakeTimer = nil
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        central?.stopScan()
        peripheral = nil
        status = .off
        bpm = nil
    }

    /// Forget the saved device and look for any heart rate monitor.
    func forgetDevice() {
        UserDefaults.standard.removeObject(forKey: Self.savedDevice)
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        if wanted { connectOrScan() }
    }

    private func connectOrScan() {
        guard wanted, let central else { return }
        switch central.state {
        case .poweredOn: break
        case .unauthorized: status = .notAllowed; return
        case .poweredOff: status = .bluetoothOff; return
        default: return
        }
        if let id = UserDefaults.standard.string(forKey: Self.savedDevice).flatMap(UUID.init(uuidString:)),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
            return
        }
        if let already = central.retrieveConnectedPeripherals(withServices: [Self.heartRateService]).first {
            connect(already)
            return
        }
        status = .searching
        central.scanForPeripherals(withServices: [Self.heartRateService])
    }

    private func connect(_ p: CBPeripheral) {
        central?.stopScan()
        peripheral = p
        p.delegate = self
        status = .connecting(p.name ?? "Heart rate monitor")
        central?.connect(p)
    }

    /// Heart Rate Measurement: flags byte, then the rate as 8 or 16 bits.
    nonisolated static func parse(_ data: Data) -> Int? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }
        if bytes[0] & 0x01 == 0 { return Int(bytes[1]) }
        guard bytes.count >= 3 else { return nil }
        return Int(bytes[1]) | Int(bytes[2]) << 8
    }

    private func received(_ value: Int) {
        guard value > 20, value < 250 else { return }
        bpm = value
        lastReading = .now
        onReading?(value)
    }

    #if DEBUG
    /// Simulator stand-in: a believable indoor bike heart rate.
    private func startFake() {
        status = .connected("Fitbit Air (simulated)")
        var value = 118
        fakeTimer?.invalidate()
        fakeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            value = min(176, max(96, value + Int.random(in: -2...4) - (value > 158 ? 3 : 0)))
            let v = value
            MainActor.assumeIsolated { self?.received(v) }
        }
    }
    #endif
}

extension HeartRateMonitor: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { connectOrScan() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated { connect(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedDevice)
            status = .connected(peripheral.name ?? "Heart rate monitor")
            peripheral.discoverServices([Self.heartRateService])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            self.peripheral = nil
            status = .searching
            central.scanForPeripherals(withServices: [Self.heartRateService])
        }
    }

    /// Sharing dropped (common at the end of a workout): keep trying until the session ends.
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard wanted else { return }
            status = .connecting(peripheral.name ?? "Heart rate monitor")
            central.connect(peripheral)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in peripheral.services ?? [] where s.uuid == Self.heartRateService {
                peripheral.discoverCharacteristics([Self.measurement], for: s)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] where c.uuid == Self.measurement {
                peripheral.setNotifyValue(true, for: c)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let value = Self.parse(data) else { return }
        MainActor.assumeIsolated { received(value) }
    }
}
