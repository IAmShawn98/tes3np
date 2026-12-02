((request = null) => {
  const list = document.querySelector('[data-list-id="chat-messages"]');
  if (!list || document.readyState === 'loading') return null;

  const rows = list.querySelectorAll('[id^="chat-messages-"]');
  const messageId = row => row.id.match(/^chat-messages-510245417657827363-(\d+)$/)?.[1];

  function emojiSource(image) {
    const url = image?.getAttribute('src') || '';
    const custom = url.match(/^https:\/\/(?:cdn\.discordapp\.com|media\.discordapp\.net)\/emojis\/(\d+)\.(?:png|gif|webp|avif)(?:\?.*)?$/i);
    if (custom) return { id: custom[1], url };
    if (/^(?:https:\/\/discord\.com)?\/assets\/[a-z\d.-]+\.svg(?:\?.*)?$/i.test(url))
      return { id: null, url: new URL(url, 'https://discord.com').href };
    return { id: null, url: null };
  }

  function reactionsFor(row) {
    const reactions = [];
    const buttons = row.querySelectorAll('[class^="reaction_"], [class*=" reaction_"]');
    for (const button of buttons) {
      const count = button.querySelector('[class*="reactionCount_"]');
      const image = button.querySelector('img[alt]');
      const name = image?.alt || button.getAttribute('data-emoji-name');
      const total = Number(count?.textContent.replace(/[\s,]/g, ''));
      if (!name || !Number.isSafeInteger(total) || total < 1) continue;
      const source = emojiSource(image);
      const classes = button.getAttribute('class') || '';
      const burst = classes.includes('burstReaction') || classes.includes('shakeReaction');
      const key = (source.id || name) + (burst ? ':burst' : '');
      const control = button.matches('button, [role="button"]') ? button :
        button.querySelector('button, [role="button"]') ?? button;
      reactions.push({ button: control, value: { Key: key, Name: name, Image: source.url, Count: total,
        Mine: control.getAttribute('aria-pressed') === 'true' || button.getAttribute('aria-pressed') === 'true' ||
          classes.includes('reactionMe_') || (control.getAttribute('class') || '').includes('reactionMe_') } });
    }
    return reactions;
  }

  // A post with no reactions may expose Add Reaction only in its hover toolbar.
  // Resolve a post-local action; never click an arbitrary emoji or another post.
  const addReactionSelectors = [
    '[class^="reactionBtn_"], [class*=" reactionBtn_"], [class*="addReactButton_"]',
    '[aria-label="Add Reaction" i], [aria-label^="Add Reaction " i], [title="Add Reaction" i], ' +
      '[data-list-item-id$="add-reaction"], [data-tooltip-text="Add Reaction" i]'
  ];

  function clickAddReaction(row) {
    for (const selector of addReactionSelectors) {
      for (const candidate of row.querySelectorAll(selector)) {
        const control = candidate.closest('button, [role="button"]') ??
          candidate.querySelector('button, [role="button"]') ?? candidate;
        if (!row.contains(control) || candidate.disabled || control.disabled ||
            candidate.getAttribute('aria-disabled') === 'true' || control.getAttribute('aria-disabled') === 'true' ||
            !control.matches('button, [role="button"]') || !control.getClientRects().length)
          continue;
        const bounds = control.getBoundingClientRect();
        const style = getComputedStyle(control);
        if (bounds.width <= 0 || bounds.height <= 0 || style.visibility !== 'visible' ||
            style.display === 'none' || style.pointerEvents === 'none' || Number(style.opacity) === 0)
          continue;
        const x = (bounds.left + bounds.right) / 2, y = (bounds.top + bounds.bottom) / 2;
        const hit = document.elementFromPoint(x, y);
        if (!hit || !control.contains(hit)) continue;
        control.click();
        return true;
      }
    }
    return false;
  }

  // A first reaction has no inline reaction controls. Find a point on
  // the exact message for the browser's native pointer movement, rather
  // than trying to synthesize React hover events from page JavaScript.
  function positionPickerRow(row) {
    // A long announcement can be taller than the viewport. Centering its
    // body leaves the toolbar at the message's top outside the scrollport.
    row.scrollIntoView({ block: 'start', behavior: 'instant' });
    for (let parent = row.parentElement; parent; parent = parent.parentElement) {
      if (parent.scrollHeight <= parent.clientHeight ||
          !/^(auto|scroll|overlay)$/.test(getComputedStyle(parent).overflowY)) continue;
      // Leave room for the toolbar, which can protrude above the row.
      parent.scrollTop = Math.max(0, parent.scrollTop - 48);
      break;
    }
    return 'positioned';
  }

  function pickerHoverPoint(row) {
    const message = row.querySelector('[class^="message_"], [class*=" message_"]') ?? row;
    for (const target of [message, row]) {
      const bounds = target.getBoundingClientRect();
      const left = Math.max(0, bounds.left), right = Math.min(window.innerWidth, bounds.right);
      const top = Math.max(0, bounds.top), bottom = Math.min(window.innerHeight, bounds.bottom);
      if (right - left < 2 || bottom - top < 2) continue;
      const nearTop = Math.min(24, (bottom - top) / 2);
      for (const dy of [nearTop, (bottom - top) / 2, (bottom - top) * 0.75])
      for (const fx of [0.5, 0.25, 0.75]) {
        const x = left + (right - left) * fx, y = top + dy;
        const hit = document.elementFromPoint(x, y);
        if (hit && row.contains(hit))
          return { X: x, Y: y, ViewWidth: window.innerWidth, ViewHeight: window.innerHeight };
      }
    }
    return null;
  }

  // Count trusted events on this message only; CSS hover alone does not
  // establish that the message component received an enter event.
  const hoverTraceKey = '__tes3npPickerHoverTrace';
  const hoverEvents = ['pointerover', 'pointerenter', 'pointermove', 'mouseover', 'mouseenter', 'mousemove'];
  function beginPickerHoverTrace(row, point) {
    window[hoverTraceKey]?.stop();
    const counts = new Array(hoverEvents.length + 2).fill(0);
    const message = row.querySelector('[class^="message_"], [class*=" message_"]') ?? row;
    function observe(event) {
      if (!event.isTrusted || !row.contains(event.target)) return;
      const index = hoverEvents.indexOf(event.type);
      if (index >= 0) counts[index] = Math.min(100000, counts[index] + 1);
      if (event.type === 'pointerenter' || event.type === 'mouseenter') {
        if (event.target === row) counts[hoverEvents.length]++;
        if (event.target === message) counts[hoverEvents.length + 1]++;
      }
    }
    function stop() {
      for (const type of hoverEvents) document.removeEventListener(type, observe, true);
    }
    for (const type of hoverEvents) document.addEventListener(type, observe, true);
    window[hoverTraceKey] = { row, point, counts, stop };
    window.setTimeout(stop, 3000);
  }

  // The first native move may produce only enter events. Resolve a second
  // distinct point without scrolling or resetting the trace; re-hit-test
  // against the same row after the first move has had time to render.
  function pickerHoverNext(row, point) {
    // Use the coordinates actually dispatched by the host. The selected
    // message can be re-rendered between calls; the trace is observational.
    if (!point || ![point.X, point.Y, point.ViewWidth, point.ViewHeight].every(Number.isFinite))
      return 'invalid-origin';
    if (point.ViewWidth !== window.innerWidth || point.ViewHeight !== window.innerHeight)
      return 'viewport-changed';
    if (point.X < 0 || point.Y < 0 || point.X >= window.innerWidth || point.Y >= window.innerHeight)
      return 'invalid-origin';
    const message = row.querySelector('[class^="message_"], [class*=" message_"]') ?? row;
    // Match the initial resolver's inner-message/row fallback. Do not
    // require the second point to fit a potentially narrow inner element.
    for (const target of [message, row]) {
      const bounds = target.getBoundingClientRect();
      const left = Math.max(0, bounds.left), right = Math.min(window.innerWidth, bounds.right);
      const top = Math.max(0, bounds.top), bottom = Math.min(window.innerHeight, bounds.bottom);
      if (right - left < 2 || bottom - top < 2) continue;
      const points = [[16, 0], [-16, 0], [0, 16], [0, -16], [32, 0], [-32, 0], [0, 32], [0, -32]]
        .map(([dx, dy]) => [point.X + dx, point.Y + dy]);
      points.push([(left + right) / 2, (top + bottom) / 2]);
      for (const fy of [0.1, 0.25, 0.5, 0.75])
        for (const fx of [0.5, 0.25, 0.75])
          points.push([left + (right - left) * fx, top + (bottom - top) * fy]);
      for (const [x, y] of points) {
        if (Math.abs(x - point.X) + Math.abs(y - point.Y) < 8 ||
            x < left || x >= right || y < top || y >= bottom) continue;
        const hit = document.elementFromPoint(x, y);
        if (hit && row.contains(hit))
          return { X: x, Y: y, ViewWidth: window.innerWidth, ViewHeight: window.innerHeight };
      }
    }
    return 'no-safe-point';
  }

  // Read-only failure evidence: fixed numeric fields, no message text, labels,
  // HTML, identifiers, account data or URLs. Never invoke a reaction here.
  function pickerProbe(row) {
    const safe = value => Number.isFinite(value) ? Math.max(-100000, Math.min(100000, Math.round(value))) : -1;
    const bounds = row.getBoundingClientRect();
    const matches = [...new Set(addReactionSelectors.flatMap(selector => [...row.querySelectorAll(selector)]))].slice(0, 64);
    const globalControls = [...new Set(addReactionSelectors.flatMap(selector => [...document.querySelectorAll(selector)].slice(0, 64)))];
    const globalMatches = globalControls.length;
    let otherMessageMatches = 0, unscopedMatches = 0;
    for (const candidate of globalControls) {
      if (row.contains(candidate)) continue;
      const owner = candidate.closest('[id^="chat-messages-"]');
      if (owner && messageId(owner) && owner !== row) otherMessageMatches++;
      else unscopedMatches++;
    }
    const message = row.querySelector('[class^="message_"], [class*=" message_"]') ?? row;
    const trace = window[hoverTraceKey];
    const counts = trace?.row === row ? trace.counts : new Array(hoverEvents.length + 2).fill(0);
    let outsideRow = 0, disabled = 0, notButton = 0, hidden = 0, offscreen = 0, occluded = 0, usable = 0;
    for (const candidate of matches) {
      const control = candidate.closest('button, [role="button"]') ??
        candidate.querySelector('button, [role="button"]') ?? candidate;
      if (!row.contains(control)) { outsideRow++; continue; }
      if (candidate.disabled || control.disabled || candidate.getAttribute('aria-disabled') === 'true' ||
          control.getAttribute('aria-disabled') === 'true') { disabled++; continue; }
      if (!control.matches('button, [role="button"]')) { notButton++; continue; }
      const rect = control.getBoundingClientRect(), css = getComputedStyle(control);
      if (!control.getClientRects().length || rect.width <= 0 || rect.height <= 0 ||
          css.visibility !== 'visible' || css.display === 'none' || css.pointerEvents === 'none' ||
          Number(css.opacity) === 0) { hidden++; continue; }
      const x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
      if (x < 0 || y < 0 || x >= window.innerWidth || y >= window.innerHeight) { offscreen++; continue; }
      const hit = document.elementFromPoint(x, y);
      if (!hit || !control.contains(hit)) { occluded++; continue; }
      usable++;
    }
    const x = (Math.max(0, bounds.left) + Math.min(window.innerWidth, bounds.right)) / 2;
    const y = (Math.max(0, bounds.top) + Math.min(window.innerHeight, bounds.bottom)) / 2;
    const hit = document.elementFromPoint(x, y);
    return [window.innerWidth, window.innerHeight, bounds.left, bounds.top, bounds.right, bounds.bottom,
      Number(row.matches(':hover')), Number(document.hasFocus()), Number(document.visibilityState === 'visible'),
      row.querySelectorAll('button, [role="button"]').length,
      row.querySelectorAll('[class*="buttons_"], [class*="buttonContainer_"], [role="toolbar"]').length,
      row.querySelectorAll('[aria-label*="reaction" i], [title*="reaction" i], [data-list-item-id*="reaction" i]').length,
      globalMatches, matches.length, outsideRow, disabled, notButton, hidden, offscreen, occluded, usable,
      Number(!!hit && row.contains(hit)), otherMessageMatches, unscopedMatches,
      Number(message.matches(':hover')), Number(message === row), ...counts].map(safe);
  }

  if (request) {
    const row = [...rows].find(item => messageId(item) === request.Id);
    if (!row) return 'missing';
    if (request.Kind === 'picker-target') return 'ready';
    if (request.Kind === 'read-reactions') return reactionsFor(row).map(item => item.value);
    if (request.Kind === 'toggle') {
      if (typeof request.Mine !== 'boolean') return 'unavailable';
      const reaction = reactionsFor(row).find(item => item.value.Key === request.Key);
      if ((reaction?.value.Mine ?? false) === request.Mine) return 'already';
      if (!reaction || reaction.button.disabled || reaction.button.getAttribute('aria-disabled') === 'true')
        return 'unavailable';
      reaction.button.click();
      return 'clicked';
    }
    if (request.Kind === 'picker-position') return positionPickerRow(row);
    if (request.Kind === 'picker-probe') return pickerProbe(row);
    if (request.Kind === 'picker-hover') {
      const point = pickerHoverPoint(row);
      if (point) beginPickerHoverTrace(row, point);
      return point;
    }
    if (request.Kind === 'picker-hover-next') return pickerHoverNext(row, request.HoverPoint);
    if (request.Kind === 'picker')
      return clickAddReaction(row) ? 'clicked' : 'unavailable';
    return 'unavailable';
  }

  // Discord can restore its last-read position. Read the live end of the channel.
  const chat = list.closest('[class*="chat_"], main') ?? list.parentElement;
  const jump = chat?.querySelector('[class*="jumpToPresentBar_"] button');
  if (jump) {
    if (window.__tes3npUpdatesJump !== jump) {
      window.__tes3npUpdatesJump = jump;
      jump.click();
    }
    return null;
  }

  const bodySelector = '[id^="message-content-"], [class*="messageContent_"], ' +
    '[class*="embedTitle_"], [class*="embedDescription_"], [class*="embedFieldName_"], [class*="embedFieldValue_"]';
  const updateIntro = /^\s*(?:\d{1,4}[/.\-]\d{1,2}[/.\-]\d{1,4}\s*[-–—:]?\s*)?server\s+update\s+notes[ \t]*:?[ \t]*(?:\r?\n|$)/i;

  function removeUpdateIntro(blocks) {
    // An intro can cross formatting runs or wrap at a Discord line break.
    const opening = blocks.slice(0, 3).map(block => block.Runs.map(run => run.Text).join('')).join('\n');
    let remaining = opening.match(updateIntro)?.[0].length || 0;
    while (remaining > 0 && blocks.length) {
      const block = blocks[0];
      for (const run of block.Runs) {
        const count = Math.min(remaining, run.Text.length);
        run.Text = run.Text.slice(count);
        remaining -= count;
      }
      block.Runs = block.Runs.filter(run => run.Text.length > 0);
      if (block.Runs.some(run => run.Text.trim())) return;
      blocks.shift();
      remaining--; // The separator added between blocks in "opening".
    }
  }

  function readBlocks(roots) {
    const blocks = [];
    let runs = [], style = '', number = 0, remaining = 3800;
    const flush = () => {
      if (runs.some(run => run.Text.trim())) blocks.push({ Style: style, Number: number, Runs: runs });
      runs = [];
    };
    const append = (text, bold) => {
      text = text.slice(0, remaining);
      if (!text) return;
      remaining -= text.length;
      const previous = runs.at(-1);
      if (previous?.Bold === bold) previous.Text += text;
      else runs.push({ Text: text, Bold: bold });
    };
    const visit = (node, bold = false) => {
      if (remaining <= 0) return;
      if (node.nodeType === 3) {
        append(node.textContent, bold);
        return;
      }
      if (node.nodeType !== 1) return;
      const tag = node.tagName;
      const classes = node.getAttribute('class') || '';
      // The DOM can contain hidden list separators that the Discord UI never paints.
      if (node.hasAttribute('hidden') || /visually[-_]?hidden|hidden[-_]?visually|screen[-_]?reader[-_]?only|\bsr-only\b/i.test(classes))
        return;
      if (!node.firstElementChild && node.textContent.trim() === ',') {
        const css = window.getComputedStyle(node);
        const bounds = node.getBoundingClientRect();
        if (css.display === 'none' || css.visibility === 'hidden' || css.visibility === 'collapse' ||
            css.opacity === '0' || (bounds.width <= 1 && bounds.height <= 1))
          return;
      }
      if (tag === 'BR') {
        flush();
        return;
      }
      if (tag === 'IMG') {
        if (classes.includes('emoji')) append(node.alt || '', bold);
        return;
      }
      const previousStyle = style, previousNumber = number;
      const heading = /^H[1-6]$/.test(tag) || classes.includes('embedTitle_') || classes.includes('embedFieldName_');
      const block = heading || ['P', 'DIV', 'LI', 'UL', 'OL', 'PRE', 'BLOCKQUOTE'].includes(tag);
      if (block) flush();
      if (heading) style = 'heading';
      if (tag === 'LI') {
        const parent = node.parentElement;
        style = parent?.tagName === 'OL' ? 'number' : 'bullet';
        if (style === 'number') number = [...parent.children].indexOf(node) + (Number(parent.getAttribute('start')) || 1);
      }
      for (const child of node.childNodes) visit(child, bold || tag === 'STRONG' || tag === 'B');
      if (block) {
        flush();
        style = previousStyle;
        number = previousNumber;
      }
    };
    for (const root of roots) {
      visit(root);
      flush();
    }
    return blocks;
  }

  function trimBlockEdges({ Runs: runs }) {
    // Keep inline formatting and spacing while removing blank lines at block edges.
    while (!runs[0].Text.trim()) runs.shift();
    while (!runs.at(-1).Text.trim()) runs.pop();
    runs[0].Text = runs[0].Text.trimStart();
    runs.at(-1).Text = runs.at(-1).Text.trimEnd();
  }

  const updates = [];
  if (!rows.length) return null;
  for (const row of rows) {
    const id = messageId(row);
    if (!id) continue;
    const roots = [...row.querySelectorAll(bodySelector)]
      .filter(node => !node.parentElement?.closest(bodySelector));
    const blocks = readBlocks(roots);
    removeUpdateIntro(blocks);
    if (blocks.length) {
      for (const block of blocks) trimBlockEdges(block);
      updates.push({ Id: id, Blocks: blocks, Reactions: reactionsFor(row).map(item => item.value) });
    }
  }
  return updates.slice(-12);
})
