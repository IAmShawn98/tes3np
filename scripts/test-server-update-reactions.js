'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const code = fs.readFileSync('game-chat/web/extract-server-updates.js', 'utf8');
const script = new vm.Script(code);

function fixture({ inline = true, other = false, disabled = false, ariaDisabled = false,
  hidden = false, covered = false, nonbutton = false, offscreen = false,
  longPost = false } = {}) {
  let clicks = 0, scrolls = 0, toolbarMounted = inline, alignment;
  const scrollport = { scrollHeight: 2400, clientHeight: 300, scrollTop: 500 };
  const body = {
    getBoundingClientRect() {
      if (longPost) {
        const top = alignment === 'start' ? 500 - scrollport.scrollTop : -600;
        return { left: 10, right: 300, top, bottom: top + 1500 };
      }
      return offscreen ? { left: 10, right: 300, top: 900, bottom: 1000 }
        : { left: 10, right: 300, top: 30, bottom: 100 };
    }
  };
  const button = {
    disabled,
    closest() { return this; },
    querySelector() { return null; },
    matches() { return !nonbutton; },
    getAttribute(key) { return key === 'aria-disabled' && ariaDisabled ? 'true' : null; },
    getClientRects() { return hidden ? [] : [{}]; },
    getBoundingClientRect() {
      const top = longPost ? body.getBoundingClientRect().top - 12 : 35;
      return { left: 250, right: 280, top, bottom: top + 30, width: 30, height: 30 };
    },
    contains(node) { return node === this; },
    click() { clicks++; }
  };
  const row = {
    id: 'chat-messages-510245417657827363-123',
    matches(selector) { return selector === ':hover' && toolbarMounted; },
    querySelector(selector) { return selector.includes('message_') ? body : null; },
    querySelectorAll() { return toolbarMounted ? [button] : []; },
    contains(node) { return node === body || (node === button && !other); },
    parentElement: longPost ? scrollport : null,
    scrollIntoView(options) { scrolls++; alignment = options.block; if (longPost) scrollport.scrollTop = 500; },
    getBoundingClientRect: body.getBoundingClientRect
  };
  const document = {
    readyState: 'complete',
    visibilityState: 'visible',
    hasFocus() { return true; },
    querySelectorAll() { return toolbarMounted ? [button] : []; },
    querySelector() { return { querySelectorAll() { return [row]; } }; },
    elementFromPoint(x, y) {
      if (covered) return {};
      const bounds = button.getBoundingClientRect();
      return x >= bounds.left && x <= bounds.right && y >= bounds.top && y <= bounds.bottom ? button : body;
    }
  };
  const run = script.runInNewContext({
    document, window: { innerWidth: 400, innerHeight: 300 },
    getComputedStyle(node) { return { visibility: 'visible', display: 'block', pointerEvents: 'auto', opacity: '1',
      overflowY: node === scrollport ? 'auto' : 'visible' }; }
  });
  return {
    call(kind, id = '123') { return run({ Kind: kind, Id: id }); },
    mountToolbar() { toolbarMounted = true; },
    get clicks() { return clicks; },
    get scrolls() { return scrolls; },
    get alignment() { return alignment; },
    get scrollTop() { return scrollport.scrollTop; }
  };
}

let test = fixture();
assert.equal(test.call('picker'), 'clicked');
assert.equal(test.clicks, 1);

