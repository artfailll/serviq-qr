#!/usr/bin/env node
// Kurulumdan once isletme kodunun canli sistemde kullanilip kullanilmadigini soyler.
// Cikti: VAR | YOK | HATA (baglanti sorunu). Hicbir veriyi degistirmez.
const path = require('node:path')
require('dotenv').config({ path: process.env.SERVIQ_ENV_FILE || path.join(__dirname, '..', '.env'), quiet: true })

async function main() {
  const id = String(process.argv[2] || '').trim()
  const db = String(process.env.VITE_FIREBASE_DATABASE_URL || '').replace(/\/$/, '')
  if (!id || !db.startsWith('https://')) return 'HATA'
  const url = `${db}/businesses/${encodeURIComponent(id)}.json?shallow=true`
  const res = await fetch(url, { signal: AbortSignal.timeout(10000) })
  if (!res.ok) return 'HATA'
  return (await res.json()) === null ? 'YOK' : 'VAR'
}

main().then((r) => console.log(r), () => console.log('HATA'))
