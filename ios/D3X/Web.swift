import UIKit
import WebKit

/// A real web page inside a VR window. It lives behind the VR picture, and its image is copied onto the window.
/// iPhones often leave playing video out of such copies, so when that happens the video's frames are fetched from the page itself and laid under the page's buttons.
final class Web: NSObject, WKNavigationDelegate, WKUIDelegate {
    let view: WKWebView
    let area: CGRect; let zoom: CGFloat = 1.5
    unowned let panel: Panel
    private(set) var desktop: Bool
    var changed: (() -> Void)?, wantsKeys: (() -> Void)?, note: ((String) -> Void)?
    var fast = true
    var url: String { view.url?.absoluteString ?? "" }
    private var page: UIImage?, busy = false, last = 0.0
    private var film: UIImage?, filmAt = CGRect.zero, filmBusy = false, filmLast = 0.0, under = false, checked = 0.0, dark = 0, told = false
    private(set) var shots = 0, films = 0, shotTime = 0.0, seen = "no video"

    static func config(_ desktop: Bool) -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default(); c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []
        c.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        c.defaultWebpagePreferences.preferredContentMode = desktop ? .desktop : .mobile
        return c
    }
    init(_ panel: Panel, _ area: CGRect, _ address: String, desktop: Bool, host: UIView) {
        self.panel = panel; self.area = area; self.desktop = desktop
        let c = Web.config(desktop); c.userContentController.addUserScript(WKUserScript(source: Web.quiet, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: area.width / 1.5, height: area.height / 1.5), configuration: c)
        super.init()
        view.navigationDelegate = self; view.uiDelegate = self; view.scrollView.contentInsetAdjustmentBehavior = .never; view.isUserInteractionEnabled = false
        view.overrideUserInterfaceStyle = Cfg.it.light ? .light : .dark
        host.addSubview(view); go(address)
    }
    func go(_ s: String) { if let u = URL(string: s) { view.load(URLRequest(url: u)) } }
    func open(_ typed: String) {
        let q = typed.trimmingCharacters(in: .whitespaces); if q.isEmpty { return }
        if q.hasPrefix("http://") || q.hasPrefix("https://") { go(q) }
        else if q.range(of: "^\\S+\\.[a-zA-Z]{2,}(/\\S*)?$", options: .regularExpression) != nil { go("https://" + q) }
        else { go("https://duckduckgo.com/?q=" + (q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) }
    }
    func flip() { desktop.toggle(); view.configuration.defaultWebpagePreferences.preferredContentMode = desktop ? .desktop : .mobile; view.reload() }
    func close() { view.stopLoading(); view.loadHTMLString("", baseURL: nil); let v = view; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { v.removeFromSuperview() } }

    // ---- what the page allows
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, preferences p: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        p.preferredContentMode = desktop ? .desktop : .mobile
        let s = a.request.url?.scheme ?? ""
        decisionHandler(["http", "https", "about", "blob", "data"].contains(s) ? .allow : .cancel, p)        // stay in VR: ignore links that open other apps
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? { if a.targetFrame == nil { w.load(a.request) }; return nil }
    /// iOS ended the process behind this page, usually to win back memory. Load it again, but not over and over.
    private var ended: [Double] = []
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { let now = CACurrentMediaTime(); ended = ended.filter { now - $0 < 60 } + [now]; if ended.count > 3 { note?("This page keeps closing. The phone may be out of memory."); return }; note?("The page was closed by the phone and is loading again"); w.reload() }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { changed?() }
    func webView(_ w: WKWebView, didCommit n: WKNavigation!) { film = nil; under = false; dark = 0; changed?() }

    // ---- copying the page
    func pump(_ now: Double) {
        if !busy && now - last > (fast ? 0.03 : 0.25) {
            busy = true; last = now
            let c = WKSnapshotConfiguration(); c.snapshotWidth = NSNumber(value: Double(area.width / UIScreen.main.scale)); c.afterScreenUpdates = false
            view.takeSnapshot(with: c) { [weak self] i, _ in
                guard let self = self else { return }
                self.busy = false; self.shots += 1; self.shotTime += CACurrentMediaTime() - now
                guard let i = i, !self.panel.dead else { return }
                self.page = i; self.show(self.area)
            }
        }
        if !filmBusy && now - filmLast > (under ? 0.036 : 0.8) { filmBusy = true; filmLast = now
            view.evaluateJavaScript(Web.pull) { [weak self] r, _ in self?.filmBusy = false; self?.took(r as? [Any], now) } }
    }
    private func took(_ r: [Any]?, _ now: Double) {
        guard let r = r, r.count == 6, let n = r.prefix(5).map({ ($0 as? NSNumber)?.doubleValue ?? 0 }) as [Double]?, let s = r[5] as? String else { if film != nil { film = nil; under = false }; seen = "no video"; return }
        filmAt = CGRect(x: area.minX + CGFloat(n[0]) * area.width, y: area.minY + CGFloat(n[1]) * area.height, width: CGFloat(n[2]) * area.width, height: CGFloat(n[3]) * area.height)
        if s == "blocked" {         // the page may not hand over frames, but the picture often arrives with the page anyway. Only speak up if it stays black while playing.
            film = nil; under = false; guard let p = page?.cgImage, n[4] == 0 else { return }
            let k = CGFloat(p.width) / area.width, box = filmAt.intersection(area).offsetBy(dx: -area.minX, dy: -area.minY)
            dark = Web.light(p.cropping(to: CGRect(x: box.minX * k, y: box.minY * k, width: box.width * k, height: box.height * k))) < 0.03 ? dark + 1 : 0
            seen = dark > 0 ? "video not shown by the site" : "video arrives with the page"; if dark > 8 && !told { told = true; note?("This site does not let its video be shown here. You may only hear it.") }; return
        }
        guard let c = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: c)...])), let i = UIImage(data: d) else { return }
        films += 1; film = i
        if now - checked > 1.5, let p = page?.cgImage { checked = now
            let k = CGFloat(p.width) / area.width, box = filmAt.intersection(area).offsetBy(dx: -area.minX, dy: -area.minY)
            let there = Web.light(p.cropping(to: CGRect(x: box.minX * k, y: box.minY * k, width: box.width * k, height: box.height * k))), real = Web.light(i.cgImage)
            if real > 0.06 { under = there < real * 0.35 }
            seen = under ? "video fetched frame by frame" : "video arrives with the page"
        }
        if under { show(filmAt.intersection(area).integral) }
    }
    private static func light(_ i: CGImage?) -> Double {
        guard let i = i, let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return 1 }
        c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: 8, height: 8)); let d = c.data!.assumingMemoryBound(to: UInt8.self); return (0..<64).reduce(0.0) { $0 + Double(d[$1]) } / 64 / 255
    }
    private func show(_ r: CGRect) { if r.isEmpty || r.isNull { return }; UIGraphicsPushContext(panel.ctx); panel.ctx.saveGState(); panel.ctx.clip(to: r); paint(panel.ctx); panel.corners(); panel.ctx.restoreGState(); UIGraphicsPopContext(); panel.send(r) }
    func paint(_ c: CGContext) {
        guard let p = page else { UIColor(white: 0.07, alpha: 1).setFill(); UIRectFill(area); return }
        c.interpolationQuality = .low
        p.draw(in: area, blendMode: .copy, alpha: 1)
        if under, let f = film { c.saveGState(); c.clip(to: filmAt.intersection(area)); f.draw(in: filmAt, blendMode: .copy, alpha: 1); p.draw(in: area, blendMode: .lighten, alpha: 1); c.restoreGState() }
    }

    // ---- touching the page
    private var from = CGPoint.zero, at = CGPoint.zero, moved = false, owed = CGPoint.zero, sending = false
    private func css(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - area.minX) / zoom, y: (y - area.minY) / zoom) }
    func down(_ x: CGFloat, _ y: CGFloat) { from = css(x, y); at = from; moved = false }
    func move(_ x: CGFloat, _ y: CGFloat) { let p = css(x, y); if !moved && hypot(p.x - from.x, p.y - from.y) > 9 { moved = true }; if moved { owed.x += at.x - p.x; owed.y += at.y - p.y; scroll() }; at = p }
    private func scroll() { if sending || (abs(owed.x) < 1 && abs(owed.y) < 1) { return }; sending = true; let o = owed; owed = .zero
        view.evaluateJavaScript("(\(Web.wheel))(\(from.x),\(from.y),\(o.x),\(o.y))") { [weak self] _, _ in self?.sending = false; self?.scroll() } }
    /// Turns the page like a mouse wheel at this spot. Above 0: towards the top.
    func wheel(_ x: CGFloat, _ y: CGFloat, _ px: CGFloat) { from = css(x, y); owed.y -= px / zoom; scroll() }
    func up(_ x: CGFloat, _ y: CGFloat, cancel: Bool) { if cancel || moved { return }
        view.evaluateJavaScript("(\(Web.tap))(\(from.x),\(from.y))") { [weak self] r, _ in if (r as? NSNumber)?.intValue == 1 { self?.wantsKeys?() } } }
    func type(_ s: String) {
        let j: String
        switch s {
        case "\u{8}": j = "(\(Web.erase))()"
        case "\n": j = "(\(Web.enter))()"
        default: let q = String(data: (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8), encoding: .utf8)!; j = "(\(Web.insert))(\(q)[0])"
        }
        view.evaluateJavaScript(j, completionHandler: nil)
    }

    /// Keeps the iPhone's own keyboard away: typing happens on the VR keyboard.
    private static let quiet = """
    (()=>{const n=e=>{try{if(e&&e.setAttribute&&(e.isContentEditable||/^(INPUT|TEXTAREA)$/.test(e.tagName))&&e.getAttribute('inputmode')!='none')e.setAttribute('inputmode','none')}catch(_){}};
    const f=HTMLElement.prototype.focus;HTMLElement.prototype.focus=function(o){n(this);return f.call(this,o)};
    document.addEventListener('focusin',e=>n(e.composedPath()[0]),true);
    new MutationObserver(l=>{for(const m of l)for(const a of m.addedNodes){if(a.nodeType==1){n(a);if(a.querySelectorAll)a.querySelectorAll('input,textarea,[contenteditable]').forEach(n)}}}).observe(document,{childList:true,subtree:true})})()
    """
    private static let pull = """
    (()=>{let b=null,m=0,q=null;for(const v of document.querySelectorAll('video')){const r=v.getBoundingClientRect(),s=Math.max(0,Math.min(innerWidth,r.right)-Math.max(0,r.left))*Math.max(0,Math.min(innerHeight,r.bottom)-Math.max(0,r.top));if(s>m&&v.readyState>=2&&v.videoWidth){m=s;b=v;q=r}}
    if(!b||m<4000)return null;const c=window.__d3x||(window.__d3x=document.createElement('canvas')),k=Math.min(1,720/Math.max(b.videoWidth,b.videoHeight));c.width=b.videoWidth*k|0;c.height=b.videoHeight*k|0;
    const f=getComputedStyle(b).objectFit;let w=q.width,h=q.height,z=(f=='cover'?Math.max:Math.min)(w/b.videoWidth,h/b.videoHeight);if(f!='fill'){w=b.videoWidth*z;h=b.videoHeight*z}
    const x=q.left+(q.width-w)/2,y=q.top+(q.height-h)/2;let d='blocked';try{c.getContext('2d').drawImage(b,0,0,c.width,c.height);d=c.toDataURL('image/jpeg',.62)}catch(e){}
    return [x/innerWidth,y/innerHeight,w/innerWidth,h/innerHeight,b.paused?1:0,d]})()
    """
    private static let tap = """
    function(x,y){let e=document.elementFromPoint(x,y);while(e&&e.shadowRoot){const i=e.shadowRoot.elementFromPoint(x,y);if(!i||i===e)break;e=i}if(!e)return 0;
    const o={bubbles:true,cancelable:true,composed:true,clientX:x,clientY:y,view:window,button:0},p={...o,pointerId:1,isPrimary:true,pointerType:'mouse'};
    for(const n of['pointerover','pointermove','pointerdown'])e.dispatchEvent(new PointerEvent(n,{...p,buttons:n=='pointerdown'?1:0}));e.dispatchEvent(new MouseEvent('mousedown',{...o,buttons:1}));
    const f=e.closest('input,textarea,select,[contenteditable],[tabindex],button,a');if(f)f.focus({preventScroll:true});else if(document.activeElement&&document.activeElement.blur)document.activeElement.blur();
    e.dispatchEvent(new PointerEvent('pointerup',p));e.dispatchEvent(new MouseEvent('mouseup',o));e.dispatchEvent(new MouseEvent('click',{...o,detail:1}));
    const a=document.activeElement;return a&&(a.isContentEditable||a.tagName=='TEXTAREA'||a.tagName=='INPUT'&&!/^(button|submit|checkbox|radio|range|file)$/.test(a.type))?1:0}
    """
    private static let wheel = """
    function(x,y,dx,dy){let e=document.elementFromPoint(x,y);if(e)e.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,composed:true,clientX:x,clientY:y,deltaX:dx,deltaY:dy}));
    for(;e&&e!==document.body&&e!==document.documentElement;e=e.parentElement||(e.getRootNode().host||null)){const s=getComputedStyle(e);if(Math.abs(dy)>=Math.abs(dx)?/auto|scroll/.test(s.overflowY)&&e.scrollHeight>e.clientHeight+1:/auto|scroll/.test(s.overflowX)&&e.scrollWidth>e.clientWidth+1){e.scrollBy({left:dx,top:dy,behavior:'instant'});return}}
    window.scrollBy({left:dx,top:dy,behavior:'instant'})}
    """
    private static let set = "const put=(e,v,p,t,d)=>{const P=e.tagName=='TEXTAREA'?HTMLTextAreaElement:HTMLInputElement;Object.getOwnPropertyDescriptor(P.prototype,'value').set.call(e,v);try{e.setSelectionRange(p,p)}catch(_){}e.dispatchEvent(new InputEvent('input',{bubbles:true,inputType:t,data:d}))},field=e=>e&&(e.tagName=='TEXTAREA'||e.tagName=='INPUT');"
    private static let insert = "function(s){\(set)const e=document.activeElement;if(!e)return;if(!field(e)){document.execCommand('insertText',false,s);return}const v=e.value;document.execCommand('insertText',false,s);if(e.value===v){let a=v.length,b=a;try{a=e.selectionStart??a;b=e.selectionEnd??b}catch(_){}put(e,v.slice(0,a)+s+v.slice(b),a+s.length,'insertText',s)}}"
    private static let erase = "function(){\(set)const e=document.activeElement;if(!e)return;if(!field(e)){document.execCommand('delete');return}const v=e.value;document.execCommand('delete');if(e.value===v&&v){let a=v.length,b=a;try{a=e.selectionStart??a;b=e.selectionEnd??b}catch(_){}if(a==b)a=Math.max(0,a-1);put(e,v.slice(0,a)+v.slice(b),a,'deleteContentBackward',null)}}"
    private static let enter = "function(){const e=document.activeElement;if(!e)return;const o={key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true};const go=e.dispatchEvent(new KeyboardEvent('keydown',o));e.dispatchEvent(new KeyboardEvent('keyup',o));if(go){if(e.form&&e.tagName=='INPUT')e.form.requestSubmit?e.form.requestSubmit():e.form.submit();else if(e.tagName=='TEXTAREA')document.execCommand('insertText',false,'\\n')}}"
}
