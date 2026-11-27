function mathHTML(text, displayMode) {
  return katex.renderToString(text, {displayMode, throwOnError: false, trust: false, strict: 'warn', maxExpand: 500, maxSize: 20});
}
marked.use({extensions: [
  {name: 'blockMath', level: 'block', start: src => src.indexOf('$$'), tokenizer(src) {
    const match = /^\$\$\s*\n?([\s\S]+?)\n?\$\$(?:\n|$)/.exec(src);
    if (match) return {type: 'blockMath', raw: match[0], text: match[1]};
  }, renderer(token) {return mathHTML(token.text, true);}},
  {name: 'inlineMath', level: 'inline', start: src => src.indexOf('$'), tokenizer(src) {
    const match = /^\$(?!\$)((?:\\.|[^$\n])+?)\$(?!\$)/.exec(src);
    if (match) return {type: 'inlineMath', raw: match[0], text: match[1]};
  }, renderer(token) {return mathHTML(token.text, false);}}
]});
let checklistControls = [];
let checklistGeneration;
const noteImageURL = /^notchtodo-image:\/\/local\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
DOMPurify.addHook('uponSanitizeAttribute', (node, attribute) => {
  if (node.tagName === 'IMG' && attribute.attrName === 'src' && noteImageURL.test(attribute.attrValue)) {
    attribute.forceKeepAttr = true;
  }
});

window.renderNote = (source, anchorPrefix, states, fallbackLabel, generation) => {
  const html = marked.parse(source, {gfm: true, breaks: true});
  const content = document.getElementById('content');
  content.innerHTML = DOMPurify.sanitize(html, {
    USE_PROFILES: {html: true, mathMl: true, svg: true},
    FORBID_TAGS: ['script','iframe','object','embed','form','style'],
    FORBID_ATTR: ['srcset']
  });
  for (const image of content.querySelectorAll('img[src]')) {
    const source = image.getAttribute('src');
    if (!noteImageURL.test(source)) continue;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'note-image';
    image.loading = 'lazy';
    image.replaceWith(button);
    button.append(image);
    button.addEventListener('click', event => {
      event.preventDefault();
      window.webkit.messageHandlers.noteImageOpen.postMessage({generation, source});
    });
  }
  checklistControls = [];
  checklistGeneration = generation;
  if (!anchorPrefix) return;
  for (const anchor of content.querySelectorAll('a[href]')) {
    const href = anchor.getAttribute('href');
    if (!href.startsWith('#' + anchorPrefix)) continue;
    const indexText = href.slice(anchorPrefix.length + 1);
    const index = Number(indexText);
    const item = anchor.closest('li');
    if (!item || String(index) !== indexText || typeof states[index] !== 'boolean') continue;

    const input = document.createElement('input');
    input.type = 'checkbox';
    input.className = 'checklist-control';
    input.checked = states[index];
    anchor.replaceWith(input);
    item.classList.add('checklist-item');
    const label = item.cloneNode(true);
    label.querySelectorAll('ul, ol, [aria-hidden="true"]').forEach(element => element.remove());
    input.setAttribute('aria-label', label.textContent.trim() || fallbackLabel);
    input.addEventListener('change', () => {
      window.webkit.messageHandlers.checklistChange.postMessage({generation, index, checked: input.checked});
    });
    checklistControls[index] = input;
  }
};

window.syncChecklist = (states, generation) => {
  if (generation === checklistGeneration) {
    checklistControls.forEach((input, index) => { input.checked = states[index]; });
  }
};
