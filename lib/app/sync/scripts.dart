/// Page scripts, taken over from the SwiftUI app unchanged except for how answers are returned.
library;

const gridScript = r'''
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
}''';

/// [gridScript] comes along: the answer's tables are read with it.
const bankSendScript =
    '$gridScript\n'
    r'''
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
    if (/主機忙/.test(answer.body.innerText)) return {state: 'busy'};
    var tables = Array.from(answer.querySelectorAll('table')).map(smbGrid);
    var empty = /查無資料|沒有資料/.test(answer.body.innerText);
    if (!tables.length && !empty) return ordinary('no table');
    return {state: 'answer', tables: tables, empty: empty};
  } catch (e) {
    return ordinary(String(e && e.name));
  } finally {
    if (frame) frame.remove();
  }
}''';

const invoiceCaptureScript = r'''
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
})();''';

const invoiceQueryScript = r'''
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
return {pages: pages};''';

const nothingFoundScript = r'''
(function visit(win) {
  try {
    var body = win.document.body;
    if (body && !body.hasAttribute('data-smb-old') && /查無資料|沒有資料/.test(body.innerText)) return true;
    for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
  } catch (e) {}
  return false;
})(window);''';

const bankFillScript = r'''
(function(f){
  function set(q, v) { var el = document.querySelector(q); if (!el) return;
    el.value = v; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
  set('#USERIDTEXT, input[name="USERIDTEXT"]', f[0]);
  if (typeof window.syncHiddenUSERID === 'function') window.syncHiddenUSERID();
  set('#USERID, input[name="USERID"]', f[0]);
  set('#NICKNAME, input[name="NICKNAME"]', f[1]);
  set('#password, input[name="PASSWORD"]', f[2]);
  return true;
})''';

const cardScript = r'''
(async function(range, open, direct, reload){
  var docs = [];
  (function visit(win) { try { docs.push([win.document, win]); for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]); } catch (e) {} })(window);
  if (docs.some(function(d){ return d[0].querySelector('#USERIDTEXT, input[name="USERIDTEXT"]'); })) return {state: 'login'};
  var inquiry = '/netbank/servlet/TrxDispatcher?trx=com.lb.wibc.trx.CrdDetailInq&state=prompt';
  function stale(doc) { return doc.body && doc.body.hasAttribute('data-smb-stale'); }
  if (reload) {
    // The pages on screen are marked, so that a slow load is not mistaken for the fresh page.
    docs.forEach(function(d){ if (d[0].body) d[0].body.setAttribute('data-smb-stale', '1'); });
    var again = null;
    docs.forEach(function(d){ again = again || d[0].querySelector('a[href*="CrdDetailInq"]'); });
    if (window.frames['main']) window.frames['main'].location.href = inquiry;
    else if (again) again.click();
    else window.location.reload();
    return {state: 'opened'};
  }
  for (var i = 0; i < docs.length; i++) {
    var doc = docs[i][0], win = docs[i][1];
    if (stale(doc)) continue;
    var type = doc.querySelector('select[name="TYPE"]'), period = doc.querySelector('select[name="RANGE"]');
    if (!type || !period || !type.querySelector('option[value="002"]')) continue;
    type.value = '002'; type.dispatchEvent(new Event('change', {bubbles: true}));
    period.value = String(range); period.dispatchEvent(new Event('change', {bubbles: true}));
    docs.forEach(function(d){ d[0].querySelectorAll('table, body').forEach(function(t){ t.setAttribute('data-smb-old', '1'); }); });
    var link = doc.querySelector('a[href*="submitForm"], a[onclick*="submitForm"]');
    var trigger = function(){
      try {
        if (typeof win.submitForm === 'function') win.submitForm();
        else if (link && direct) smbPress(win, link);
        else if (link) link.click();
        else period.form.submit();
      } catch (e) {
        if (link) link.click();
      }
    };
    if (direct) return await smbSend(docs, trigger);
    trigger();
    return {state: 'submitted'};
  }
  if (docs.some(function(d){ return !stale(d[0]) && String(d[1].location.href).indexOf('CrdDetailInq') >= 0; })) return {state: 'present'};
  if (!open) return {state: 'waiting'};
  var menu = null;
  docs.forEach(function(d){ menu = menu || d[0].querySelector('a[href*="CrdDetailInq"]'); });
  if (menu) menu.click();
  else if (window.frames['main']) window.frames['main'].location.href = inquiry;
  else return {state: 'waiting'};
  return {state: 'opened'};
})''';

/// Cell texts of every table in this page and its same-site frames. Form fields are not read.
const tablesScript =
    '(function(){\n'
    '$gridScript\n'
    r'''
  var out = [];
  function visit(win) {
    try {
      win.document.querySelectorAll('table').forEach(function(table) {
        if (window.__smbFresh && table.hasAttribute('data-smb-old')) return;
        out.push(smbGrid(table));
      });
      for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]);
    } catch (e) {}
  }
  visit(window);
  return out;
})()''';

