import { defineConfig } from 'vite';
import path from 'node:path';

export default defineConfig({
  resolve: {
    alias: {
      '@shared': path.resolve(__dirname, 'shared'),
    },
  },
  build: {
    lib: {
      entry: path.resolve(__dirname, 'shared/coreEntry.ts'),
      name: 'YohakuCore',
      formats: ['iife'],
      fileName: () => 'yohaku-core-logic.js',
    },
    outDir: path.resolve(__dirname, 'dist/shared'),
    emptyOutDir: true,
    target: 'es2022',
    minify: false,
    sourcemap: false,
  },
});
