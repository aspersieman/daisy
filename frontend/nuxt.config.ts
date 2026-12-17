import { resolve } from 'node:path'

export default defineNuxtConfig({
  compatibilityDate: '2025-07-15',
  ssr: false,
  devtools: { enabled: false },
  css: ['~/assets/main.css'],
  nitro: { output: { publicDir: resolve('../backend/ui/dist') } },
  app: {
    head: {
      title: 'Daisy',
      meta: [{ name: 'theme-color', content: '#426b58' }, { name: 'viewport', content: 'width=device-width, initial-scale=1' }],
      link: [{ rel: 'manifest', href: '/manifest.webmanifest' }, { rel: 'icon', href: '/icon.svg', type: 'image/svg+xml' }]
    }
  }
})
