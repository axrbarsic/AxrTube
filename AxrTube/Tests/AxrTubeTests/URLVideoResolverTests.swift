import Foundation
import Testing
@testable import AxrModels
@testable import AxrNetwork
@testable import AxrStreaming
@testable import AxrYouTube
@testable import AxrTubeCore

@Suite("URLVideoResolver — offline request pipeline")
struct URLVideoResolverPipelineTests {
    private actor Requests {
        private(set) var calls: [String] = []
        private(set) var cancelled = false

        func record(_ request: URLRequest) -> String {
            let key = "\(request.httpMethod ?? "?") \(request.url?.absoluteString ?? "?")"
            calls.append(key)
            return key
        }

        func sawCancellation() { cancelled = true }
    }

    @Test("HEAD redirect to an ordinary article scans the terminal URL")
    func scansTerminalArticle() async {
        let requests = Requests()
        let resolver = URLVideoResolver { request in
            switch await requests.record(request) {
            case "HEAD https://example.org/start":
                return .init(status: 302, location: "/article")
            case "HEAD https://example.org/article":
                return .init(status: 200)
            case "GET https://example.org/article":
                return .init(status: 200, contentType: "Text/HTML; charset=utf-8", body: Data("""
                    <meta property="og:url" content="https://example.org/article">
                    <iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ"></iframe>
                    """.utf8))
            default:
                return nil
            }
        }
        #expect(await resolver.resolve(url: URL(string: "https://example.org/start")!) == "dQw4w9WgXcQ")
        #expect(await requests.calls == [
            "HEAD https://example.org/start",
            "HEAD https://example.org/article",
            "GET https://example.org/article",
        ])
    }

    @Test("A HEAD rejection still permits a bounded GET-only redirect")
    func supportsGetRedirects() async {
        let requests = Requests()
        let resolver = URLVideoResolver { request in
            switch await requests.record(request) {
            case "HEAD https://example.org/start": return .init(status: 405)
            case "GET https://example.org/start":
                return .init(status: 307, location: "https://youtu.be/dQw4w9WgXcQ")
            default: return nil
            }
        }
        #expect(await resolver.resolve(url: URL(string: "https://example.org/start")!) == "dQw4w9WgXcQ")
        #expect(await requests.calls.count == 2)
    }

    @Test("A known YouTube URL does not use the request client")
    func directIsOffline() async {
        let requests = Requests()
        let resolver = URLVideoResolver { request in
            _ = await requests.record(request)
            return nil
        }
        #expect(await resolver.resolve(url: URL(string: "https://youtu.be/dQw4w9WgXcQ")!) == "dQw4w9WgXcQ")
        #expect(await requests.calls.isEmpty)
    }

    @Test("The network path disallows local redirects before sending a request")
    func rejectsLocalRedirect() async {
        let requests = Requests()
        let resolver = URLVideoResolver { request in
            _ = await requests.record(request)
            return .init(status: 302, location: "http://printer.local/status")
        }
        #expect(await resolver.resolve(url: URL(string: "https://example.org/start")!) == nil)
        #expect(await requests.calls == ["HEAD https://example.org/start"])
    }

    @Test("One overall deadline cancels stopped requests")
    func sharedDeadline() async {
        let requests = Requests()
        let resolver = URLVideoResolver(timeout: .milliseconds(10)) { _ in
            do {
                try await Task.sleep(for: .seconds(8))
            } catch {
                await requests.sawCancellation()
                throw error
            }
            return nil
        }
        #expect(await resolver.resolve(url: URL(string: "https://example.org/start")!) == nil)
        #expect(await requests.cancelled)
    }

    @Test("The HTML scan ignores content beyond its size budget")
    func capsBodyScan() async {
        let resolver = URLVideoResolver { request in
            if request.httpMethod == "HEAD" { return .init(status: 200) }
            let blank = Data(repeating: 32, count: URLVideoResolver.maxBodyBytes)
            let link = Data(#"<a href="https://youtu.be/dQw4w9WgXcQ">watch</a>"#.utf8)
            return .init(status: 200, contentType: "text/html", body: blank + link)
        }
        #expect(await resolver.resolve(url: URL(string: "https://example.org/start")!) == nil)
    }
}
