// Filled by package_web.py with the digest and byte length of this release.
const digest = '__BUNDLE_SHA256__';
const release = '__OFFLINE_RELEASE__';
const downloadSize = __BUNDLE_BYTES__;
const scope = self.registration.scope;
const prefix = 'simplemoney-offline:' + scope + ':';
const cacheName = prefix + release;
let progress;
let lastReport = 0;

function report(phase, fraction) {
  const percent = Math.min(100, Math.floor(fraction * 100));
  if (progress?.phase === phase && progress.percent === percent) return;
  progress = { type: 'offline-progress', phase, percent };
  if (percent < 100 && performance.now() - lastReport < 120) return;
  lastReport = performance.now();
  const message = progress;
  self.clients.matchAll({ includeUncontrolled: true, type: 'window' })
    .then(clients => clients.forEach(client => client.postMessage(message)));
}

self.addEventListener('message', event => {
  if (event.data?.type !== 'get-offline-progress') return;
  if (progress) event.source?.postMessage(progress);
  if (self.registration.active?.state === 'activated' &&
      self.registration.active.scriptURL === self.location.href &&
      !self.registration.installing && !self.registration.waiting) {
    event.waitUntil(self.clients.claim());
  }
});

async function install() {
  const response = await fetch(new URL('offline-' + digest + '.gz', scope));
  if (!response.ok) throw new Error('Offline download failed');
  const reader = response.body.getReader();
  const chunks = [];
  let received = 0;
  report('download', 0);
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    received += value.byteLength;
    report('download', received / downloadSize);
  }
  const archive = new Blob(chunks);
  const hash = await crypto.subtle.digest('SHA-256', await archive.arrayBuffer());
  if (Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, '0')).join('') !== digest) {
    throw new Error('Incomplete offline bundle');
  }
  report('save', 0);
  const unpacked = archive.stream().pipeThrough(new DecompressionStream('gzip'));
  const form = await new Response(unpacked, {
    headers: { 'Content-Type': 'multipart/form-data; boundary=SimpleMoneyOfflineBundle' },
  }).formData();
  const entries = Array.from(form.entries());
  const cache = await caches.open(cacheName);
  const index = await fetch(new URL('index.html?offline=' + release, scope), { cache: 'reload' });
  if (!index.ok || !index.headers.get('Content-Type')?.includes('text/html')) {
    throw new Error('Could not cache the app entry page');
  }
  const html = await index.text();
  if (!html.includes('name="simplemoney-release" content="' + release + '"')) {
    throw new Error('The entry page belongs to another release');
  }
  // Cloudflare redirects /index.html to /. A navigation request uses
  // redirect mode "manual", so Chrome rejects a cached, already-redirected
  // response. Store the final HTML as a fresh response with no redirect.
  const headers = new Headers(index.headers);
  headers.delete('Content-Encoding');
  headers.delete('Content-Length');
  await cache.put(new URL('index.html', scope), new Response(html, { headers }));
  for (let i = 0; i < entries.length; i += 16) {
    await Promise.all(entries.slice(i, i + 16).map(([path, file]) => {
      return cache.put(new URL(path, scope), new Response(file, {
        headers: { 'Content-Type': file.type },
      }));
    }));
    report('save', Math.min(i + 16, entries.length) / entries.length);
  }
  // Replace the legacy Flutter worker on the first install. Subsequent
  // updates activate after the tabs using the previous release close.
  if (self.registration.active?.scriptURL !== self.location.href) await self.skipWaiting();
}

self.addEventListener('install', event => {
  event.waitUntil(install().catch(async error => {
    await caches.delete(cacheName);
    throw error;
  }));
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const name of await caches.keys()) {
      if (name.startsWith(prefix) && name !== cacheName) await caches.delete(name);
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', event => {
  const request = event.request;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin ||
      !url.href.startsWith(scope) || request.headers.has('Authorization') ||
      request.headers.has('Range')) return;
  const key = request.mode === 'navigate' && url.pathname === new URL(scope).pathname
    ? new URL('index.html', scope).href : url.origin + url.pathname;
  event.respondWith((async () => {
    const cache = await caches.open(cacheName);
    return await cache.match(key) || fetch(request);
  })());
});
