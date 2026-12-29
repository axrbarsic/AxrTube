import CryptoKit
import Foundation
import Network

/// Разговор слышат только свои: ключ выводится из общего аккаунта и сам по сети не идёт.
struct Secret: Sendable {
    let key: SymmetricKey

    init(_ word: String) {
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(word.utf8)), salt: Data("axrtube".utf8), info: Data("courier 2".utf8), outputByteCount: 32
        )
    }

    /// По этой метке свои узнают друг друга в списке сети, а посторонним она ничего не говорит.
    func tag(_ id: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(id.utf8), using: key).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Короткая записка вне разговора: пароль сети по открытому Bluetooth.
    func wrap(_ text: String) -> Data { (try? AES.GCM.seal(Data(text.utf8), using: key).combined) ?? Data() }

    func unwrap(_ data: Data) -> String? {
        guard let box = try? AES.GCM.SealedBox(combined: data), let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    /// Шифруем сами (`Cipher`): общего для Apple и Android вида TLS с ключом аккаунта нет.
    static func road() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        let all = NWParameters(tls: nil, tcp: tcp)
        // Напрямую между устройствами, если роутер их друг к другу не пускает.
        all.includePeerToPeer = true
        all.serviceClass = .responsiveData
        return all
    }
}

/// Шифр одного разговора. Стороны обмениваются одноразовыми ключами, а ключ аккаунта подмешивается в общий: записанный
/// разговор не прочесть и потом, а чужой не прочтёт и первого слова. Каждое направление шифруется своим ключом.
struct Cipher {
    static let hello = Data("AXR2".utf8)
    /// «AXR2» и открытый ключ P-256.
    static let helloSize = 4 + 65
    /// Самая большая запись; к ней прибавляется подпись.
    static let most = 1 << 20, tagSize = 16

    private let ours: SymmetricKey, theirs: SymmetricKey
    private var said: UInt64 = 0, heard: UInt64 = 0

    /// [mine] и [other] — приветствия сторон, [isCaller] — звонили мы.
    init?(_ own: P256.KeyAgreement.PrivateKey, mine: Data, other: Data, isCaller: Bool, _ secret: Secret) {
        guard other.count == Self.helloSize, other.prefix(4) == Self.hello, mine != other,
              let key = try? P256.KeyAgreement.PublicKey(x963Representation: other.dropFirst(4)),
              let shared = try? own.sharedSecretFromKeyAgreement(with: key) else { return nil }
        let word = SymmetricKey(data: shared.withUnsafeBytes { Data($0) } + secret.key.withUnsafeBytes { Data($0) })
        let salt = isCaller ? mine + other : other + mine
        func way(_ name: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: word, salt: salt, info: Data("courier \(name)".utf8), outputByteCount: 32)
        }
        let caller = way("caller"), called = way("called")
        (ours, theirs) = isCaller ? (caller, called) : (called, caller)
    }

    /// Номер записи и есть её неповторимая часть: пропустить, повторить или переставить записи незаметно нельзя.
    private static func number(_ count: UInt64) -> AES.GCM.Nonce {
        try! AES.GCM.Nonce(data: Data(count: 4) + withUnsafeBytes(of: count.bigEndian) { Data($0) })
    }

    /// Записи вида «длина, шифр, подпись».
    mutating func seal(_ data: Data) throws -> Data {
        var out = Data(capacity: data.count + 64), at = data.startIndex
        while at < data.endIndex {
            let end = min(at + Self.most, data.endIndex)
            let box = try AES.GCM.seal(data[at..<end], using: ours, nonce: Self.number(said))
            said += 1
            withUnsafeBytes(of: UInt32(end - at + Self.tagSize).bigEndian) { out.append(contentsOf: $0) }
            out.append(box.ciphertext)
            out.append(box.tag)
            at = end
        }
        return out
    }

    mutating func open(_ record: Data) throws -> Data {
        let box = try AES.GCM.SealedBox(
            nonce: Self.number(heard), ciphertext: record.dropLast(Self.tagSize), tag: record.suffix(Self.tagSize)
        )
        heard += 1
        return try AES.GCM.open(box, using: theirs)
    }
}
