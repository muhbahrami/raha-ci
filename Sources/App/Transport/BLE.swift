import Foundation
import CoreBluetooth

enum PolBLE {
    static let service = CBUUID(string: "6F1B0001-7A3C-4E0B-9C5D-0A9B0C0D0E01")
    static let ctrlWrite = CBUUID(string: "6F1B0002-7A3C-4E0B-9C5D-0A9B0C0D0E01")
    static let ctrlNotify = CBUUID(string: "6F1B0003-7A3C-4E0B-9C5D-0A9B0C0D0E01")
    static let psm = CBUUID(string: "6F1B0004-7A3C-4E0B-9C5D-0A9B0C0D0E01")
    static let info = CBUUID(string: "6F1B0005-7A3C-4E0B-9C5D-0A9B0C0D0E01")
    static let restoreID = "ir.rahadata.pol.central"
    static let savedPeripheralKey = "pol.ble.peripheral"
}

/// لینکِ L2CAP CoC (جریانِ بایتی)
final class BLEL2CAPLink: Link {
    let kind: LinkKind = .l2cap
    var onState: ((LinkState) -> Void)?
    var onPacket: (([UInt8]) -> Void)?
    weak var central: BLECentral?
    fileprivate var reader = PacketReader()
    fileprivate var isUp = false

    init(central: BLECentral) { self.central = central }
    func open() {
        central?.ensureStarted()
        if isUp { DispatchQueue.main.async { [weak self] in if self?.isUp == true { self?.onState?(.up) } } }
    }
    func send(_ packet: [UInt8]) { central?.l2capWrite(packet) }
    func close() { central?.closeL2CAP() }
}

/// لینکِ GATT (CTRL_WRITE / CTRL_NOTIFY): پشتیبان و بیدارباش
final class BLEGattLink: Link {
    let kind: LinkKind = .gatt
    var onState: ((LinkState) -> Void)?
    var onPacket: (([UInt8]) -> Void)?
    weak var central: BLECentral?
    fileprivate var reader = PacketReader()
    fileprivate var isUp = false

    init(central: BLECentral) { self.central = central }
    func open() {
        central?.ensureStarted()
        if isUp { DispatchQueue.main.async { [weak self] in if self?.isUp == true { self?.onState?(.up) } } }
    }
    func send(_ packet: [UInt8]) { central?.gattWrite(packet) }
    func close() { /* اتصالِ GATT با خودِ BLE همراه است */ }
}

final class BLECentral: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, StreamDelegate {
    private(set) var manager: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wantConnected = false
    private var wCtrl: CBCharacteristic?
    private var nCtrl: CBCharacteristic?
    private var psmChar: CBCharacteristic?
    private var channel: CBL2CAPChannel?
    private var psmCandidates = [UInt16]()
    private var outBuf = [UInt8]()
    private var gattQueue = [[UInt8]]()

    private(set) lazy var l2cap = BLEL2CAPLink(central: self)
    private(set) lazy var gatt = BLEGattLink(central: self)
    var onStatus: ((String) -> Void)?

