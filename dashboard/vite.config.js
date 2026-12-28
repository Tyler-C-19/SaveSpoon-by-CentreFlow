import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  server: { port: 5173, strictPort: true },
  // Loaded only when an admin exports a PDF; bundled up front so the dev server doesn't reload mid-export.
  optimizeDeps: { include: ['jspdf', 'jspdf-autotable'] },
})
