'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const code = fs.readFileSync('game-chat/web/extract-server-updates.js', 'utf8');
const script = new vm.Script(code);

function fixture({ inline = true, other = false, disabled = false, ariaDisabled = false,
  hidden = false, covered = false, nonbutton = false, offscreen = false } = {}) {
  let clicks = 0, scrolls = 0, toolbarMounted = inline;
  const body = {
    getBoundingClientRect() {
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
    getBoundingClientRect() { return { left: 250, right: 280, top: 35, bottom: 65, width: 30, height: 30 }; },
    contains(node) { return node === this; },
    click() { clicks++; }
  };
  const row = {
    id: 'chat-messages-510245417657827363-123',
    querySelector(selector) { return selector.includes('message_') ? body : null; },
    querySelectorAll() { return toolbarMounted ? [button] : []; },
    contains(node) { return node === body || (node === button && !other); },
    scrollIntoView() { scrolls++; },
    getBoundingClientRect: body.getBoundingClientRect
  };
  const document = {
    readyState: 'complete',
    querySelector() { return { querySelectorAll() { return [row]; } }; },
    elementFromPoint(x, y) {
      if (covered) return {};
      return x >= 250 && x <= 280 && y >= 35 && y <= 65 ? button : body;
    }
  };
  const run = script.runInNewContext({
    document, window: { innerWidth: 400, innerHeight: 300 },
    getComputedStyle() { return { visibility: 'visible', display: 'block', pointerEvents: 'auto', opacity: '1' }; }
  });
  return {
    call(kind, id = '123') { return run({ Kind: kind, Id: id }); },
    mountToolbar() { toolbarMounted = true; },
    get clicks() { return clicks; },
    get scrolls() { return scrolls; }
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
assert.deepEqual({ ...point }, { X: 155, Y: 65, ViewWidth: 400, ViewHeight: 300 });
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
