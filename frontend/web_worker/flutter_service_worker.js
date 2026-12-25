// Copyright 2014 The Flutter Authors. All rights reserved. Use of this source code is governed
// by a BSD-style license (Flutter's LICENSE).
// Our service worker: Flutter 3.38.10's (packages/flutter_tools/lib/src/web/file_generators/js/
// flutter_service_worker.js), kept since Flutter 3.41 ships one that removes itself
// (flutter/flutter#156910). web_worker/fill.cjs writes it into each build with that build's files.
// Changed from Flutter's: the install (what it downloads, `needed`; `no-cache` for `reload`; TEMP
// emptied first; the plain file for a compressed one that fails), `keep`, `heldSmall`, `refused`,
// `browsersOwn`, and that a fetch's `cache.put` is waited for.
'use strict';
const MANIFEST = 'flutter-app-manifest';
const TEMP = 'flutter-temp-cache';
const CACHE_NAME = 'flutter-app-cache';

const RESOURCES = $$RESOURCES_MAP;
// The application shell files that are downloaded before a service worker can
// start.
const CORE = $$CORE_LIST;

// A deploy is two builds, WebAssembly and JavaScript, and a phone runs one. The page notes
// which (web/flutter_bootstrap.js, `mvNoteBuild`); an install, which the first open after a
// deploy waits for, leaves the other's code out. Not known: both. Code left out and asked for
// after all is fetched and kept then, as any file below.
const RAN_BUILD = 'mv-ran-build';
const WASM_CODE = ['main.dart.wasm.br', 'main.dart.wasm', 'main.dart.mjs'];
const JS_CODE = ['main.dart.js'];
async function needed() {
  let ran;
  try {
    ran = await (await caches.match('/' + RAN_BUILD, {cacheName: RAN_BUILD})).text();
  } catch (e) {}
  const other = ran === 'js' ? WASM_CODE
    : ran === 'wasm' && CORE.includes('main.dart.mjs') ? JS_CODE : [];
  const files = CORE.filter((file) => !other.includes(file));
  const held = await Promise.all(files.map(heldPlain));
  return files.filter((_, i) => !held[i]);
}
// This phone holds the plain file of a compressed one, and this deploy left it as it was:
// `activate` keeps it and the page uses it, so the compressed one would be a second copy.
async function heldPlain(file) {
  if (!file.endsWith('.wasm.br')) return false;
  const plain = file.slice(0, -3);
  try {
    const before = await (await caches.match('manifest', {cacheName: MANIFEST})).json();
    return before[plain] === RESOURCES[plain] && Boolean(await caches.match(plain, {cacheName: CACHE_NAME}));
  } catch (e) {
    return false;
  }
}