    /// باید زود (didFinishLaunching) صدا زده شود تا state restoration کار کند
    func ensureStarted() {
        wantConnected = true
        if manager == nil {
            manager = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionRestoreIdentifierKey: PolBLE.restoreID])
        } else if manager?.state == .poweredOn {
            connectOrScan()
        }
    }

    func stop() {
        wantConnected = false
        manager?.stopScan()
        closeL2CAP()
        if let p = peripheral { manager?.cancelPeripheralConnection(p) }
    }

    // MARK: Central
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onStatus?("bluetooth state \(central.state.rawValue)")
        if central.state == .poweredOn, wantConnected { connectOrScan() }
        if central.state != .poweredOn { setAllDown() }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let ps = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral], let p = ps.first {
            peripheral = p
            p.delegate = self
            wantConnected = true
        }
    }

    private func connectOrScan() {
        guard let m = manager, m.state == .poweredOn else { return }
        if let p = peripheral {
            if p.state == .disconnected { m.connect(p, options: nil) }   // اتصالِ معلق؛ در پس‌زمینه هم بیدار می‌کند
            else if p.state == .connected, wCtrl == nil { p.discoverServices([PolBLE.service]) }
            return
        }
        if let s = UserDefaults.standard.string(forKey: PolBLE.savedPeripheralKey), let id = UUID(uuidString: s),
           let p = m.retrievePeripherals(withIdentifiers: [id]).first {
            peripheral = p
            p.delegate = self
            m.connect(p, options: nil)
            return
        }
        if let p = m.retrieveConnectedPeripherals(withServices: [PolBLE.service]).first {
            peripheral = p
            p.delegate = self
            m.connect(p, options: nil)
            return
        }
        m.scanForPeripherals(withServices: [PolBLE.service], options: nil)
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        central.stopScan()
        peripheral = p
        p.delegate = self
        UserDefaults.standard.set(p.identifier.uuidString, forKey: PolBLE.savedPeripheralKey)
        central.connect(p, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.delegate = self
        p.discoverServices([PolBLE.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if wantConnected { central.connect(p, options: nil) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        setAllDown()
        if wantConnected { central.connect(p, options: nil) }
    }

    private func setAllDown() {
        wCtrl = nil; nCtrl = nil; psmChar = nil
        closeL2CAP()
        gattQueue.removeAll()
        gatt.reader.reset()
        gatt.isUp = false
        gatt.onState?(.down)
    }

    // MARK: Peripheral
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == PolBLE.service }) else { return }
        p.discoverCharacteristics([PolBLE.ctrlWrite, PolBLE.ctrlNotify, PolBLE.psm, PolBLE.info], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] {
            switch c.uuid {
            case PolBLE.ctrlWrite: wCtrl = c
            case PolBLE.ctrlNotify: nCtrl = c
            case PolBLE.psm: psmChar = c
            default: break
            }
        }
        if let n = nCtrl { p.setNotifyValue(true, for: n) }
        if let c = psmChar { p.readValue(for: c) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if c.uuid == PolBLE.ctrlNotify, c.isNotifying, error == nil {
            gatt.reader.reset()
            gatt.isUp = true
            gatt.onState?(.up)
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let d = c.value, error == nil else { return }
        if c.uuid == PolBLE.ctrlNotify {
            for pkt in gatt.reader.feed([UInt8](d)) { gatt.onPacket?(pkt) }
        } else if c.uuid == PolBLE.psm {
            psmCandidates = PolBLEInfo.parsePSM([UInt8](d))
            tryNextPSM()
        }
    }

    private func tryNextPSM() {
        guard channel == nil, let p = peripheral, !psmCandidates.isEmpty else { return }
        let psm = psmCandidates.removeFirst()
        p.openL2CAPChannel(CBL2CAPPSM(psm))
    }

    func peripheral(_ p: CBPeripheral, didOpen ch: CBL2CAPChannel?, error: Error?) {
        guard let ch = ch, error == nil else { tryNextPSM(); return }
        psmCandidates.removeAll()
        channel = ch
        l2cap.reader.reset()
        outBuf.removeAll()
        for s in [ch.inputStream, ch.outputStream] {
            s?.delegate = self
            s?.schedule(in: .main, forMode: .default)
            s?.open()
        }
        l2cap.isUp = true
        l2cap.onState?(.up)
    }

    func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) { flushGatt() }

    // MARK: Streams
    func stream(_ aStream: Stream, handle eventCode: Stream.Event) {
        guard let ch = channel else { return }
        switch eventCode {
        case .hasBytesAvailable:
            guard let ins = ch.inputStream else { return }
            var buf = [UInt8](repeating: 0, count: 4096)
            while ins.hasBytesAvailable {
                let n = ins.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                for pkt in l2cap.reader.feed(Array(buf[0..<n])) { l2cap.onPacket?(pkt) }
            }
        case .hasSpaceAvailable:
            flushL2CAP()
        case .endEncountered, .errorOccurred:
            closeL2CAP()
        default:
            break
        }
    }

    func l2capWrite(_ pkt: [UInt8]) {
        outBuf += pkt
        flushL2CAP()
    }

    private func flushL2CAP() {
        guard let outs = channel?.outputStream, !outBuf.isEmpty else { return }
        while !outBuf.isEmpty, outs.hasSpaceAvailable {
            let n = outBuf.withUnsafeBufferPointer { outs.write($0.baseAddress!, maxLength: $0.count) }
            if n <= 0 { break }
            outBuf.removeFirst(n)
        }
    }

    func closeL2CAP() {
        guard let ch = channel else { return }
        channel = nil
        for s in [ch.inputStream, ch.outputStream] {
            s?.delegate = nil
            s?.close()
            s?.remove(from: .main, forMode: .default)
        }
        outBuf.removeAll()
        l2cap.isUp = false
        l2cap.onState?(.down)
        // اگر همچنان وصلیم، دوباره امتحان کن
        if wantConnected, let c = psmChar, let p = peripheral, p.state == .connected { p.readValue(for: c) }
    }

    func gattWrite(_ pkt: [UInt8]) {
        guard let p = peripheral, wCtrl != nil else { return }
        let mtu = max(20, p.maximumWriteValueLength(for: .withoutResponse))
        var i = 0
        while i < pkt.count {
            let e = min(pkt.count, i + mtu)
            gattQueue.append(Array(pkt[i..<e]))
            i = e
        }
        flushGatt()
    }

    private func flushGatt() {
        guard let p = peripheral, let w = wCtrl else { return }
        while !gattQueue.isEmpty, p.canSendWriteWithoutResponse {
            let chunk = gattQueue.removeFirst()
            p.writeValue(Data(chunk), for: w, type: .withoutResponse)
        }
    }
}
