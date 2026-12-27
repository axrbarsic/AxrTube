import CoreBluetooth
import Flutter

/// Связь с телевизором по Bluetooth: ищет AxrTube на телевизоре и передаёт сообщения туда и обратно.
/// Домашняя сеть не нужна: роутер может не пускать устройства друг к другу.
@MainActor
final class AirBridge: NSObject {
    /// Имена службы общие с телевизором: `AirRole.kt`.
    private static let service = CBUUID(string: "5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B1")
    private static let ask = CBUUID(string: "5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B2")
    private static let answer = CBUUID(string: "5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6B3")
    /// Ищем с передышками, чтобы не тратить батарею; знакомство дольше положенного начинаем сначала.
    private static let seeking = 8.0, resting = 8.0, meeting = 12.0, longest = 512

    private let news: NewsStream
    private var central: CBCentralManager?
    private var television: CBPeripheral?
    private var door: CBCharacteristic?
    private var waiting: [Data] = []
    private var isSending = false, isNear = false, isWanted = false
    private var timer: Timer?

    init(_ registrar: any FlutterPluginRegistrar) {
        news = NewsStream("axrtube/air", registrar)
        super.init()
        news.onListen = { [weak self] in MainActor.assumeIsolated { self?.begin() } }
        news.onCancel = { [weak self] in MainActor.assumeIsolated { self?.end() } }
        let channel = FlutterMethodChannel(name: "axrtube/air/send", binaryMessenger: registrar.messenger())
        channel.setMethodCallHandler { [weak self] call, result in
            MainActor.assumeIsolated {
                let words = call.arguments as? [String: Any]
                if let data = words?["data"] as? FlutterStandardTypedData { self?.send(data.data, to: words?["peer"] as? String) }
                result(nil)
            }
        }
    }

    private func begin() {
        isWanted = true
        // Разрешение система спросит сама, когда приложение впервые обратится к Bluetooth.
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else {
            seek()
        }
    }

    private func end() {
        isWanted = false
        timer?.invalidate()
        if central?.state == .poweredOn { central?.stopScan() }
        leave()
    }

    // MARK: Поиск

    private func seek() {
        guard isWanted, television == nil, let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [Self.service])
        after(Self.seeking) { $0.rest() }
    }

    private func rest() {
        guard television == nil else { return }
        if central?.state == .poweredOn { central?.stopScan() }
        after(Self.resting) { $0.seek() }
    }

    private func after(_ seconds: Double, _ work: @escaping @MainActor (AirBridge) -> Void) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { work(self) }
            }
        }
    }

    /// Связи больше нет или она не сложилась.
    private func leave() {
        guard let television else { return }
        if central?.state == .poweredOn { central?.cancelPeripheralConnection(television) }
        self.television = nil
        door = nil
        waiting = []
        isSending = false
        if isNear { news.say(["peer": television.identifier.uuidString, "isNear": false]) }
        isNear = false
        if isWanted { after(1) { $0.seek() } }
    }

    // MARK: Сообщения

    private func send(_ data: Data, to peer: String?) {
        guard isNear, let television, television.identifier.uuidString == peer else { return }
        // Такой кусок уходит за один раз, без сборки на той стороне.
        let size = min(television.maximumWriteValueLength(for: .withoutResponse), Self.longest)
        waiting += stride(from: 0, to: data.count, by: size).map { data.subdata(in: $0..<min($0 + size, data.count)) }
        next()
    }

    private func next() {
        guard !isSending, let television, let door, !waiting.isEmpty else { return }
        isSending = true
        television.writeValue(waiting.removeFirst(), for: door, type: .withResponse)
    }
}

extension AirBridge: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: seek()
        case .unauthorized: news.fail("Bluetooth не разрешён")
        case .unsupported: news.fail("Bluetooth нет")
        default: leave()
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard isWanted, television == nil else { return }
        central.stopScan()
        television = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
        after(Self.meeting) { if !$0.isNear { $0.leave() } }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        if peripheral === television { leave() }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        if peripheral === television { leave() }
    }
}

extension AirBridge: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else { return leave() }
        peripheral.discoverCharacteristics([Self.ask, Self.answer], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        door = service.characteristics?.first { $0.uuid == Self.ask }
        guard door != nil, let answer = service.characteristics?.first(where: { $0.uuid == Self.answer }) else { return leave() }
        peripheral.setNotifyValue(true, for: answer)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard characteristic.isNotifying else { return leave() }
        guard peripheral === television, !isNear else { return }
        isNear = true
        timer?.invalidate()
        news.say(["peer": peripheral.identifier.uuidString, "isNear": true])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard peripheral === television, let data = characteristic.value else { return }
        news.say(["peer": peripheral.identifier.uuidString, "data": FlutterStandardTypedData(bytes: data)])
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard peripheral === television else { return }
        isSending = false
        if error == nil { next() } else { leave() }
    }

    /// Приложение на телевизоре закрыли или обновили.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) { leave() }
}
