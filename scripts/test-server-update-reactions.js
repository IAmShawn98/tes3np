'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const code = fs.readFileSync('game-chat/web/extract-server-updates.js', 'utf8');
const script = new vm.Script(code);

function fixture({ inline = true, other = false, disabled = false, ariaDisabled = false,
  hidden = false, covered = false, nonbutton = false, offscreen = false,
  longPost = false, narrowInner = false, blockNearby = false } = {}) {
  let clicks = 0, scrolls = 0, toolbarMounted = inline, alignment, nextBlocked = false;
  const listeners = new Map();
  const scrollport = { scrollHeight: 2400, clientHeight: 300, scrollTop: 500 };
  const body = {
    matches(selector) { return selector === ':hover' && toolbarMounted; },
    getBoundingClientRect() {
      if (narrowInner) return { left: 154, right: 156, top: 53, bottom: 55 };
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
    closest(selector) {
      return selector.startsWith('[id^=') ? (other ? { id: 'chat-messages-510245417657827363-456' } : row) : this;
    },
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
    contains(node) { return node === this || node === body || (node === button && !other); },
    parentElement: longPost ? scrollport : null,
    scrollIntoView(options) { scrolls++; alignment = options.block; if (longPost) scrollport.scrollTop = 500; },
    getBoundingClientRect: narrowInner ? () => ({ left: 10, right: 300, top: 30, bottom: 100 }) : body.getBoundingClientRect
  };
  const document = {
    readyState: 'complete',
    visibilityState: 'visible',
    hasFocus() { return true; },
    querySelectorAll() { return toolbarMounted ? [button] : []; },
    addEventListener(type, fn) { listeners.set(type, fn); },
    removeEventListener(type, fn) { if (listeners.get(type) === fn) listeners.delete(type); },
    querySelector() { return { querySelectorAll() { return [row]; } }; },
    elementFromPoint(x, y) {
      if (covered || nextBlocked || (blockNearby && Math.abs(x - 155) + Math.abs(y - 54) > 0 &&
          Math.abs(x - 155) + Math.abs(y - 54) <= 32)) return {};
      const bounds = button.getBoundingClientRect();
      return x >= bounds.left && x <= bounds.right && y >= bounds.top && y <= bounds.bottom ? button : body;
    }
  };
  const run = script.runInNewContext({
    document, window: { innerWidth: 400, innerHeight: 300, setTimeout() {} },
    getComputedStyle(node) { return { visibility: 'visible', display: 'block', pointerEvents: 'auto', opacity: '1',
      overflowY: node === scrollport ? 'auto' : 'visible' }; }
  });
  let lastPoint;
  return {
    call(kind, id = '123', suppliedPoint = lastPoint) {
      const result = run({ Kind: kind, Id: id, HoverPoint: suppliedPoint });
      if (kind === 'picker-hover') lastPoint = result;
      return result;
    },
    mountToolbar() { toolbarMounted = true; },
    blockNext() { nextBlocked = true; },
    unblockNext() { nextBlocked = false; },
    event(type, trusted = true, target = 'body') {
      listeners.get(type)?.({ type, isTrusted: trusted, target: target === 'row' ? row : target === 'other' ? {} : body });
    },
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
test.call('picker-position');
const point = test.call('picker-hover');
assert.deepEqual({ ...point }, { X: 155, Y: 54, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.scrolls, 1);
assert.deepEqual({ ...test.call('picker-hover-next') }, { X: 171, Y: 54, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
test.mountToolbar();
assert.equal(test.call('picker'), 'clicked');
assert.equal(test.clicks, 1);

// A long announcement's toolbar starts above the viewport. Position the
// header with room above it, then allow the real row-local action to mount.
test = fixture({ inline: false, longPost: true });
assert.equal(test.call('picker'), 'unavailable');
test.call('picker-position');
assert.deepEqual({ ...test.call('picker-hover') }, { X: 155, Y: 72, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.alignment, 'start');
assert.equal(test.scrollTop, 452);
assert.deepEqual({ ...test.call('picker-hover-next') }, { X: 171, Y: 72, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.scrolls, 1);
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
test.call('picker-position');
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
assert.equal(probe.length, 34);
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
test = fixture({ inline: false });
test.call('picker-position');
test.call('picker-hover');
test.event('pointerover');
test.event('pointerenter', true, 'row');
test.event('mouseenter');
test.event('mousemove', false);
test.event('pointermove', true, 'other');
probe = test.call('picker-probe');
assert.equal(probe[26], 1, 'pointerover');
assert.equal(probe[27], 1, 'pointerenter');
assert.equal(probe[28], 0, 'outside pointermove ignored');
assert.equal(probe[30], 1, 'mouseenter');
assert.equal(probe[31], 0, 'untrusted mousemove ignored');
assert.equal(probe[32], 1, 'row enter');
assert.equal(probe[33], 1, 'message enter');
assert.equal(test.clicks, 0);
test.call('picker-hover');
assert.equal(test.call('picker-probe')[26], 0);
test = fixture({ other: true });
assert.equal(test.call('picker-probe')[22], 1);
assert.equal(test.clicks, 0);
test = fixture({ inline: false });
assert.equal(test.call('picker-hover-next'), 'invalid-origin');
test.call('picker-position');
test.call('picker-hover');
test.event('pointerenter', true, 'row');
const next = test.call('picker-hover-next');
assert.equal(next.X, 171);
assert.equal(test.call('picker-probe')[27], 1, 'second point preserves trace');
assert.equal(test.call('picker-hover-next', '456'), 'missing');
test.blockNext();
assert.equal(test.call('picker-hover-next'), 'no-safe-point');
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
// The initial point can be inside a narrow inner element. A second
// point must use the same exact-row fallback, not stop at that element.
test = fixture({ inline: false, narrowInner: true });
test.call('picker-position');
const narrow = test.call('picker-hover');
const rowNext = test.call('picker-hover-next');
assert.equal(narrow.X, 155);
assert.equal(rowNext.X, 171);
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
test = fixture({ inline: false, blockNearby: true });
test.call('picker-position');
const initial = test.call('picker-hover');
const wide = test.call('picker-hover-next');
assert.equal(Math.abs(wide.X - initial.X) + Math.abs(wide.Y - initial.Y) > 32, true);
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
test = fixture({ inline: false });
assert.equal(test.call('picker-hover-next', '123', { X: 155, Y: 54, ViewWidth: 401, ViewHeight: 300 }), 'viewport-changed');
assert.equal(test.call('picker-hover-next', '123', { X: -1, Y: 54, ViewWidth: 400, ViewHeight: 300 }), 'invalid-origin');
assert.deepEqual({ ...test.call('picker-hover-next', '123', { X: 155, Y: 54, ViewWidth: 400, ViewHeight: 300 }) }, { X: 171, Y: 54, ViewWidth: 400, ViewHeight: 300 });
assert.equal(test.clicks, 0);
// Exercise the actual staged protocol: position only once, keep the
// initial trace, retry the hit-test when a temporary obstruction clears.
test = fixture({ inline: false, longPost: true });
assert.equal(test.call('picker-position'), 'positioned');
assert.equal(test.scrolls, 1);
const stagedPoint = test.call('picker-hover');
assert.equal(test.scrolls, 1);
test.event('pointerenter', true, 'row');
test.blockNext();
assert.equal(test.call('picker-hover-next'), 'no-safe-point');
assert.equal(test.scrolls, 1);
test.unblockNext();
const settledPoint = test.call('picker-hover-next');
assert.equal(Math.abs(settledPoint.X - stagedPoint.X) + Math.abs(settledPoint.Y - stagedPoint.Y) >= 8, true);
test.event('pointermove');
assert.equal(test.call('picker-probe')[27], 1);
assert.equal(test.call('picker-probe')[28], 1);
assert.equal(test.scrolls, 1);
assert.equal(test.clicks, 0);
test.mountToolbar();
assert.equal(test.call('picker'), 'clicked');
assert.equal(test.clicks, 1);
test = fixture({ inline: false });
assert.equal(test.call('picker-position', '456'), 'missing');
assert.equal(test.scrolls, 0);
assert.equal(test.call('picker-hover', '456'), 'missing');
assert.equal(test.clicks, 0);
console.log('PASS: reaction discovery, separated positioning, and retried exact-row hit tests');
