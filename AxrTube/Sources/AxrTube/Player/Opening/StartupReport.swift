import Foundation

/// Как открывался ролик: для журнала и статистики.
struct StartupReport {
    let began = Date.now
    /// Когда плеер был готов играть и когда поднялось качество.
    var ready: Duration?
    var fullQuality: Duration?
    var source = ""
    var prepared = ""
    var address: URL?

    var elapsed: Duration { .milliseconds(Int(Date.now.timeIntervalSince(began) * 1000)) }
}
