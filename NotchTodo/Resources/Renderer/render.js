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
window.renderNote = source => {
  const html = marked.parse(source, {gfm: true, breaks: true});
  document.getElementById('content').innerHTML = DOMPurify.sanitize(html, {
    USE_PROFILES: {html: true, mathMl: true, svg: true},
    FORBID_TAGS: ['script','iframe','object','embed','form','style'],
    FORBID_ATTR: ['srcset']
  });
};
