const CACHE = "toilet-v24";
const ASSETS = ["./", "index.html", "manifest.webmanifest", "icon-192.png", "icon-512.png", "apple-touch-icon.png", "toilets.json"];
// Leaflet 版本固定，一併快取，之後開啟不用再等 CDN
const CDN = [
  "https://unpkg.com/leaflet@1.9.4/dist/leaflet.css",
  "https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"
];

self.addEventListener("install", (e) => {
  e.waitUntil(
    caches.open(CACHE).then((c) =>
      // cache:"reload" 繞過 HTTP 快取，確保新版檔案真的進新快取；
      // 單一檔案失敗不擋整個安裝
      Promise.allSettled(
        ASSETS.concat(CDN).map((u) => c.add(new Request(u, { cache: "reload" })))
      )
    ).then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET") return;

  // Leaflet CDN：cache-first（版本固定，不會變）
  if (url.origin === "https://unpkg.com") {
    e.respondWith(
      caches.match(e.request).then((cached) =>
        cached ||
        fetch(e.request).then((res) => {
          if (res.ok) {
            const copy = res.clone();
            caches.open(CACHE).then((c) => c.put(e.request, copy));
          }
          return res;
        })
      )
    );
    return;
  }
  // 地圖圖磚等其他跨來源：交給瀏覽器，不快取
  if (url.origin !== self.location.origin) return;

  const isPage = e.request.mode === "navigate" || url.pathname.endsWith("/") || url.pathname.endsWith("index.html");
  if (isPage) {
    // 頁面：cache-first 立刻開，背景抓新版存起來，下次開啟就是新版
    e.respondWith(
      caches.match("index.html").then((cached) => {
        const network = fetch(new Request("index.html", { cache: "reload" }))
          .then((res) => {
            if (res.ok) {
              const copy = res.clone();
              caches.open(CACHE).then((c) => c.put("index.html", copy));
            }
            return res;
          })
          .catch(() => cached);
        return cached || network;
      })
    );
    return;
  }
  // 資料與圖示：cache-first，不背景重抓（省流量、開啟更快）；
  // 資料更新時靠 CACHE 版本號一起換新
  e.respondWith(
    caches.match(e.request).then((cached) =>
      cached ||
      fetch(e.request).then((res) => {
        if (res.ok) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put(e.request, copy));
        }
        return res;
      })
    )
  );
});
