(() => {
  // Scope to the actual Discord editor marked by our composer layout.
  // Never return draft text, and never modify the live editor.
  const editors = document.querySelectorAll('[data-tes3np-composer-editor][contenteditable="true"]');
  if (editors.length !== 1) return false;
  const editor = editors[0];
  if (!editor.isConnected || editor.closest('[aria-disabled="true"], [aria-hidden="true"], [inert]'))
    return false;
  if (document.hasFocus() && editor.contains(document.activeElement)) return false;
  const copy = editor.cloneNode(true);
  // Slate uses placeholder and zero-width nodes in an otherwise empty editor.
  for (const node of copy.querySelectorAll('[data-slate-placeholder="true"], [class*="placeholder_"]'))
    node.remove();
  // Multiple empty lines can be intentional input rather than the single
  // empty Slate paragraph. Do not mistake a multiline draft for a blank box.
  if (copy.querySelectorAll('[data-slate-node="element"]').length > 1 ||
      copy.querySelectorAll('br').length > 1) return false;
  for (const node of copy.querySelectorAll('[data-slate-zero-width]')) {
    if ((node.textContent ?? '').replace(/[\uFEFF\u200B\r\n]/g, '').length !== 0 ||
        node.querySelector('img, svg, [data-slate-void], [contenteditable="false"]')) return false;
    node.remove();
  }
  // Preserve even whitespace-only input; mentions and custom emoji can
  // have a non-text representation.
  if ((copy.textContent ?? '').length !== 0) return false;
  return !copy.querySelector('img, svg, [data-slate-void], [contenteditable="false"], [data-emoji-id], [data-mention-id]');
})();
