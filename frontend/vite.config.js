import { defineConfig } from 'vite';

export default defineConfig({
  server: {
    fs: {
      // Permite importar o WarehouseLedger.json da pasta ../out do Foundry
      allow: ['..'],
    },
  },
});
