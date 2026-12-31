import WebKit

/// Переходы. Раздача дальше экрана не уходит, чужие приложения и окна сайт не открывает.
extension WebWindow: WKNavigationDelegate {
    /// Ссылка на раздачу: странице открывать её незачем.
    private func isOurs(_ url: URL) -> Bool {
        guard WebRules.isMagnet(url) else { return false }
        say("torrent", url.absoluteString)
        return true
    }

    public func webView(_ page: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if isOurs(url) || !WebRules.isPage(url) { return .cancel }
        guard action.shouldPerformDownload else {
            let isMain = action.targetFrame?.isMainFrame ?? false
            // Страница уводит на рекламу сама или прячет её под нажатием.
            if isMain, [.other, .linkActivated].contains(action.navigationType), action.sourceFrame.isMainFrame, WebShield.shared.isTrap(url, page: page.url) {
                say("popup", nil)
                return .cancel
            }
            if action.targetFrame != nil { shield.meet(url, isMain: isMain, page: page.url) }
            return .allow
        }
        return mayTake(url: url, name: nil, type: nil) ? .download : .cancel
    }

    public func webView(_ page: WKWebView, decidePolicyFor answer: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let response = answer.response, words = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let type = response.mimeType ?? ""
        let isFile = words?.lowercased().hasPrefix("attachment") == true || type.contains("bittorrent") || !answer.canShowMIMEType
        guard isFile else { return .allow }
        guard answer.isForMainFrame || type.contains("bittorrent") || words != nil else { return .cancel }
        return mayTake(url: response.url, name: words, type: type) ? .download : .cancel
    }

    private func mayTake(url: URL?, name: String?, type: String?) -> Bool {
        if WebRules.mayBeTorrent(url: url, name: name, type: type) { return true }
        say("note", "Браузер открывает только раздачи: другие файлы он не качает")
        return false
    }

    public func webView(_ page: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { take(download) }
    public func webView(_ page: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { take(download) }

    private func take(_ download: WKDownload) {
        gift.take(download)
        say("finished", nil)
    }

    public func webView(_ page: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { say("started", nil) }

    public func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
        tell()
        say("finished", nil)
    }

    public func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { failed(error) }
    public func webView(_ page: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { failed(error) }

    private func failed(_ error: any Error) {
        if let words = WebRules.trouble(error) { say("trouble", words) } else { say("finished", nil) }
    }

    /// Страница съела всю память: экран откроет её заново.
    public func webViewWebContentProcessDidTerminate(_ page: WKWebView) { gone() }
}

extension WebWindow: WKUIDelegate {
    /// Нажатая ссылка открывается здесь же. Окно, которое сайт подсунул вместо неё, не открывается: обычно это реклама.
    public func webView(_ page: WKWebView, createWebViewWith about: WKWebViewConfiguration, for action: WKNavigationAction,
                        windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url, !url.absoluteString.isEmpty, !isOurs(url), WebRules.isPage(url) else { return nil }
        let isLink = action.navigationType == .linkActivated && !WebShield.shared.isTrap(url, page: page.url)
        if isLink || WebRules.isSameSite(url, page.url) {
            page.load(action.request)
        } else {
            say("popup", nil)
        }
        return nil
    }

    #if os(iOS)
    public func webView(_ page: WKWebView, runJavaScriptAlertPanelWithMessage words: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(words, hasChoice: false)
    }

    public func webView(_ page: WKWebView, runJavaScriptConfirmPanelWithMessage words: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(words, hasChoice: true)
    }

    private func ask(_ words: String, hasChoice: Bool) async -> Bool {
        guard var top = page.window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        guard !(top is UIAlertController) else { return false }
        return await withCheckedContinuation { answer in
            let card = UIAlertController(title: page.url?.host(), message: words, preferredStyle: .alert)
            if hasChoice { card.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in answer.resume(returning: false) }) }
            card.addAction(UIAlertAction(title: "ОК", style: .default) { _ in answer.resume(returning: true) })
            top.present(card, animated: true)
        }
    }
    #endif
}
