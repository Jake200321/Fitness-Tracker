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
    /// What's stopping readings, in plain words, when connected but nothing arrives.
    private(set) var issue: String?
    /// Called on every reading, including in the background, so a live session keeps recording.
    var onReading: ((Int) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wanted = false
    private var fakeTimer: Timer?
    private var watchdog: Task<Void, Never>?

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
        watchdog?.cancel()
        issue = nil
        lastReading = nil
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
            log("using already-connected \(already.name ?? "?") \(already.identifier)")
            connect(already)
            return
        }
        status = .searching
        log("scanning")
        central.scanForPeripherals(withServices: [Self.heartRateService])
    }

    private func connect(_ p: CBPeripheral) {
        central?.stopScan()
        peripheral = p
        p.delegate = self
        status = .connecting(p.name ?? "Heart rate monitor")
        log("connecting \(p.name ?? "?") \(p.identifier) state \(p.state.rawValue)")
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
        if lastReading == nil { log("first reading \(value) bpm") }
        bpm = value
        lastReading = .now
        issue = nil
        onReading?(value)
    }

    nonisolated static func log(_ message: String) { print("[HR] \(message)") }
    private func log(_ message: String) { Self.log(message) }

    /// Connected and subscribed, but silent: the band only streams while Share heart rate is on in Google Health.
    /// Stay connected (the band doesn't advertise while it's connected to this phone) and re-ask every 8 s,
    /// so readings start as soon as sharing is turned on.
    private func startWatchdog(for p: CBPeripheral) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var tries = 0
            while true {
                try? await Task.sleep(for: .seconds(8))
                guard let self, !Task.isCancelled, self.wanted, self.peripheral?.identifier == p.identifier else { return }
                if self.isLive { tries = 0; continue }
                tries += 1
                self.issue = "Connected, but your Fitbit isn't sharing heart rate. In Google Health, open Fitbit Air → Share heart rate."
                let measurements = (p.services ?? []).filter { $0.uuid == Self.heartRateService }
                    .flatMap { $0.characteristics ?? [] }.filter { $0.uuid == Self.measurement }
                if measurements.isEmpty {
                    self.log("still silent (\(tries)); rediscovering services")
                    p.discoverServices(nil)
                } else {
                    self.log("still silent (\(tries)); re-subscribing")
                    for c in measurements {
                        p.setNotifyValue(false, for: c)
                        p.setNotifyValue(true, for: c)
                    }
                }
            }
        }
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
        Self.log("bluetooth state \(central.state.rawValue)")
        MainActor.assumeIsolated { connectOrScan() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        Self.log("found \(peripheral.name ?? "?") \(peripheral.identifier) rssi \(RSSI) ad \(advertisementData.keys.sorted())")
        MainActor.assumeIsolated { connect(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedDevice)
            status = .connected(peripheral.name ?? "Heart rate monitor")
            log("connected \(peripheral.identifier); discovering services")
            peripheral.discoverServices(nil)
            startWatchdog(for: peripheral)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Self.log("failed to connect: \(error?.localizedDescription ?? "no error")")
        MainActor.assumeIsolated {
            self.peripheral = nil
            status = .searching
            central.scanForPeripherals(withServices: [Self.heartRateService])
        }
    }

    /// Sharing dropped (common at the end of a workout): keep trying until the session ends.
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Self.log("disconnected: \(error?.localizedDescription ?? "no error")")
        MainActor.assumeIsolated {
            guard wanted, self.peripheral?.identifier == peripheral.identifier else { return }
            status = .connecting(peripheral.name ?? "Heart rate monitor")
            central.connect(peripheral)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        Self.log("services \(services.map(\.uuid.uuidString)) error \(error?.localizedDescription ?? "none")")
        MainActor.assumeIsolated {
            let hr = services.filter { $0.uuid == Self.heartRateService }
            if hr.isEmpty {
                issue = "The band is connected but isn't sharing heart rate. In Google Health, open Fitbit Air → Share heart rate."
            }
            for s in hr { peripheral.discoverCharacteristics([Self.measurement], for: s) }
        }
    }

    /// Turning sharing on or off changes the band's services.
    nonisolated func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        Self.log("services changed")
        peripheral.discoverServices(nil)
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let chars = service.characteristics ?? []
        Self.log("characteristics \(chars.map { "\($0.uuid.uuidString) props \($0.properties.rawValue)" }) error \(error?.localizedDescription ?? "none")")
        MainActor.assumeIsolated {
            for c in chars where c.uuid == Self.measurement {
                peripheral.setNotifyValue(true, for: c)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Self.log("notify \(characteristic.uuid.uuidString) on=\(characteristic.isNotifying) error \(error?.localizedDescription ?? "none")")
        if let error {
            let text = error.localizedDescription
            MainActor.assumeIsolated { issue = "The band refused heart rate: \(text)" }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { Self.log("value error \(error.localizedDescription)") }
        guard let data = characteristic.value, let value = Self.parse(data) else { return }
        MainActor.assumeIsolated { received(value) }
    }
}
