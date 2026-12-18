// Yonetim ve AI uclari icin istemci yetkilendirme yardimcisi.
const TOKEN_KEY_PREFIX = 'serviq_admin_token_'
const SESSION_KEY = 'sofra_admin_auth'

// Giris bu cihazda 30 gun hatirlanir (kasa/garson ekrani kapanip acilinca sifre tekrar sorulmaz).
// Cikis Yap ile hemen silinir. Eski surumden kalan sekme oturumlari da okunur.
const REMEMBER_MS = 30 * 24 * 60 * 60 * 1000
const AUTH_PREFIXES = ['sofra_admin_auth', 'sofra_staff_auth_', 'serviq_admin_token_', 'serviq_active_token']

export function authGet(key) {
  try {
    const raw = localStorage.getItem(key)
    if (raw) {
      const item = JSON.parse(raw)
      if (item && typeof item === 'object' && item.exp > Date.now()) return item.v
      localStorage.removeItem(key)
    }
  } catch {}
  try { return sessionStorage.getItem(key) } catch { return null }
}

export function authSet(key, value) {
  try {
    if (value === null || value === undefined) {
      localStorage.removeItem(key)
      sessionStorage.removeItem(key)
    } else {
      localStorage.setItem(key, JSON.stringify({ v: String(value), exp: Date.now() + REMEMBER_MS }))
    }
  } catch {}
}

export function clearAllAuth() {
  try {
    for (const store of [localStorage, sessionStorage]) {
      Object.keys(store).filter((k) => AUTH_PREFIXES.some((p) => k.startsWith(p))).forEach((k) => store.removeItem(k))
    }
  } catch {}
}

export function getAdminToken(bizId) {
  if (!bizId) return ''
  try {
    return authGet(`${TOKEN_KEY_PREFIX}${bizId}`) || ''
  } catch {
    return ''
  }
}

export function setAdminToken(bizId, token) {
  if (!bizId) return
  try {
    if (token) {
      authSet(`${TOKEN_KEY_PREFIX}${bizId}`, token)
      authSet('serviq_active_token', token)
    } else {
      authSet(`${TOKEN_KEY_PREFIX}${bizId}`, null)
    }
  } catch {}
}

export function getAiAuthHeaders(bizId) {
  const headers = {
    'Content-Type': 'application/json',
  }
  if (bizId) {
    headers['x-serviq-biz'] = bizId
  }

  const token = getAdminToken(bizId)
  if (token) {
    headers['Authorization'] = `Bearer ${token}`
  } else {
    // Geriye donuk uyumluluk: Oturum sifresi varsa x-serviq-pin olarak gonder
    try {
      const auth = authGet(SESSION_KEY) || ''
      if (auth.startsWith(`${bizId}:`) && auth !== `${bizId}:ok`) {
        const pin = auth.slice(bizId.length + 1)
        if (pin) headers['x-serviq-pin'] = pin
      }
    } catch {}
  }

  return headers
}