// During install, the TEMP cache is populated with the application shell files.
self.addEventListener("install", (event) => {
  self.skipWaiting();
  return event.waitUntil(
    // Emptied first: an earlier install that never activated may have left code this one leaves
    // out, and `activate` keeps whatever is here as this build's.
    Promise.all([caches.delete(TEMP).then(() => caches.open(TEMP)), needed()]).then(async ([cache, needs]) => {
      const had = await Promise.all(needs.map((file) => takeOwn(cache, file)));
      const files = needs.filter((_, i) => !had[i]);
      // no-cache: the server is always asked, and a file the browser already holds
      // unchanged (a first visit has just loaded the app) is not sent again.
      const from = (file) => new Request(file, {'cache': 'no-cache'});
      const small = files.filter((file) => file.endsWith('.wasm.br'));
      // A compressed file that cannot be had: the plain one in its place. Any other: no install.
      return Promise.all([
        ...small.map((file) => cache.add(from(file)).catch(() => cache.add(from(file.slice(0, -3))))),
        cache.addAll(files.filter((file) => !small.includes(file)).map(from)),
      ]);
    })
  );
});
// Asked of the server again, even an unchanged file gets a new time in the browser's cache, and
// Chrome drops the compiled code it saved with the old one (`browsersOwn`).
async function takeOwn(cache, file) {
  try {
    const own = await browsersOwn(new Request(file), file, 1000);
    if (own) await cache.put(file, own);
    return Boolean(own);
  } catch (e) {
    return false;
  }
}
// During activate, the cache is populated with the temp files downloaded in
// install. If this service worker is upgrading from one with a saved
// MANIFEST, then use this to retain unchanged resource files.
self.addEventListener("activate", function(event) {
  return event.waitUntil(async function() {
    try {
      var contentCache = await caches.open(CACHE_NAME);
      var tempCache = await caches.open(TEMP);
      var manifestCache = await caches.open(MANIFEST);
      var manifest = await manifestCache.match('manifest');
      // When there is no prior manifest, clear the entire cache.
      if (!manifest) {
        await caches.delete(CACHE_NAME);
        contentCache = await caches.open(CACHE_NAME);
        for (var request of await tempCache.keys()) {
          var response = await tempCache.match(request);
          await contentCache.put(request, response);
        }
        await caches.delete(TEMP);
        // Save the manifest to make future upgrades efficient.
        await manifestCache.put('manifest', new Response(JSON.stringify(RESOURCES)));
        // Claim client to enable caching on first launch
        self.clients.claim();
        return;
      }
      var oldManifest = await manifest.json();
      var origin = self.location.origin;
      for (var request of await contentCache.keys()) {
        var key = request.url.substring(origin.length + 1);
        if (key == "") {
          key = "/";
        }
        // If a resource from the old manifest is not in the new cache, or if
        // the MD5 sum has changed, delete it. Otherwise the resource is left
        // in the cache and can be reused by the new service worker.
        if (!RESOURCES[key] || RESOURCES[key] != oldManifest[key]) {
          await contentCache.delete(request);
        }
      }
      // Populate the cache with the app shell TEMP files, potentially overwriting
      // cache files preserved above.
      for (var request of await tempCache.keys()) {
        var response = await tempCache.match(request);
        await contentCache.put(request, response);
      }
      await caches.delete(TEMP);
      // Save the manifest to make future upgrades efficient.
      await manifestCache.put('manifest', new Response(JSON.stringify(RESOURCES)));
      // Claim client to enable caching on first launch
      self.clients.claim();
      return;
    } catch (err) {
      // On an unhandled exception the state of the cache cannot be guaranteed.
      console.error('Failed to upgrade service worker: ' + err);
      await caches.delete(CACHE_NAME);
      await caches.delete(TEMP);
      await caches.delete(MANIFEST);
    }
  }());
});
// The fetch handler redirects requests for RESOURCE files to the service
// worker cache.
self.addEventListener("fetch", (event) => {
  if (event.request.method !== 'GET') {
    return;
  }
  var origin = self.location.origin;
  var key = event.request.url.substring(origin.length + 1);
  // Redirect URLs to the index.html
  if (key.indexOf('?v=') != -1) {
    key = key.split('?v=')[0];
  }
  if (event.request.url == origin || event.request.url.startsWith(origin + '/#') || key == '') {
    key = '/';
  }
  // If the URL is not the RESOURCE list then return to signal that the
  // browser should take over.
  if (!RESOURCES[key]) {
    return;
  }
  // If the URL is the index.html, perform an online-first request.
  if (key == '/') {
    return onlineFirst(event);
  }
  event.respondWith(caches.open(CACHE_NAME)
    .then(async (cache) =>  {
      if (askedPast(event.request, key)) {
        refused.add(key + '.br');
        await cache.delete(key + '.br');
      }
      const held = await cache.match(event.request) || await heldSmall(cache, event.request, key);
      const own = await browsersOwn(event.request, key, held ? 250 : 1000);
      if (own && !held) event.waitUntil(keep([key]).catch(() => {}));
      // Either respond with the copy held, or perform a fetch and
      // lazily populate the cache only if the resource was successfully fetched.
      return own || held || fetch(event.request).then((response) => {
        if (response && Boolean(response.ok)) {
          // waitUntil: the keeping outlives a page closed at once; the answer never waits for it.
          event.waitUntil(cache.put(event.request, response.clone())
            .then(() => refused.has(key) && cache.delete(event.request)).catch(() => {}));
        }
        return response;
      });
    })
  );
});
// Chrome saves WebAssembly's compiled code whole only beside the copy in its own cache; beside one
// in Cache Storage, just the first part. That copy may be of another build, so only one whose ETag
// is this build's MD5 (see `keep`) is used.
async function browsersOwn(request, key, most) {
  if (!/\.wasm(\.br)?$/.test(key) || request.cache !== 'default' || refused.has(key)) return;
  try {
    // While the same file is still being downloaded Chrome lets this wait, up to 20 s, headers too:
    // once they are here, so is the whole file.
    const limit = new AbortController();
    const late = setTimeout(() => limit.abort(), most);
    const own = await fetch(request, {cache: 'only-if-cached', mode: 'same-origin', signal: limit.signal})
      .finally(() => clearTimeout(late));
    const tag = (own.headers.get('ETag') || '').replace(/^W\//, '');
    if (own.ok && tag === `"${RESOURCES[key]}"`) return own;
    if (own.body) own.body.cancel().catch(() => {});
  } catch (e) {}
}
// A page of another build than this worker's (a release undone while the new worker is slow to
// come) may ask for a WebAssembly file by its plain name when this phone holds it compressed: it
// gets that one, which goes with the main.dart.mjs held here.
async function heldSmall(cache, request, key) {
  if (RESOURCES[key + '.br'] && !askedPast(request, key)) return cache.match(key + '.br');
}
// The page asks past a compressed file (`no-cache`, web/flutter_bootstrap.js) that has just failed
// it. That file is not kept, nor when its copy is still being written.
const refused = new Set();
function askedPast(request, key) {
  return Boolean(RESOURCES[key + '.br']) && request.cache === 'no-cache';
}
self.addEventListener('message', (event) => {
  // SkipWaiting can be used to immediately activate a waiting service worker.
  // This will also require a page refresh triggered by the main worker.
  if (event.data === 'skipWaiting') {
    self.skipWaiting();
    return;
  }
  if (event.data === 'downloadOffline') {
    downloadOffline();
    return;
  }
  if (event.data && Array.isArray(event.data.keep)) {
    // waitUntil: a newer worker's clean-up in `activate` comes after this has ended.
    event.waitUntil(keep(event.data.keep).catch(() => {}));
  }
});
// A first visit loads the app before this worker exists. Once the worker holds the page, the page
// names the files it loaded (web/flutter_bootstrap.js, `mvKeepVisit`), and they are kept for the next
// visit out of the browser's own copies: the network is never asked. The page may be of another
// build than this worker (a release in between), and `activate` trusts what is in the cache, so
// only a copy whose ETag, which on our host is the file's MD5, is this build's is kept. A plain
// file whose compressed copy the page refused takes the place of the one the install brought.
async function keep(names) {
  const cache = await caches.open(CACHE_NAME);
  for (const name of names) {
    try {
      if (!RESOURCES[name] || refused.has(name) || await cache.match(name)) continue;
      if (name.endsWith('.wasm.br') && await cache.match(name.slice(0, -3))) continue;
      const held = await fetch(name, {cache: 'only-if-cached', mode: 'same-origin'});
      if (held.ok && (held.headers.get('ETag') || '').includes(RESOURCES[name])) {
        await cache.put(name, held);
        if (RESOURCES[name + '.br']) await cache.delete(name + '.br');
      }
    } catch (e) {}
  }
}
// Download offline will check the RESOURCES for all files not in the cache
// and populate them.
async function downloadOffline() {
  var resources = [];
  var contentCache = await caches.open(CACHE_NAME);
  var currentContent = {};
  for (var request of await contentCache.keys()) {
    var key = request.url.substring(origin.length + 1);
    if (key == "") {
      key = "/";
    }
    currentContent[key] = true;
  }
  for (var resourceKey of Object.keys(RESOURCES)) {
    if (!currentContent[resourceKey]) {
      resources.push(resourceKey);
    }
  }
  return contentCache.addAll(resources);
}
// Attempt to download the resource online before falling back to
// the offline cache.
function onlineFirst(event) {
  return event.respondWith(
    fetch(event.request).then((response) => {
      return caches.open(CACHE_NAME).then((cache) => {
        event.waitUntil(cache.put(event.request, response.clone()).catch(() => {}));
        return response;
      });
    }).catch((error) => {
      return caches.open(CACHE_NAME).then((cache) => {
        return cache.match(event.request).then((response) => {
          if (response != null) {
            return response;
          }
          throw error;
        });
      });
    })
  );
}
