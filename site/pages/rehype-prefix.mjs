// Prefix root-absolute links in manual markdown for the GitHub Pages build
// (site is served under /yabomish/, while the main site uses /manual/ and /images/).
export default function rehypePrefix(options = {}) {
  const base = options.base || '/yabomish/';
  const baseNoSlash = base.replace(/\/$/, '');
  const rewrite = (url) => {
    if (typeof url !== 'string') return url;
    if (url === '/manual' || url === '/manual/') return base;
    if (url.startsWith('/manual/')) return base + url.slice('/manual/'.length);
    if (url.startsWith('/images/')) return baseNoSlash + url;
    return url;
  };
  const walk = (node) => {
    if (node && node.type === 'element') {
      const props = node.properties || (node.properties = {});
      if (node.tagName === 'a' && typeof props.href === 'string') props.href = rewrite(props.href);
      if (node.tagName === 'img' && typeof props.src === 'string') props.src = rewrite(props.src);
    }
    if (node && Array.isArray(node.children)) node.children.forEach(walk);
  };
  return (tree) => walk(tree);
}
