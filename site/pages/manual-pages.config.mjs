import { defineConfig } from 'astro/config';
import tailwind from '@astrojs/tailwind';
import mdx from '@astrojs/mdx';
import rehypePrefix from './rehype-prefix.mjs';

// GitHub Pages build: manual only, served at https://fakerocket543.github.io/yabomish/
// Run from site/: npm run build:pages
export default defineConfig({
  srcDir: './pages-src',
  publicDir: './public',
  outDir: './dist-pages',
  site: 'https://fakerocket543.github.io',
  base: '/yabomish/',
  integrations: [tailwind(), mdx()],
  markdown: {
    rehypePlugins: [[rehypePrefix, { base: '/yabomish/' }]],
  },
});
