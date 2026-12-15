
// Calivix 2.0.30: depois de girar o iPhone (de deitado para em pé), o WKWebView às vezes fica com as margens seguras
// da posição anterior (partes do app e do player embaixo do relógio ou fora da tela) ou com a página ampliada ou
// deslocada. O app mede as margens de verdade, passa para a página (--topo, --baixo/--base, --esq, --dir) e desfaz o zoom.
// (preparar-ios.sh junta este arquivo ao AppDelegate.swift gerado pelo Capacitor)
extension AppDelegate {
    @objc func calivixGirou() {
        for atraso in [0.2, 0.6, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + atraso) { AppDelegate.calivixMargens() }
        }
    }
    static func calivixMargens() {
        for cena in UIApplication.shared.connectedScenes {
            guard let ws = cena as? UIWindowScene else { continue }
            for w in ws.windows {
                guard let vc = w.rootViewController as? CAPBridgeViewController, let web = vc.webView else { continue }
                let sv = web.scrollView
                if abs(sv.zoomScale - 1) > 0.001 { sv.setZoomScale(1, animated: false) }
                let x0 = -sv.adjustedContentInset.left
                if sv.contentSize.width <= sv.bounds.width + 1 && sv.contentOffset.x != x0 {
                    sv.contentOffset = CGPoint(x: x0, y: sv.contentOffset.y)
                }
                let m = w.safeAreaInsets
                let vars = [("--topo", m.top), ("--baixo", m.bottom), ("--base", m.bottom), ("--esq", m.left), ("--dir", m.right)]
                let js = "(function(s){" + vars.map { "s.setProperty('\($0.0)','\($0.1)px');" }.joined()
                    + "if(window.scrollX)window.scrollTo(0,window.scrollY);window.dispatchEvent(new Event('resize'))})(document.documentElement.style)"
                web.evaluateJavaScript(js, completionHandler: nil)
            }
        }
    }
}
