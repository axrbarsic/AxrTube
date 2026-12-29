import CryptoKit
import Foundation
import Network

/// Разговор слышат только свои: ключ выводится из общего аккаунта и сам по сети не идёт.
struct Secret: Sendable {
    let key: SymmetricKey

    init(_ word: String) {
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(word.utf8)), salt: Data("axrtube".utf8), info: Data("courier 1".utf8), outputByteCount: 32
        )
    }

    /// По этой метке свои узнают друг друга в списке сети, а посторонним она ничего не говорит.
    func tag(_ id: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(id.utf8), using: key).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options(), about = tls.securityProtocolOptions
        let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }, name = Data("axrtube".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(about, secret as __DispatchData, name as __DispatchData)
        sec_protocol_options_set_min_tls_protocol_version(about, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(about, .TLSv12)
        sec_protocol_options_append_tls_ciphersuite(about, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        let all = NWParameters(tls: tls, tcp: tcp)
        // Напрямую между устройствами, если роутер их друг к другу не пускает.
        all.includePeerToPeer = true
        all.serviceClass = .responsiveData
        return all
    }
}
