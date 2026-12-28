import WebKit

/// Writes to the log what a sync site's pages ask their server for: method, path and field names.
/// Never a value (bar the bank's `trx`/`state`, which name the action), so the log can be shared
/// to replace the button clicking with direct requests.
final class RequestRecorder: NSObject, WKScriptMessageHandler {
    private let label: String
    private let domain: String
    private var seen: Set<String> = []

    private init(label: String, domain: String) {
        (self.label, self.domain) = (label, domain)
    }

    static func attach(to controller: WKUserContentController, label: String, domain: String) {
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        controller.add(RequestRecorder(label: label, domain: domain), name: "requests")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let host = message.frameInfo.securityOrigin.host
        guard host == domain || host.hasSuffix("." + domain), let line = message.body as? String,
              seen.count < 120, seen.insert(line).inserted else { return }
        AppLog.shared.write("請求 \(label) \(line.prefix(700))")
    }

    static let script = """
    (function(){
      if (window.__smbRecord) return; window.__smbRecord = true;
      function name(s) { return String(s).slice(0, 40).replace(/[0-9]{4,}/g, '9999'); }
      function field(k, v) { return /^(trx|state)$/.test(k) ? k + '=' + name(v) : name(k); }
      function keys(o, depth, prefix, out) {
        if (depth > 2 || !o || typeof o !== 'object') return out;
        if (Array.isArray(o)) return keys(o[0], depth, prefix, out);
        Object.keys(o).slice(0, 30).forEach(function(k){ out.push(prefix + name(k)); keys(o[k], depth + 1, prefix + name(k) + '.', out); });
        return out;
      }
      function body(b) {
        try {
          if (!b) return [];
          if (typeof b === 'string') {
            if (/^\\s*[\\[{]/.test(b)) return keys(JSON.parse(b), 0, '', []);
            if (b.indexOf('=') < 0) return ['(text)'];
            b = new URLSearchParams(b);
          }
          if (b.forEach) { var out = []; b.forEach(function(v, k){ out.push(field(k, v)); }); return out; }
          return ['(other)'];
        } catch (e) { return ['(unreadable)']; }
      }
      function path(u) {
        try {
          var url = new URL(u, location.href), query = [];
          url.searchParams.forEach(function(v, k){ query.push(field(k, v)); });
          var p = url.pathname.split(';')[0].split('/').map(function(s){ return s.length > 32 || /[%=+]/.test(s) ? '…' : name(s).slice(0, 40); }).join('/');
          return p + (query.length ? '?' + query.join('&') : '');
        } catch (e) { return '(url)'; }
      }
      function push(method, u, b, extra) {
        if (/^(data|blob):/i.test(String(u))) return;
        try { window.webkit.messageHandlers.requests.postMessage(
          method + ' ' + path(u) + (b.length ? ' [' + b.join(',') + ']' : '') + (extra || '')); } catch (e) {}
      }
      function answer(text) {
        try { var k = keys(JSON.parse(text), 0, '', []); return k.length ? ' → ' + k.join(',') : ''; } catch (e) { return ''; }
      }
      var f = window.fetch;
      if (f) window.fetch = function(input, init) {
        var u = typeof input === 'string' ? input : input && input.url;
        var method = (init && init.method) || (input && input.method) || 'GET';
        var sent = body(init && init.body), headers = [];
        try { new Headers((init && init.headers) || (input && input.headers) || {}).forEach(function(v, k){ headers.push(name(k)); }); } catch (e) {}
        return f.apply(this, arguments).then(function(r){
          try { r.clone().text().then(function(t){ push(method, u, sent, ' {' + headers.join(',') + '}' + answer(t)); }); } catch (e) {}
          return r;
        });
      };
      var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send, set = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.open = function(m, u){ this.__smb = [m, u, []]; return open.apply(this, arguments); };
      XMLHttpRequest.prototype.setRequestHeader = function(k){ if (this.__smb) this.__smb[2].push(name(k)); return set.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(b){
        var info = this.__smb, sent = body(b);
        if (info) this.addEventListener('load', function(){
          var text = '';
          try { text = this.responseType === 'json' ? JSON.stringify(this.response) : this.responseText; } catch (e) {}
          push(info[0], info[1], sent, ' {' + info[2].join(',') + '}' + answer(text));
        });
        return send.apply(this, arguments);
      };
      function form(el, how) {
        try {
          var out = [];
          Array.prototype.forEach.call(el.elements, function(e){ if (e.name) out.push(field(e.name, e.value)); });
          push(how + ' ' + String(el.getAttribute('method') || 'get').toUpperCase(), el.getAttribute('action') || location.href, out);
        } catch (e) {}
      }
      var submit = HTMLFormElement.prototype.submit;
      HTMLFormElement.prototype.submit = function(){ form(this, 'SUBMIT'); return submit.apply(this, arguments); };
      document.addEventListener('submit', function(e){ form(e.target, 'SUBMIT'); }, true);
      window.addEventListener('load', function(){
        Array.prototype.slice.call(document.forms, 0, 8).forEach(function(el){ form(el, 'FORM'); });
      });
    })();
    """
}
