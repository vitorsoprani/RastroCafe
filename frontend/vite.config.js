import { defineConfig } from 'vite';

export default defineConfig({
  base: './',
  build: {
    outDir: '../docs',
    emptyOutDir: true,
  },
  server: {
    fs: {
      // Permite importar o WarehouseLedger.json da pasta ../out do Foundry
      allow: ['..'],
    },
  },
});
