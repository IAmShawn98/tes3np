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
    querySelector(selector) { return selector.includes('message_') ? body : null; },
    querySelectorAll() { return toolbarMounted ? [button] : []; },
    contains(node) { return node === body || (node === button && !other); },
    parentElement: longPost ? scrollport : null,
    scrollIntoView(options) { scrolls++; alignment = options.block; if (longPost) scrollport.scrollTop = 500; },
    getBoundingClientRect: body.getBoundingClientRect
  };
  const document = {
    readyState: 'complete',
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
console.log('PASS: post-local inline and hover-only reaction controls, hit testing, and rejection guards');
