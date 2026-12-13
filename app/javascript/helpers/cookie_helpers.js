const A_YEAR = 60 * 60 * 24 * 365

export function getCookie(name) {
  const cookie = document.cookie.split("; ").find(pair => pair.startsWith(`${name}=`))
  return cookie && decodeURIComponent(cookie.slice(name.length + 1))
}

export function setCookie(name, value) {
  document.cookie = `${name}=${encodeURIComponent(value)}; path=/; max-age=${A_YEAR}; samesite=lax`
}

export function deleteCookie(name) {
  document.cookie = `${name}=; path=/; max-age=0; samesite=lax`
}
