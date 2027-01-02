// The scripts the app puts into the bank's pages, run against stand-in pages.
// node --test Tests/js/
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const app = new URL('../../App/StrawMoneyBook2/', import.meta.url);
const bankView = readFileSync(new URL('Views/BankView.swift', app), 'utf8');
const direct = readFileSync(new URL('DirectRequest.swift', app), 'utf8');

/** The text of `static let name = """ … """` (or `#"""`), as Swift would hand it over. */
function literal(source, name) {
  const at = source.search(new RegExp(`static let ${name} = `));
  assert.ok(at >= 0, `no literal ${name}`);
  const match = /(#?)"""\n([\s\S]*?)\n\s*"""\1/.exec(source.slice(at));
  // A plain literal with escapes would need Swift's unescaping.
  if (!match[1]) assert.ok(!match[2].includes('\\'), `${name} has escapes`);
  return match[2];
}

const grid = literal(direct, 'grid');
const bank = grid + '\n' + literal(direct, 'bank');

function element(attributes = {}, extra = {}) {
  const set = {...attributes};
  return {
    hasAttribute: (name) => name in set,
    setAttribute: (name, value) => { set[name] = value; },
    dispatchEvent() {},
    ...extra,
  };
}

/** A window whose document answers `querySelector` from a table of selectors. */
function page({text = '', found = {}, path = '/netbank/x', frames = [], bodyAttributes = {}} = {}) {
  const body = element(bodyAttributes, {innerText: text});
  const win = {
    location: {href: 'https://netbank.hncb.com.tw' + path, reload() { win.reloaded = true; }},
    document: {
      body,
      querySelector: (selector) => found[selector] ?? null,
      querySelectorAll: (selector) => (selector === 'table, body' ? [body] : []),
    },
    frames,
  };
  return win;
}

const run = (script, win) => vm.runInNewContext(script, {window: win, Array, String, Event: class {}});

for (const [name, words] of [['hostBusy', '主機忙錄中，請稍後再試'], ['nothingFound', '查無資料']]) {
  test(`${name} looks into frames and past pages already dealt with`, () => {
    const script = literal(bankView, name);
    assert.equal(run(script, page({text: words})), true);
    assert.equal(run(script, page({frames: [page({text: words})]})), true);
    assert.equal(run(script, page({text: words, bodyAttributes: {'data-smb-old': '1'}})), false);
    assert.equal(run(script, page({text: '交易明細'})), false);
    assert.equal(run(script, page({text: '若查無資料，請洽客服'})), false);
    assert.equal(run(script, page({text: '查詢結果：' + words})), true);
    const spaced = [...words].join(' ');
    assert.equal(run(script, page({text: '版權所有\n' + spaced})), true);
    assert.equal(run(script, page({text: [...words].join('\u3000\u00a0')})), true);
  });
}

test('pageLoading: only a page that says so, not a busy host or a long note', () => {
  const script = literal(bankView, 'pageLoading');
  assert.equal(run(script, page({text: '資料載入中，請稍候'})), true);
  assert.equal(run(script, page({frames: [page({text: '查 詢 中...'})]})), true);
  for (const text of ['查 無 資 料', '客戶查詢中心', '12/20 某店 處理中 250', '系統忙碌，請稍候再試']) {
    assert.equal(run(script, page({text})), false, text);
  }
  assert.equal(run(script, page({text: '系統處理中，請稍候'})), true);
  assert.equal(run(script, page({text: '主機忙錄中，請稍後再試'})), false);
});

const cardScript = literal(bankView, 'cardScript');
const card = (win, {range = 0, open = true, reload = false} = {}) =>
  run(`(${cardScript})(${range}, ${open}, false, ${reload})`, win);

function statementForm() {
  const type = element({}, {value: '', querySelector: () => ({})});
  const period = element({}, {value: '', form: {submit() {}}});
  return {type, period, found: {'select[name="TYPE"]': type, 'select[name="RANGE"]': period}};
}

test('card page: asks for the wanted period and marks what is on screen as old', async () => {
  const form = statementForm();
  const win = page({found: form.found});
  let sent = 0;
  win.submitForm = () => { sent++; };
  assert.equal((await card(win, {range: 2})).state, 'submitted');
  assert.deepEqual([form.type.value, form.period.value, sent], ['002', '2', 1]);
  assert.ok(win.document.body.hasAttribute('data-smb-old'));
});

test('card page: login, waiting, opening and reloading', async () => {
  const login = page({found: {'#USERIDTEXT, input[name="USERIDTEXT"]': {}}});
  assert.equal((await card(login)).state, 'login');
  assert.equal((await card(page(), {open: false})).state, 'waiting');
  assert.equal((await card(page({path: '/netbank/?trx=CrdDetailInq'}))).state, 'present');

  let clicked = 0;
  const menu = page({found: {'a[href*="CrdDetailInq"]': {click: () => { clicked++; }}}});
  assert.equal((await card(menu)).state, 'opened');
  assert.equal(clicked, 1);

  const form = statementForm();
  const shown = page({found: form.found});
  assert.equal((await card(shown, {reload: true})).state, 'opened');
  assert.ok(shown.reloaded);
  // The page from before the reload is not asked again while the new one loads.
  assert.equal((await card(shown, {open: false})).state, 'waiting');
});

test('grid: merged cells are repeated so that columns line up', () => {
  const cell = (innerText, colSpan = 1, rowSpan = 1) => ({innerText, colSpan, rowSpan, getClientRects: () => [1]});
  const table = {rows: [
    {cells: [cell('消費日', 1, 2), cell('消費明細', 2)]},
    {cells: [cell('甲'), cell(' 乙 ')]},
  ]};
  const out = vm.runInNewContext(`${grid}\nJSON.stringify(smbGrid(table))`, {table, Array});
  assert.deepEqual(JSON.parse(out), [['消費日', '消費明細', '消費明細'], ['消費日', '甲', '乙']]);
});

/** Runs `smbSend` on a stand-in form; `answer` plays the bank's server. */
async function send(answer, {value = '002', action = '/netbank/servlet/TrxDispatcher'} = {}) {
  let ordinary = 0;
  const reply = {text: ''};
  class Form { submit() { ordinary++; } }
  const listeners = {};
  const doc = {
    addEventListener: (name, f) => { listeners[name] = f; },
    removeEventListener() {},
    createElement: () => {
      const frame = {
        style: {}, setAttribute() {}, remove() {},
        set srcdoc(html) {
          this.contentDocument = {
            querySelector: () => null, body: {innerText: html},
            querySelectorAll: () => (html.includes('TABLE')
              ? [{rows: [{cells: [{innerText: '消費日', getClientRects: () => [1]}]}]}] : []),
          };
        },
      };
      return frame;
    },
    body: {appendChild: (frame) => setImmediate(frame.onload)},
  };
  const win = {
    HTMLFormElement: Form,
    location: {href: 'https://netbank.hncb.com.tw/netbank/page'},
    URLSearchParams,
    FormData: class { constructor() { return [['TYPE', value]]; } },
    fetch: async () => answer(reply),
  };
  doc.defaultView = win;
  const form = Object.assign(new Form(), {
    ownerDocument: doc, getAttribute: (name) => (name === 'action' ? action : 'post'),
  });
  const context = {
    URL, TextDecoder, AbortController, Array, String, Promise, setTimeout: () => 0, clearTimeout() {},
    docs: [[doc, win]], trigger: () => form.submit(),
  };
  const result = await vm.runInNewContext(`${bank}\nsmbSend(docs, trigger)`, context);
  return {result: JSON.parse(JSON.stringify(result)), ordinary};
}

const ok = (text) => () => ({
  ok: true, status: 200, headers: {get: () => 'text/html; charset=utf-8'},
  arrayBuffer: async () => new TextEncoder().encode(text).buffer,
});

test('direct query: reads the tables without moving the page', async () => {
  const {result, ordinary} = await send(ok('TABLE'));
  assert.deepEqual(result, {state: 'answer', tables: [[['消費日']]], empty: false});
  assert.equal(ordinary, 0);
});

test('direct query: 查 無 資 料 is an answer, also beside the column names', async () => {
  const plain = await send(ok('查 無 資 料'));
  assert.deepEqual([plain.result.state, plain.result.empty, plain.ordinary], ['answer', true, 0]);
  const headed = await send(ok('TABLE\n查 無 資 料'));
  assert.deepEqual([headed.result.state, headed.result.empty], ['answer', true]);
});

test('direct query: a busy host is left to the caller', async () => {
  const {result, ordinary} = await send(ok('主機忙錄中'));
  assert.deepEqual([result.state, ordinary], ['busy', 0]);
});

test('direct query: a timeout or a refusal falls back to the ordinary submit, saying why', async () => {
  const timeout = await send(() => { throw Object.assign(new Error(), {name: 'AbortError'}); });
  assert.deepEqual([timeout.result, timeout.ordinary], [{state: 'submitted', why: 'AbortError'}, 1]);
  const refused = await send(() => ({ok: false, status: 500}));
  assert.deepEqual([refused.result.why, refused.ordinary], ['http 500', 1]);
  const elsewhere = await send(ok('TABLE'), {action: 'https://example.com/x'});
  assert.deepEqual([elsewhere.result.why, elsewhere.ordinary], ['address', 1]);
});
