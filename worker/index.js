// Cloudflare Worker giriş noktası.
// netlify/functions altındaki mevcut fonksiyonlar değiştirilmeden burada çalıştırılır:
// gelen istek Netlify'ın "event" biçimine çevrilir, dönen cevap normal bir Response'a çevrilir.
import process from 'node:process'
import generateImage from '../netlify/functions/generate-image.js'
import scanMenu from '../netlify/functions/scan-menu.js'
import suggestNutrition from '../netlify/functions/suggest-nutrition.js'
import translateMenu from '../netlify/functions/translate-menu.js'
import verifyAdmin from '../netlify/functions/verify-admin.js'

const functions = {
  'generate-image': generateImage.handler,
  'scan-menu': scanMenu.handler,
  'suggest-nutrition': suggestNutrition.handler,
  'translate-menu': translateMenu.handler,
  'verify-admin': verifyAdmin.handler,
}

// netlify.toml'daki 200 yönlendirmelerinin karşılığı: adres değişmeden bu sayfalar gösterilir.
const pageRewrites = {
  '/': '/ana-sayfa.dc.html',
  '/ozellikler': '/ozellikler.dc.html',
  '/iletisim': '/iletisim.dc.html',
}

const NO_CACHE = {
  'Cache-Control': 'no-cache, no-store, must-revalidate',
  Pragma: 'no-cache',
  Expires: '0',
}

function functionName(pathname) {
  if (pathname.startsWith('/api/')) return pathname.slice('/api/'.length)
  if (pathname.startsWith('/.netlify/functions/')) return pathname.slice('/.netlify/functions/'.length)
  return null
}

// Cloudflare'deki gizli değişkenleri fonksiyonların okuduğu process.env'e aktarır.
function loadEnv(env) {
  for (const [key, value] of Object.entries(env)) {
    if (typeof value === 'string') process.env[key] = value
  }
}

async function toEvent(request, url) {
  const headers = {}
  for (const [key, value] of request.headers) headers[key.toLowerCase()] = value
  // Sitenin kendi adresinden gelen istekler (ör. *.workers.dev önizlemesi) aynı kaynak sayılır.
  if (headers.origin) {
    try {
      if (new URL(headers.origin).host === url.host) delete headers.origin
    } catch {}
  }
  if (!headers['x-forwarded-for'] && headers['cf-connecting-ip']) headers['x-forwarded-for'] = headers['cf-connecting-ip']
  return {
    httpMethod: request.method,
    path: url.pathname,
    headers,
    queryStringParameters: Object.fromEntries(url.searchParams),
    body: ['GET', 'HEAD', 'OPTIONS'].includes(request.method) ? null : await request.text(),
    isBase64Encoded: false,
  }
}

function toResponse(result) {
  if (!result) return new Response(null, { status: 204 })
  return new Response(result.body ?? null, { status: result.statusCode || 200, headers: result.headers || {} })
}

async function servePage(request, env, url, target) {
  const assetUrl = new URL(target, url)
  const res = await env.ASSETS.fetch(new Request(assetUrl, request))
  const out = new Response(res.body, res)
  for (const [k, v] of Object.entries(NO_CACHE)) out.headers.set(k, v)
  return out
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url)

    const name = functionName(url.pathname)
    if (name !== null) {
      const handler = Object.hasOwn(functions, name) ? functions[name] : null
      if (!handler) return new Response(JSON.stringify({ error: 'Bulunamadi' }), { status: 404, headers: { 'Content-Type': 'application/json' } })
      loadEnv(env)
      try {
        return toResponse(await handler(await toEvent(request, url)))
      } catch (error) {
        console.error(name, error?.message || error)
        return new Response(JSON.stringify({ error: 'Sunucu hatasi' }), { status: 500, headers: { 'Content-Type': 'application/json' } })
      }
    }

    // Windows kurulum betigi: irm https://serviq.com.tr/kur.ps1 | iex
    if (url.pathname === '/kur' || url.pathname === '/kur.ps1') {
      const res = await env.ASSETS.fetch(new Request(new URL('/kur.ps1', url), request))
      if (res.ok) {
        const out = new Response(res.body, res)
        out.headers.set('Content-Type', 'text/plain; charset=utf-8')
        for (const [k, v] of Object.entries(NO_CACHE)) out.headers.set(k, v)
        return out
      }
    }
    const rewrite = pageRewrites[url.pathname]
    if (rewrite) return servePage(request, env, url, rewrite)

    // Uygulama sayfaları (/menu, /kasa, /garson, /yonetim …) index.html'e düşer.
    // Netlify'daki gibi HTML asla önbelleğe alınmasın; cihazlar yeni sürümü hemen görsün.
    const res = await env.ASSETS.fetch(request)
    if (!(res.headers.get('content-type') || '').includes('text/html')) return res
    const out = new Response(res.body, res)
    for (const [k, v] of Object.entries(NO_CACHE)) out.headers.set(k, v)
    return out
  },
}
