import Foundation
import Testing

@Suite("Stream cache fixture isolation")
struct StreamTestOriginIsolationTests {
    @Test func samePathInTwoOriginsHasIndependentContentsAndConnectivity() async throws {
        let a = StreamTestOrigin(), b = StreamTestOrigin()
        defer { a.close(); b.close() }
        let first = try #require(URL(string: a.cdn + "/sq/0.ts"))
        let second = try #require(URL(string: b.cdn + "/sq/0.ts"))
        let payloadA = Data([1]), payloadB = Data([2])
        a.serve([first.absoluteString: payloadA])
        b.serve([second.absoluteString: payloadB])

        let sessionA = URLSession(configuration: a.configuration)
        let sessionB = URLSession(configuration: b.configuration)
        defer { sessionA.invalidateAndCancel(); sessionB.invalidateAndCancel() }
        async let readA = sessionA.data(from: first)
        async let readB = sessionB.data(from: second)
        let (responseA, responseB) = try await (readA, readB)
        #expect(responseA.0 == payloadA)
        #expect(responseB.0 == payloadB)

        a.goOffline()
        do {
            _ = try await sessionA.data(from: first)
            Issue.record("Offline fixture served a response")
        } catch let error as URLError {
            #expect(error.code == .notConnectedToInternet)
        }
        let stillOnline = try await sessionB.data(from: second)
        #expect(stillOnline.0 == payloadB)
    }
}
