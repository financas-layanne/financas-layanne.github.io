import { defineConfig } from 'vite';
import { VitePWA } from 'vite-plugin-pwa';

// GitHub Pages da organizacao: o app oficial fica na raiz
// (https://financas-layanne.github.io/) e o ambiente de testes (ESPECIFICACAO.md
// 14.40) em /teste/, apontando para o projeto Supabase de testes. O dev server
// local continua na raiz.
const ambienteTeste = process.env.VITE_AMBIENTE === 'teste';
const basePublicado = process.env.BASE_PATH ?? '/';

export default defineConfig(({ command }) => ({
  base: command === 'build' ? basePublicado : '/',
  plugins: [
    VitePWA({
      registerType: 'autoUpdate',
      includeAssets: ['favicon.ico', 'icone.svg', 'apple-touch-icon-180x180.png'],
      workbox: {
        // O service worker do endereco principal (escopo /) cobre tambem
        // /teste/; sem isto ele responderia as navegacoes do teste com o
        // index.html principal. Com e sem a barra final (/teste e /teste/).
        navigateFallbackDenylist: ambienteTeste ? [] : [/^\/teste(\/|$)/],
        // Notificacoes e numero no icone (ESPECIFICACAO.md 14.39).
        importScripts: ['push-sw.js'],
      },
      manifest: {
        // id fixo: o Android/Chrome trata como o mesmo app mesmo se o
        // start_url mudar. O teste tem id proprio.
        id: ambienteTeste ? '/teste/' : '/',
        name: ambienteTeste ? 'Finanças TESTE' : 'Finanças',
        short_name: ambienteTeste ? 'Fin TESTE' : 'Finanças',
        description: 'Controle financeiro pessoal',
        lang: 'pt-BR',
        start_url: '.',
        scope: '.',
        display: 'standalone',
        orientation: 'portrait',
        background_color: '#0f1115',
        theme_color: '#0f1115',
        categories: ['finance', 'productivity'],
        icons: [
          { src: 'pwa-64x64.png', sizes: '64x64', type: 'image/png' },
          { src: 'pwa-192x192.png', sizes: '192x192', type: 'image/png' },
          { src: 'pwa-512x512.png', sizes: '512x512', type: 'image/png' },
          { src: 'maskable-icon-512x512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
        // Atalhos ao segurar o icone (Android).
        shortcuts: [
          { name: 'Lançar', short_name: 'Lançar', url: './#/', icons: [{ src: 'pwa-192x192.png', sizes: '192x192' }] },
          { name: 'Revisar', short_name: 'Revisar', url: './#/revisar', icons: [{ src: 'pwa-192x192.png', sizes: '192x192' }] },
          { name: 'Resumo', short_name: 'Resumo', url: './#/resumo', icons: [{ src: 'pwa-192x192.png', sizes: '192x192' }] },
        ],
      },
    }),
  ],
}));
