import WebKit

/// Sends a sync site's own query from inside its signed-in page and reads the answer, without
/// moving the page. Headers and field values are taken from what the page itself would send, and
/// are never stored or logged.
enum DirectRequest {
    /// Runs `body` as an async function in the page; an empty result when it could not run.
    @MainActor
    static func call(_ view: WKWebView, _ body: String, _ arguments: [String: Any]) async -> [String: Any] {
        await withCheckedContinuation { done in
            view.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
                done.resume(returning: (try? result.get()) as? [String: Any] ?? [:])
            }
        }
    }

    /// Cell texts of a table, merged cells repeated so that columns line up.
    static let grid = #"""
    function smbGrid(table) {
      var grid = Array.from(table.rows).map(function(){ return []; });
      Array.from(table.rows).forEach(function(row, y) {
        var x = 0;
        Array.from(row.cells).forEach(function(cell) {
          while (grid[y][x] !== undefined) x++;
          var text;
          if (cell.getClientRects().length) text = (cell.innerText || '').trim();
          else {
            // Not laid out: innerText would run the lines of a cell together.
            var copy = cell.cloneNode(true);
            copy.querySelectorAll('br').forEach(function(br){ br.replaceWith(' '); });
            text = (copy.textContent || '').trim();
          }
          for (var dy = 0; dy < (cell.rowSpan || 1) && y + dy < grid.length; dy++)
            for (var dx = 0; dx < (cell.colSpan || 1); dx++) grid[y + dy][x + dx] = text;
          x += cell.colSpan || 1;
        });
      });
      return grid.map(function(r){ return Array.from(r, function(c){ return c || ''; }); });
    }
    """#

    /// The bank's pages are plain forms. `smbSend` runs the page's submit handler, takes the form
    /// it would have sent and sends it in the background. `{state: 'answer'}` carries the result's
    /// tables; `{state: 'submitted'}` means the page was submitted the ordinary way instead, with
    /// `why` when the background request failed.
    static let bank = grid + "\n" + #"""
    function smbPress(win, link) {
      var href = link.getAttribute('href') || '';
      // A javascript: link clicked from here would run later, after the capture has ended.
      if (/^javascript:/i.test(href)) { try { win.eval(decodeURIComponent(href.slice(11))); return; } catch (e) {} }
      link.click();
    }
    async function smbSend(docs, trigger) {
      var form = null, undo = [];
      docs.forEach(function(d) {
        var doc = d[0], proto = d[1].HTMLFormElement.prototype, own = proto.submit;
        var stop = function(e) { if (e.defaultPrevented) return; e.preventDefault(); form = form || e.target; };
        proto.submit = function() { form = form || this; };
        doc.addEventListener('submit', stop);
        undo.push(function() { proto.submit = own; doc.removeEventListener('submit', stop); });
      });
      try { trigger(); } catch (e) { return {state: 'failed', why: 'trigger ' + (e && e.name)}; } finally { undo.forEach(function(u) { u(); }); }
      if (!form) return {state: 'submitted'};
      var doc = form.ownerDocument, win = doc.defaultView, frame = null;
      function ordinary(why) {
        win.HTMLFormElement.prototype.submit.call(form);
        return {state: 'submitted', why: why};
      }
      try {
        var url = new URL(form.getAttribute('action') || win.location.href, win.location.href);
        if (url.protocol !== 'https:' || !/(^|\.)hncb\.com\.tw$/.test(url.hostname)) return ordinary('address');
        var data = new win.URLSearchParams(new win.FormData(form)), plain = true;
        // The page may post in Big5, which cannot be written from here.
        data.forEach(function(v) { if (/[^\x00-\x7f]/.test(v)) plain = false; });
        if (!plain) return ordinary('encoding');
        var stopper = new AbortController(), timer = setTimeout(function() { stopper.abort(); }, 25000);
        var options = {method: 'GET', credentials: 'include', signal: stopper.signal};
        if (String(form.getAttribute('method')).toLowerCase() === 'post') {
          options.method = 'POST';
          options.headers = {'Content-Type': 'application/x-www-form-urlencoded'};
          options.body = data.toString();
        } else url.search = data.toString();
        var reply = await win.fetch(url.href, options);
        if (!reply.ok) return ordinary('http ' + reply.status);
        var bytes = await reply.arrayBuffer();
        clearTimeout(timer);
        var head = new TextDecoder('latin1').decode(bytes.slice(0, 2000));
        var charset = (/charset=["']?([\w-]+)/i.exec(reply.headers.get('content-type') || '') || /charset=["']?([\w-]+)/i.exec(head) || [])[1];
        var html;
        if (charset) html = new TextDecoder(charset).decode(bytes);
        else { try { html = new TextDecoder('utf-8', {fatal: true}).decode(bytes); } catch (e) { html = new TextDecoder('big5').decode(bytes); } }
        // Laid out off screen, with scripts off, so the text reads as it would on the page.
        frame = doc.createElement('iframe');
        frame.setAttribute('sandbox', 'allow-same-origin');
        frame.style.cssText = 'position:fixed;left:-10000px;top:0;width:1000px;height:1000px';
        await new Promise(function(done) {
          frame.onload = done; setTimeout(done, 8000);
          frame.srcdoc = html; doc.body.appendChild(frame);
        });
        var answer = frame.contentDocument;
        if (answer.querySelector('#USERIDTEXT, input[name="USERIDTEXT"]')) return ordinary('login');
        // "Host busy, try again later": asking again is left to the caller.
        if (/主機忙/.test(answer.body.innerText.split(/[^一-龥]+/).join(''))) return {state: 'busy'};
        var tables = Array.from(answer.querySelectorAll('table')).map(smbGrid);
        var empty = (answer.body.innerText.match(/.+/g) || []).some(function(l){ var t = l.split(/[^一-龥]+/).join(''); return t.length <= 20 && /查無.{0,8}(資料|紀錄|記錄|明細|交易)|沒有(符合.{0,6}|任何|相關)?(資料|紀錄|記錄|交易|明細)/.test(t) && !/(若|如|倘)(果|有|您)?(查無|沒有)/.test(t); });
        if (!tables.length && !empty) return ordinary('no table');
        return {state: 'answer', tables: tables, empty: empty};
      } catch (e) {
        return ordinary(String(e && e.name));
      } finally {
        if (frame) frame.remove();
      }
    }
    """#

    /// Added to the invoice platform's pages: keeps the headers and body of the page's last invoice
    /// search, so that the other months can be asked for the same way. Memory only.
    static let invoiceCapture = #"""
    (function(){
      function keep(url, headers, body) {
        if (String(url).indexOf('/btc/cloud/api/btc502w/getSearchCarrierInvoiceListJWT') >= 0 && typeof body === 'string')
          window.__smbApi = {headers: headers, body: body};
      }
      var f = window.fetch;
      if (f) window.fetch = function(input, init) {
        try {
          var headers = {};
          new Headers((init && init.headers) || (input && input.headers) || {}).forEach(function(v, k){ headers[k] = v; });
          keep(typeof input === 'string' ? input : input.url, headers, init && init.body);
        } catch (e) {}
        return f.apply(this, arguments);
      };
      var open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send, set = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.open = function(m, u){ this.__smb = {url: u, headers: {}}; return open.apply(this, arguments); };
      XMLHttpRequest.prototype.setRequestHeader = function(k, v){ if (this.__smb) this.__smb.headers[k] = v; return set.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(b){ if (this.__smb) keep(this.__smb.url, this.__smb.headers, b); return send.apply(this, arguments); };
    })();
    """#

    /// Function body; `ranges` is `[[first day, last day]]` as yyyy-MM-dd. Returns `pages`, the
    /// text of every answer, or `why` not.
    static let invoiceQuery = #"""
    var api = window.__smbApi;
    if (!api) return {why: 'no request'};
    // A day written the way the page wrote the one it asked for.
    function like(sample, day) {
      var y = +day.slice(0, 4), m = day.slice(5, 7), d = day.slice(8, 10);
      var roc = String(y - 1911).padStart(3, '0');
      function clock(t) {
        var at = new Date(t);
        return new Date(y, +m - 1, +d, at.getHours(), at.getMinutes(), at.getSeconds(), at.getMilliseconds());
      }
      if (typeof sample === 'number') return clock(sample).getTime();
      if (typeof sample !== 'string') return null;
      if (/^\d{4}-\d\d-\d\dT.*Z$/.test(sample)) {
        // 00:00Z or 23:59Z is a plain date; other hours are local time written as UTC.
        return /T(00:00|23:59)/.test(sample) ? day + sample.slice(10) : clock(sample).toISOString();
      }
      if (/^\d{4}-\d\d-\d\d($|T| )/.test(sample)) return day + sample.slice(10);
      if (/^\d{4}\/\d\d\/\d\d/.test(sample)) return y + '/' + m + '/' + d + sample.slice(10);
      if (/^\d{8}$/.test(sample)) return y + m + d;
      if (/^\d{3}\/\d\d\/\d\d$/.test(sample)) return roc + '/' + m + '/' + d;
      if (/^\d{7}$/.test(sample)) return roc + m + d;
      return null;
    }
    function post(path, body) {
      var stopper = new AbortController();
      setTimeout(function(){ stopper.abort(); }, 25000);
      return fetch('/btc/cloud/api/btc502w/' + path,
                   {method: 'POST', headers: api.headers, credentials: 'include', body: body, signal: stopper.signal});
    }
    var pages = [];
    try {
      for (var i = 0; i < ranges.length; i++) {
        var query = JSON.parse(api.body);
        query.searchStartDate = like(query.searchStartDate, ranges[i][0]);
        query.searchEndDate = like(query.searchEndDate, ranges[i][1]);
        if (query.searchStartDate === null || query.searchEndDate === null) return {why: 'date format'};
        var first = await post('getSearchCarrierInvoiceListJWT', JSON.stringify(query));
        if (!first.ok) return {why: 'token ' + first.status};
        var token = (await first.text()).trim();
        if (token.charAt(0) === '"') token = JSON.parse(token);
        if (!token || token.charAt(0) === '{') return {why: 'token format'};
        var seen = {}, repeats = 0, total = 0, pageCount = 0;
        for (var page = 0; page < 60; page++) {
          var reply = await post('searchCarrierInvoice?page=' + page + '&size=100', JSON.stringify({token: token}));
          if (!reply.ok) return {why: 'search ' + reply.status};
          var text = await reply.text(), answer = JSON.parse(text);
          if (!Array.isArray(answer.content)) return {why: 'search format'};
          var fresh = answer.content.filter(function(c){ return !seen[c.invoiceNumber]; });
          fresh.forEach(function(c){ seen[c.invoiceNumber] = true; });
          if (fresh.length) pages.push(text);
          repeats = fresh.length ? 0 : repeats + 1;
          total = answer.totalElements || total;
          pageCount = answer.totalPages || pageCount;
          if (!answer.content.length || repeats > 1 || page + 1 >= (answer.totalPages || 1)) break;
        }
        if (total && Object.keys(seen).length < total) {
          // Pages that count from one have their last page here.
          var extra = await post('searchCarrierInvoice?page=' + pageCount + '&size=100', JSON.stringify({token: token}));
          var rest = await extra.text();
          (JSON.parse(rest).content || []).forEach(function(c){ seen[c.invoiceNumber] = true; });
          pages.push(rest);
          if (Object.keys(seen).length < total) return {why: 'count'};
        }
      }
    } catch (e) { return {why: String(e && e.name)}; }
    return {pages: pages};
    """#
}