// Model the toolbar mounting after a browser pointer move. The production
// extractor must supply an exact-row point without clicking any control.
test = fixture({ inline: false });
assert.equal(test.call('picker'), 'unavailable');
const point = test.call('picker-hover');
assert.deepEqual({ ...point }, { X: 155, Y: 54, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
test.mountToolbar();
assert.equal(test.call('picker'), 'clicked');
assert.equal(test.clicks, 1);

// A long announcement's toolbar starts above the viewport. Position the
// header with room above it, then allow the real row-local action to mount.
test = fixture({ inline: false, longPost: true });
assert.equal(test.call('picker'), 'unavailable');
assert.deepEqual({ ...test.call('picker-hover') }, { X: 155, Y: 72, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.alignment, 'start');
assert.equal(test.scrollTop, 452);
assert.equal(test.clicks, 0);
test.mountToolbar();
assert.equal(test.call('picker'), 'clicked');
assert.equal(test.clicks, 1);

for (const flag of ['other', 'disabled', 'ariaDisabled', 'hidden', 'covered', 'nonbutton']) {
  test = fixture({ [flag]: true });
  assert.equal(test.call('picker'), 'unavailable', flag);
  assert.equal(test.clicks, 0, flag);
}
for (const flag of ['offscreen', 'covered']) {
  test = fixture({ [flag]: true });
  assert.equal(test.call('picker-hover'), null, flag);
  assert.equal(test.clicks, 0, flag);
}
test = fixture();
assert.equal(test.call('picker', '456'), 'missing');
assert.equal(test.call('picker-hover', '456'), 'missing');
assert.equal(test.scrolls, 0);
assert.equal(test.clicks, 0);
assert.equal(test.call('picker-target'), 'ready');
// Probe is numeric-only and read-only, including controls rejected by discovery.
test = fixture({ inline: false });
let probe = test.call('picker-probe');
assert.equal(probe.length, 22);
assert.equal(probe.every(Number.isInteger), true);
assert.equal(probe[13], 0);
assert.equal(test.clicks, 0);
assert.equal(test.scrolls, 0);
test.mountToolbar();
probe = test.call('picker-probe');
assert.equal(probe[13], 1);
assert.equal(probe[20], 1);
assert.equal(test.clicks, 0);
for (const [flag, index] of [['other', 14], ['disabled', 15], ['ariaDisabled', 15],
  ['nonbutton', 16], ['hidden', 17], ['covered', 19]]) {
  test = fixture({ [flag]: true });
  probe = test.call('picker-probe');
  assert.equal(probe[index], 1, flag);
  assert.equal(probe[20], 0, flag);
  assert.equal(test.clicks, 0, flag);
}
assert.equal(test.call('picker-probe', '456'), 'missing');
console.log('PASS: reaction discovery and read-only bounded diagnostic probes');

function contextFixture({ wrongTarget = false, untrusted = false, wrongMenu = false,
  existingMenu = false, disabled = false, unrelatedSubmenu = false, ambiguous = false } = {}) {
  let listener, menuOpen = existingMenu, submenuOpen = false, clicks = 0;
  const rect = (left, top, right, bottom) => ({ left, top, right, bottom, width: right-left, height: bottom-top });
  const menu = { id: wrongMenu ? 'other' : 'message', isConnected: true,
    getClientRects: () => [{}], getAttribute: () => null,
    querySelectorAll: () => ambiguous ? [action, action2] : [action] };
  const sub = { id: unrelatedSubmenu ? 'unrelated' : 'message-add-reaction-submenu', isConnected: true,
    getClientRects: () => [{}], getAttribute: () => null, querySelectorAll: () => [other] };
  const item = (id, name, parent, bounds, disabled = false) => ({
    id, textContent: name, disabled, isConnected: true,
    getAttribute: key => key === 'aria-label' ? name : null,
    closest: () => parent, getClientRects: () => [{}], getBoundingClientRect: () => bounds,
    contains: hit => hit === selfFor(id), click: () => clicks++
  });
  const action = item('message-add-reaction', 'Add Reaction', menu, rect(220, 60, 300, 90), disabled);
  const action2 = item('duplicate', 'Add Reaction', menu, rect(220, 90, 300, 120));
  const other = item('other', 'Other…', sub, rect(300, 60, 380, 90));
  function selfFor(id) { return id === action.id ? action : id === action2.id ? action2 : other; }
  const body = { closest: () => null, getBoundingClientRect: () => rect(10, 30, 300, 100) };
  const row = { id: 'chat-messages-510245417657827363-123', isConnected: true,
    contains: hit => hit === body, querySelector: () => body, scrollIntoView() {},
    getBoundingClientRect: body.getBoundingClientRect };
  const window = { innerWidth: 400, innerHeight: 300 };
  const document = { readyState: 'complete',
    querySelector: () => ({ querySelectorAll: () => [row] }),
    querySelectorAll: () => [...(menuOpen ? [menu] : []), ...(submenuOpen ? [sub] : [])],
    elementFromPoint(x,y) { return submenuOpen && x >= 300 ? other : menuOpen && x >= 220 ? action : body; },
    addEventListener(type, fn) { listener = fn; },
    removeEventListener() { listener = null; }
  };
  const call = script.runInNewContext({ window, document,
    getComputedStyle: () => ({ visibility: 'visible', display: 'block', pointerEvents: 'auto', opacity: '1' }) });
  return {
    call(kind, id='123') { return call({ Kind:kind, Id:id }); },
    open(point) { listener?.({ isTrusted: !untrusted, target: wrongTarget ? {} : body,
      clientX: point.X, clientY: point.Y }); menuOpen = true; },
    submenu() { submenuOpen = true; },
    get clicks() { return clicks; }
  };
}
let ctx = contextFixture();
assert.equal(ctx.call('picker-context-action'), null);
let target = ctx.call('picker-context-arm');
assert.equal(target.X, 155);
assert.equal(ctx.call('picker-context-action'), null);
ctx.open(target);
assert.equal(ctx.call('picker-context-action').X, 260);
ctx.submenu();
assert.equal(ctx.call('picker-context-other').X, 340);
assert.equal(ctx.call('picker-context-other', '456'), 'missing');
assert.equal(ctx.clicks, 0);
for (const flag of ['wrongTarget','untrusted','wrongMenu','disabled','ambiguous']) {
  ctx = contextFixture({ [flag]: true });
  target = ctx.call('picker-context-arm');
  ctx.open(target);
  assert.equal(ctx.call('picker-context-action'), null, flag);
  assert.equal(ctx.clicks, 0);
}
ctx = contextFixture({ existingMenu: true });
assert.equal(ctx.call('picker-context-arm'), null);
ctx = contextFixture({ unrelatedSubmenu: true });
target = ctx.call('picker-context-arm');
ctx.open(target);
assert.equal(ctx.call('picker-context-action').X, 260);
ctx.submenu();
assert.equal(ctx.call('picker-context-other'), null);
assert.equal(ctx.clicks, 0);
console.log('PASS: exact-row trusted context menu and scoped full-picker action');
