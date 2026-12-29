import CoreBluetooth
import Foundation
import Network

/// Телефон Android рядом по Bluetooth. Роутер может не пускать устройства друг к другу, а прямая связь Apple с Android не
/// говорит. Android объявляет себя, iPhone и Mac его находят и держат одну дорогу, пока приложение открыто.
@MainActor
final class Air: NSObject {
    /// Имя службы общее с `AirRoad.kt`; в объявлении рядом с ним номер дороги.
    private static let service = CBUUID(string: "5B0F7C1E-3D52-4B8A-9E36-A1C47D20F6C1")
    private static let seeking = 6.0, resting = 8.0, meeting = 12.0

    private let me: Peer, secret: Secret
    private var central: CBCentralManager?
    private var phone: CBPeripheral?, road: CBL2CAPPSM = 0
    private var channel: CBL2CAPChannel?, talk: AirTalk?
    private var listener: NWListener?
    private var strangers = Set<UUID>()
    private var isOn = false
    private var plan: Task<Void, Never>?

    /// Кто рядом и куда ему звонить: в свою же дверь на этом устройстве, а оттуда по Bluetooth.
    private(set) var near: (peer: Peer, place: NWEndpoint)?
    /// Для журнала: на каком шаге связь.
    private(set) var step = "" { didSet { if step != oldValue { onStep() } } }
    var door: () -> NWEndpoint.Port? = { nil }
    var onChange: () -> Void = {}
    var onNote: (_ word: Character, _ text: String) -> Void = { _, _ in }
    /// Дорога легла и свободна.
    var onRoad: () -> Void = {}
    var onStep: () -> Void = {}

    init(me: Peer, secret: Secret) { (self.me, self.secret) = (me, secret) }

    func start() {
        isOn = true
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try? NWListener(using: params)
        listener?.newConnectionHandler = { [weak self] link in
            MainActor.assumeIsolated { if self?.talk?.call(link) != true { link.cancel() } }
        }
        listener?.start(queue: .main)
        // Разрешение система спросит сама.
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        isOn = false
        plan?.cancel()
        listener?.cancel()
        listener = nil
        if central?.state == .poweredOn { central?.stopScan() }
        leave()
        central = nil
    }

    func tell(_ word: Character, _ text: String) -> Bool { talk?.tell(word, text) ?? false }

    // MARK: Поиск

    private func seek() {
        guard isOn, phone == nil, let central, central.state == .poweredOn else { return }
        // Номер дороги приходит вторым объявлением, поэтому слушаем все.
        central.scanForPeripherals(withServices: [Self.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        after(Self.seeking) { air in
            guard air.phone == nil else { return }
            air.central?.stopScan()
            air.after(Self.resting) { $0.seek() }
        }
    }

    private func after(_ seconds: Double, _ work: @escaping @MainActor (Air) -> Void) {
        plan?.cancel()
        plan = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, let self { work(self) }
        }
    }

    /// Телефон ушёл или знакомство не сложилось.
    private func leave() {
        let old = phone, talk = talk
        (phone, channel, self.talk) = (nil, nil, nil)
        talk?.end()
        if let old, central?.state == .poweredOn { central?.cancelPeripheralConnection(old) }
        if near != nil {
            near = nil
            onChange()
        }
        if isOn { after(1) { $0.seek() } }
    }

    private func ask() {
        phone?.openL2CAPChannel(road)
        after(Self.meeting) { if $0.talk?.isIdle != true { $0.leave() } }
    }

    private func met(_ peer: Peer) {
        plan?.cancel()
        guard let port = listener?.port else { return leave() }
        let isNew = near?.peer != peer
        step = "рядом \(peer.name)"
        near = (peer, .hostPort(host: "127.0.0.1", port: port))
        onRoad()
        if isNew { onChange() }
    }
}

extension Air: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        step = switch central.state {
        case .poweredOn: "ищу"
        case .unauthorized: "не разрешён"
        case .poweredOff: "выключен"
        default: "недоступен"
        }
        central.state == .poweredOn ? seek() : leave()
    }

    func centralManager(_ central: CBCentralManager, didDiscover found: CBPeripheral, advertisementData about: [String: Any], rssi: NSNumber) {
        guard isOn, phone == nil, !strangers.contains(found.identifier),
              let data = (about[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[Self.service], data.count == 2 else { return }
        step = "нашёл"
        road = data.reduce(0) { $0 << 8 | CBL2CAPPSM($1) }
        central.stopScan()
        phone = found
        found.delegate = self
        central.connect(found)
        after(Self.meeting) { if $0.talk == nil { $0.leave() } }
    }

    func centralManager(_: CBCentralManager, didConnect found: CBPeripheral) {
        guard found === phone else { return }
        step = "соединился"
        ask()
    }

    func centralManager(_: CBCentralManager, didFailToConnect found: CBPeripheral, error: (any Error)?) { if found === phone { leave() } }

    func centralManager(_: CBCentralManager, didDisconnectPeripheral found: CBPeripheral, error: (any Error)?) { if found === phone { leave() } }
}

extension Air: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ found: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: (any Error)?) {
        guard found === phone else { return }
        guard let channel, let input = channel.inputStream, let output = channel.outputStream else {
            step = "дорога не открылась: \(error?.localizedDescription ?? "")"
            return leave()
        }
        step = "дорога открыта"
        let talk = AirTalk(input, output, me: me, secret)
        // Дорога живёт, пока жив сам канал.
        (self.channel, self.talk) = (channel, talk)
        talk.door = { [weak self] in self?.door() }
        talk.onNote = { [weak self] in self?.onNote($0, $1) }
        talk.onPeer = { [weak self] in self?.met($0) }
        talk.onEnd = { [weak self, weak talk] isStrange in
            guard let self, self.talk === talk else { return }
            step = isStrange ? "чужой телефон" : "дорога закрылась"
            if isStrange { strangers.insert(found.identifier) }
            (self.talk, self.channel) = (nil, nil)
            // Разговор кончился, а телефон рядом: сразу кладём новую дорогу.
            near != nil && found.state == .connected ? ask() : leave()
        }
    }
}
