// The card page scripts against a made-up page. Run by scripts_test.dart: node scripts_test.js <scripts.json>
const scripts = JSON.parse(require('fs').readFileSync(process.argv[2], 'utf8'));
const assert = require('assert');

function element(attributes = {}) {
  return {
    attributes,
    value: '',
    hasAttribute(n) { return n in this.attributes; },
    setAttribute(n, v) { this.attributes[n] = v; },
    dispatchEvent() {},
  };
}

function page({ form = false, text = '', href = '/netbank/x', attributes = {} } = {}) {
  const body = element(attributes);
  body.innerText = text;
  const type = Object.assign(element(), { querySelector: () => ({}) });
  const period = element();
  const document = {
    body,
    querySelector(q) {
      if (form && q === 'select[name="TYPE"]') return type;
      if (form && q === 'select[name="RANGE"]') return period;
      return null;
    },
    querySelectorAll: () => [body],
  };
  const win = { document, location: { href, reload() {} }, frames: [], period, type };
  if (form) win.submitForm = () => { win.submitted = period.value; };
  return win;
}

function top(main) {
  const win = page();
  win.frames = [main];
  win.frames.main = main;
  return win;
}

global.Event = class {};
const expression = (source) => source.trim().replace(/;$/, '');
const card = (window, ...args) => new Function('window', `return ${expression(scripts.card)}`)(window)(...args);
const busy = (window) => new Function('window', `return ${expression(scripts.busy)}`)(window);

(async () => {
  // Picks the period and sends the form.
  let main = page({ form: true });
  assert.deepStrictEqual(await card(top(main), 2, true, false, false), { state: 'submitted' });
  assert.strictEqual(main.submitted, '2');
  assert.strictEqual(main.type.value, '002');

  // A reload marks what is on screen and asks the main frame for the statement page.
  main = page({ form: true });
  const window = top(main);
  assert.deepStrictEqual(await card(window, 0, false, false, true), { state: 'opened' });
  assert.ok(main.document.body.hasAttribute('data-smb-stale'));
  assert.ok(main.location.href.includes('CrdDetailInq'));
  assert.strictEqual(main.submitted, undefined);

  // The marked page is not used again while the fresh one loads.
  assert.deepStrictEqual(await card(window, 0, false, false, false), { state: 'waiting' });
  assert.strictEqual(main.submitted, undefined);

  // The busy notice counts only when it arrived after the query.
  assert.strictEqual(busy(top(page({ text: '主機忙碌中，請稍後再試' }))), true);
  assert.strictEqual(busy(top(page({ text: '主機忙碌中', attributes: { 'data-smb-old': '1' } }))), false);
  assert.strictEqual(busy(top(page({ text: '查詢結果' }))), false);

  // The background query reports a busy answer instead of sending the form again.
  const send = new Function(`${scripts.send}; return smbSend;`)();
  for (const [text, state] of [['主機忙碌中', 'busy'], ['查無資料', 'answer']]) {
    const answer = { querySelector: () => null, querySelectorAll: () => [], body: { innerText: text } };
    const frame = { setAttribute() {}, style: {}, remove() {}, contentDocument: answer };
    let ordinary = false;
    const win = {
      HTMLFormElement: { prototype: { submit() { ordinary = true; } } },
      location: { href: 'https://netbank.hncb.com.tw/x' },
      URLSearchParams,
      FormData: class { [Symbol.iterator]() { return [][Symbol.iterator](); } },
      fetch: async () => ({ ok: true, arrayBuffer: async () => new ArrayBuffer(0), headers: { get: () => 'charset=utf-8' } }),
    };
    // URLSearchParams.forEach is all the script uses of the form data.
    win.URLSearchParams = class { forEach() {} toString() { return ''; } };
    const doc = {
      defaultView: win,
      addEventListener() {},
      removeEventListener() {},
      createElement: () => frame,
      body: { appendChild() { frame.onload(); } },
    };
    const form = { ownerDocument: doc, getAttribute: () => null };
    const result = await send([[doc, win]], () => win.HTMLFormElement.prototype.submit.call(form));
    assert.strictEqual(result.state, state, JSON.stringify(result));
    assert.ok(!ordinary);
  }

  // The table reader is a complete expression.
  new Function(`return ${scripts.tables}`);
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(1); });