/// The bank's "host busy" page, among what arrived since the query was sent.
const hostBusyScript = r'''
(function visit(win) {
  try {
    var body = win.document.body;
    if (body && !body.hasAttribute('data-smb-old') && /主機忙/.test(body.innerText)) return true;
    for (var i = 0; i < win.frames.length; i++) if (visit(win.frames[i])) return true;
  } catch (e) {}
  return false;
})(window);''';

const cardShapeScript = r'''
(function(){
  var out = [];
  (function visit(win, name) {
    try {
      var doc = win.document;
      var selects = Array.from(doc.querySelectorAll('select')).map(function(e){ return e.name; }).join(',');
      out.push(name + ' ' + win.location.pathname + ' select=' + selects + ' submitForm=' + typeof win.submitForm);
      for (var i = 0; i < win.frames.length; i++) visit(win.frames[i], name + '.' + (win.frames[i].name || i));
    } catch (e) { out.push(name + ' (other site)'); }
  })(window, 'top');
  return out.join(' | ');
})();''';

const bankStepScript = r'''
(async function(cfg){
  var docs = [];
  (function visit(win) { try { docs.push([win.document, win]); for (var i = 0; i < win.frames.length; i++) visit(win.frames[i]); } catch (e) {} })(window);
  if (docs.some(function(d){ return d[0].querySelector('#USERIDTEXT, input[name="USERIDTEXT"]'); })) return {state: 'login'};
  for (var i = 0; i < docs.length; i++) {
    var doc = docs[i][0], win = docs[i][1];
    var acct = doc.querySelector('#acct1, select[name="acct1"]');
    if (!acct) continue;
    var accounts = Array.from(acct.options).map(function(o){ return [o.value, (o.textContent || '').trim()]; });
    if (!cfg.submit) return {state: 'form', accounts: accounts};
    function fire(el) { el.dispatchEvent(new Event('change', {bubbles: true})); }
    function pick(name, v) { var el = doc.querySelector('select[name="' + name + '"]'); if (!el) return false;
      var m = Array.from(el.options).find(function(o){ return parseInt(o.value, 10) === v || parseInt(o.textContent, 10) === v; });
      if (!m) return false; el.value = m.value; fire(el); return true; }
    acct.value = cfg.account; fire(acct);
    if (typeof win.changeAcct === 'function') try { win.changeAcct(0); } catch (e) {}
    var radio = doc.querySelector('input[type="radio"][name="inqtype"][value="3"]');
    if (radio) radio.click();
    if (typeof win.changeInqType === 'function') try { win.changeInqType(); } catch (e) {}
    var ok = pick('S_Year', cfg.start[0]) && pick('S_Month', cfg.start[1]) && pick('S_Date', cfg.start[2])
      && pick('E_Year', cfg.end[0]) && pick('E_Month', cfg.end[1]) && pick('E_Date', cfg.end[2]);
    if (!ok) return {state: 'form', accounts: accounts};
    docs.forEach(function(d){ d[0].querySelectorAll('table, body').forEach(function(t){ t.setAttribute('data-smb-old', '1'); }); });
    var link = doc.querySelector('a[href*="doSubmit"]');
    var handler = typeof win.doSubmit === 'function';
    if (!handler && !link) return {state: 'form', accounts: accounts};
    var trigger = function(){ if (handler) win.doSubmit(); else if (cfg.direct) smbPress(win, link); else link.click(); };
    if (cfg.direct) return await smbSend(docs, trigger);
    trigger();
    return {state: 'submitted'};
  }
  if (!cfg.click) return {state: 'idle'};
  var wanted = ['a[href*="InqMain"]', 'a[href*="InqAcctParent"], a[onclick*="InqAcctParent"]'];
  for (var j = 0; j < wanted.length; j++) {
    for (var k = 0; k < docs.length; k++) {
      var node = docs[k][0].querySelector(wanted[j]);
      if (node) { node.click(); return {state: 'clicked'}; }
    }
  }
  return {state: 'idle'};
})''';

const turnstileScript = r'''
(function(){
  var box = document.querySelector('.turnstile-region');
  if (!box) return 'none';
  if (!document.getElementById('smb-only')) {
    var style = document.createElement('style');
    style.id = 'smb-only';
    style.textContent = 'html,body{overflow:hidden!important;background:#fff!important}body *{visibility:hidden!important}'
      + '.turnstile-region,.turnstile-region *{visibility:visible!important}'
      + '.turnstile-region{position:fixed!important;left:0;top:0;z-index:2147483647;transform-origin:0 0;'
      + 'transform:scale(' + (window.innerWidth / 320) + ')}';
    document.head.appendChild(style);
    window.scrollTo(0, 0);
  }
  var token = document.querySelector('[name="verifyResponse"]');
  return token && token.value ? 'ok' : 'wait';
})();''';

