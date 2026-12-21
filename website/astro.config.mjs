// @ts-check
import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://comms.pango-coach.app',
  output: 'static',
  compressHTML: true,
  build: {
    inlineStylesheets: 'auto',
  },
  vite: {
    build: {
      cssMinify: true,
    },
  },
});
