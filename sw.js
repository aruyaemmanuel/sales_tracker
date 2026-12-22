// Keeps the app opening offline. Network first, falls back to the last cached copy.
const C = "sales-tracker-v1";
self.addEventListener("install", e => e.waitUntil(
  caches.open(C).then(c => c.addAll(["./", "index.html", "config.js", "manifest.webmanifest", "icon.svg"])).then(() => self.skipWaiting())));
self.addEventListener("activate", e => e.waitUntil(
  caches.keys().then(k => Promise.all(k.filter(x => x !== C).map(x => caches.delete(x)))).then(() => self.clients.claim())));
self.addEventListener("fetch", e => {
  const r = e.request, u = new URL(r.url);
  if (r.method !== "GET" || u.hostname.endsWith("supabase.co")) return;   // data calls are never cached
  e.respondWith(fetch(r).then(res => {
    if (res.ok || res.type === "opaque") { const cp = res.clone(); caches.open(C).then(c => c.put(r, cp)); }
    return res;
  }).catch(() => caches.match(r).then(m => m || caches.match("index.html"))));
});