const invoiceHookScript = r'''
(function(){
  function push(t){ try { if (t && t.length > 1) window.smbInvoices.postMessage(String(t)); } catch(e){} }
  var f = window.fetch;
  if (f) window.fetch = function(){ return f.apply(this, arguments).then(function(r){
    try { if (/json/i.test(r.headers.get('content-type') || '')) r.clone().text().then(push); } catch(e){}
    return r; }); };
  var send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function(){
    this.addEventListener('load', function(){
      try { if (/json/i.test(this.getResponseHeader('content-type') || ''))
        push(this.responseType === 'json' ? JSON.stringify(this.response) : this.responseText); } catch(e){}
    });
    return send.apply(this, arguments);
  };
})();''';

const invoiceShapeScript = r'''
(function(){
  function label(e) { var t = (e.innerText || '').trim().slice(0, 12);
    return /查詢|搜尋|發票|載具|日期|期別|月份|消費/.test(t) ? t.replace(/[0-9]/g, '9') : (t ? '字' : ''); }
  var inputs = Array.from(document.querySelectorAll('input:not([type=hidden]),select')).slice(0, 20).map(function(e){
    return [e.tagName, e.type || '', e.id, e.name, e.placeholder || '', String(e.className).slice(0, 40)].join('/'); });
  var buttons = Array.from(document.querySelectorAll('button,a')).slice(0, 60).map(function(e){
    var href = (e.getAttribute('href') || '').split('?')[0];
    return label(e) + (e.id ? '#' + e.id : '') + (/btc/.test(href) ? '@' + href : ''); }).filter(Boolean);
  return location.pathname + ' | ' + inputs.join(' ; ') + ' | ' + buttons.join(' ; ');
})();''';

const invoiceFillScript = r'''
(function(f){
  function set(q, v) { var el = document.querySelector(q); if (!el) return;
    el.value = v; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
  set('#mobile_phone', f[0]); set('#password', f[1]);
  var c = document.querySelector('#captcha'); if (c) c.focus();
  return true;
})''';

const invoiceClickScript = r'''
(function(cfg){
  var start = document.querySelector("input[name='startDate'],#startDate");
  var end = document.querySelector("input[name='endDate'],#endDate");
  var button = document.querySelector("#btnQuery,button[type='submit']");
  if (start && end && button) {
    [[start, cfg[0][0]], [end, cfg[0][1]]].forEach(function(p){ p[0].value = p[1];
      p[0].dispatchEvent(new Event('input', {bubbles: true})); p[0].dispatchEvent(new Event('change', {bubbles: true})); });
    button.click(); return 'queried';
  }
  var press = Array.from(document.querySelectorAll('button')).find(function(b){
    return (b.innerText || '').trim() === '查詢' && !b.disabled && b.offsetParent; });
  if (press) { press.click(); return 'pressed'; }
  var nav = document.querySelector("a[href*='btc']");
  if (nav && cfg[1]) { nav.click(); return 'clicked'; }
  return 'idle';
})''';

const buttonOnlyScript = r'''
(function(){
  var b = document.querySelector('.g-recaptcha');
  var result = Array.from(document.querySelectorAll('table')).some(function(t){ return /金額/.test(t.textContent); });
  if (!b || result) return '';
  if (!document.getElementById('smb-only')) {
    var style = document.createElement('style');
    style.id = 'smb-only';
    style.textContent = 'html,body{overflow:hidden!important;background:#fff!important}body *{visibility:hidden!important}'
      + 'iframe[src*="recaptcha"],iframe[title*="recaptcha"],.g-recaptcha{visibility:visible!important}'
      + '.g-recaptcha{position:fixed!important;left:16px!important;top:16px!important;width:calc(100% - 32px)!important;'
      + 'height:52px!important;z-index:1000!important}';
    document.head.appendChild(style);
    window.scrollTo(0, 0);
  }
  return 'ready';
})();''';

const transitAskScript = r'''
(function(q, v, c, code){
  function set(s, value) { var el = document.querySelector(s); if (!el || !value) return;
    el.value = value; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); }
  set(q[0], v[0]); set(q[1], v[1]); set(c[1], code);
  var b = document.querySelector(c[2]); if (b) b.click();
})''';

const transitFillScript = r'''
(function(q, v){
  if (window.__smbFilled) return;
  var fields = [document.querySelector(q[0]), document.querySelector(q[1])];
  if (!fields[0]) return;
  window.__smbFilled = true;
  fields.forEach(function(el, i){ if (!el || el.value || !v[i]) return;
    el.value = v[i]; el.dispatchEvent(new Event('input', {bubbles: true})); el.dispatchEvent(new Event('change', {bubbles: true})); });
  var period = document.querySelector(q[2]); if (period) period.click();
  fields[0].scrollIntoView({block: 'start'});
})''';
