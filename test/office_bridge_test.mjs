import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const script = readFileSync(new URL('../web/office_bridge.js', import.meta.url), 'utf8');

function loadBridge(search) {
  const sent = [];
  let parentHandler;
  let injected;
  const Office = {
    EventType: {DialogParentMessageReceived: 'parent'},
    AsyncResultStatus: {Succeeded: 'succeeded'},
    onReady: (callback) => callback({host: 'Word'}),
    context: {ui: {
      messageParent: (message) => sent.push(JSON.parse(message)),
      addHandlerAsync: (_type, handler, callback) => {
        parentHandler = handler;
        callback({status: 'succeeded'});
      },
    }},
  };
  const document = {
    createElement: () => ({}),
    head: {appendChild: (element) => { injected = element; }},
  };
  const window = vm.createContext({
    location: {search},
    setTimeout: () => 0,
    clearTimeout: () => {},
    document,
    URLSearchParams,
  });
  window.window = window;
  vm.runInContext(script, window);
  if (injected) {
    window.Office = Office;
    injected.onload();
  }
  const fromParent = (message) => parentHandler({message: JSON.stringify(message)});
  return {window, sent, fromParent, Office};
}

test('outside Word the bridge is inactive and never claims a transfer', async () => {
  const {window, sent} = loadBridge('');
  assert.equal(window.decOfficeBridgeActive(), false);
  assert.equal(await window.decOfficeSendDocx('AAAA', 'a.docx'), 'unavailable');
  assert.deepEqual(sent, []);
});

test('protocol 2: chunked selection with Word paragraph marks and chunked DOCX', async () => {
  const {window, sent, fromParent} = loadBridge('?officeBridge=1');
  assert.equal(window.decOfficeBridgeActive(), true);
  assert.deepEqual(sent[0], {type: 'ready', protocol: 2});

  const text = '1. Premier verset\r2. Deuxième verset\vsuite\r\n3. Troisième';
  fromParent({type: 'selection-begin', protocol: 2, total: 2});
  fromParent({type: 'selection-chunk', index: 1, data: text.slice(20)});
  fromParent({type: 'selection-chunk', index: 0, data: text.slice(0, 20)});
  fromParent({type: 'selection-end', total: 2});
  assert.equal(await window.decOfficeReceiveSelection(),
    '1. Premier verset\n2. Deuxième verset\nsuite\n3. Troisième');

  const base64 = 'QUJD'.repeat(20000);
  const transfer = window.decOfficeSendDocx(base64, 'chapitre.docx');
  const begin = sent.find((m) => m.type === 'docx-begin');
  const chunks = sent.filter((m) => m.type === 'docx-chunk');
  assert.equal(begin.fileName, 'chapitre.docx');
  assert.equal(begin.total, chunks.length);
  assert.ok(chunks.length > 1);
  assert.ok(chunks.every((m) => m.data.length <= 24000));
  assert.equal(chunks.map((m) => m.data).join(''), base64);
  assert.ok(sent.some((m) => m.type === 'docx-end'));
  assert.ok(!sent.some((m) => m.type === 'docx'));

  fromParent({type: 'inserted'});
  assert.equal(await transfer, 'inserted');
});

test('protocol 1: an older task pane still receives a single DOCX message', async () => {
  const {window, sent, fromParent} = loadBridge('?officeBridge=1');
  fromParent({type: 'selection', text: 'Verset\r'});
  assert.equal(await window.decOfficeReceiveSelection(), 'Verset\n');

  const transfer = window.decOfficeSendDocx('QUJD', 'a.docx');
  assert.deepEqual(sent.at(-1), {type: 'docx', base64: 'QUJD', fileName: 'a.docx'});
  fromParent({type: 'error', message: 'refused'});
  assert.equal(await transfer, 'error: refused');
});

test('Office.js nulls history.pushState/replaceState: the bridge puts them back', () => {
  const pushState = () => 'push';
  const replaceState = () => 'replace';
  const history = {pushState, replaceState};
  let injected;
  const window = vm.createContext({
    location: {search: '?officeBridge=1'},
    history,
    setTimeout: () => 0,
    clearTimeout: () => {},
    document: {createElement: () => ({}), head: {appendChild: (element) => { injected = element; }}},
    URLSearchParams,
  });
  window.window = window;
  vm.runInContext(script, window);
  // Ce que fait office.js en se chargeant.
  history.pushState = null;
  history.replaceState = null;
  window.Office = {onReady: () => {}};
  injected.onload();
  assert.equal(history.pushState, pushState);
  assert.equal(history.replaceState, replaceState);
});
