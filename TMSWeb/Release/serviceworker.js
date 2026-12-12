var CACHE_NAME = "ChickenFlash";
var CACHED_URLS = [
  "index.html",
  "Assets/apple-touch-icon.png",
  "Assets/favicon.ico",
  "Assets/favicon1.ico",
  "Assets/favicon2.ico",
  "Assets/fondo-comida.jpg",
  "Assets/icon-192.png",
  "Assets/icon-192_New1.png",
  "Assets/icon-256.png",
  "Assets/icon-512.png",
  "Assets/icon-512_New1.png",
  "Assets/icon-512-maskable.png",
  "Assets/icon-64.png",
  "Assets/logo.jpg",
  "Assets/logo.png",
  "Assets/logo-grande.jpg",
  "Assets/logo-grande.png",
  "Assets/logo-web.webp",
  "Assets/mercaditologo.jpg",
  "Assets/Remesa.jpg",
  "ChickenFlash.js",
  "Css/addProduct.css",
  "Css/adminpedidos.css",
  "Css/ajustes.css",
  "Css/beneficiarios.css",
  "Css/caja.css",
  "Css/cobrar.css",
  "Css/conteo.css",
  "Css/cuenta.css",
  "Css/dashboard.css",
  "Css/dashboardCliente.css",
  "Css/deudas.css",
  "Css/faq.css",
  "Css/finalizarcompra.css",
  "Css/historial.css",
  "Css/Inventario.css",
  "Css/misordenes.css",
  "Css/registro.css",
  "Css/remesas.css",
  "Css/reportes.css",
  "Css/secciones.css",
  "Css/tasas.css",
  "Css/uShell.css",
  "exceljs.min.js",
  "Fonts/PlusJakartaSans-Italic-VariableFont_wght.ttf",
  "Fonts/PlusJakartaSans-VariableFont_wght.ttf",
  "Fonts/RadioCanadaBig-Italic-VariableFont_wght.ttf",
  "Fonts/RadioCanadaBig-VariableFont_wght.ttf",
  "Source/Presentation/fAddProduct.html",
  "Source/Presentation/fAdminPedidos.html",
  "Source/Presentation/fAjustes.html",
  "Source/Presentation/fCaja.html",
  "Source/Presentation/fCobrar.html",
  "Source/Presentation/fConteo.html",
  "Source/Presentation/fDashboard.html",
  "Source/Presentation/fDeudas.html",
  "Source/Presentation/fHistorial.html",
  "Source/Presentation/fInventory.html",
  "Source/Presentation/fLogin.html",
  "Source/Presentation/fReportes.html",
  "Source/Presentation/fSecciones.html",
  "Source/Presentation/fTasas.html",
  "Source/Presentation/Store/fBeneficiarios.html",
  "Source/Presentation/Store/fCuenta.html",
  "Source/Presentation/Store/fDashboardCliente.html",
  "Source/Presentation/Store/fFaq.html",
  "Source/Presentation/Store/fFinalizarCompra.html",
  "Source/Presentation/Store/fMisOrdenes.html",
  "Source/Presentation/Store/fRegistro.html",
  "Source/Presentation/Store/fRemesas.html",
  "styles.css"
];

var VERSION = "8";   // súbelo (5, 6...) para obligar a todos los dispositivos a bajar todo de nuevo
var CACHE = CACHE_NAME + "-v" + VERSION;
// Las fotos van en su propia caché, que NO se borra al subir VERSION: así no se vuelven a bajar
var FOTOS = "fotos_" + CACHE_NAME;
var ROOT = self.registration.scope;                       // p. ej. https://chickenflash.pages.dev/
var HOME = new URL("index.html", ROOT).href;          // .../index.html

// Archivos que el index.html carga pero que la lista automatica de TMS puede no incluir.
// Si alguno no existe, se ignora. REVISA que los nombres coincidan con tu carpeta Css.
var EXTRA_URLS = [
  "ChickenFlash.js",
  "styles.css",
  "Css/dashboard.css",
  "Css/uShell.css",
  "Css/Inventario.css",
  "Css/addProduct.css",
  "Css/secciones.css",
  "Css/reportes.css",
  "Css/deudas.css",
  "Css/caja.css",
  "Css/cobrar.css",
  "Css/tasas.css",
  "Css/ajustes.css",
  "Css/historial.css",
  "Css/conteo.css",
  "Css/pedidos.css",
  "Css/adminPedidos.css",
  "exceljs.min.js",
  "Assets/favicon2.ico",
  "Assets/apple-touch-icon.png",
  "Assets/icon-64.png",
  "Assets/icon-256.png",
  "Assets/icon-512.png",
  "fCaja.html",
  "fDashboard.html",
  "fInventory.html",
  "fAjustes.html",
  "fAddProduct.html",
  "fCobrar.html",
  "fConteo.html",
  "fDeudas.html",
  "fHistorial.html",
  "fReportes.html",
  "fSecciones.html",
  "fAdminPedidos.html",
  "fRegistro.html",
  "fTasas.html"
];

// Datos de Supabase: NO se guardan aquí, la app los guarda aparte (uHttp)
function esApi(url) {
  return /\/(rest|auth|functions|realtime)\/v1\//.test(url);
}

// Fotos de productos (Supabase Storage). Cada foto nueva tiene otro nombre, así que una foto
// guardada nunca cambia: se sirve de la copia y no se vuelve a pedir.
function esFoto(url) {
  return url.indexOf('/storage/v1/object/public/') >= 0;
}

// Cloudflare responde /index.html con una redirección a "/". Una respuesta
// redirigida NO se puede entregar a una navegación, así que se guarda "limpia".
function limpia(res) {
  if (!res || !res.redirected) return Promise.resolve(res);
  return res.blob().then(function (b) {
    return new Response(b, { status: 200, statusText: 'OK', headers: res.headers });
  });
}

function guardar(cache, url) {
  return fetch(new Request(url, { cache: 'reload' })).then(function (res) {
    if (!res.ok) throw new Error(res.status);
    return limpia(res).then(function (c) { return cache.put(url, c); });
  }).catch(function () {
    console.warn('SW: no se pudo cachear', url);
  });
}

// Archivos que el index.html enlaza (CSS, JS, iconos, fuentes...): se descubren solos, así no
// hace falta adivinar nombres. Solo los del mismo sitio.
function descubrir() {
  return fetch(ROOT, { cache: 'reload' }).then(function (r) { return r.text(); }).then(function (html) {
    var out = [];
    var re = /(?:href|src)\s*=\s*["']([^"'#]+?\.(?:css|js|png|jpe?g|svg|ico|webp|gif|woff2?|ttf|json))(?:\?[^"']*)?["']/gi;
    var m;
    while ((m = re.exec(html))) {
      try {
        var u = new URL(m[1], ROOT).href;
        if (u.indexOf(ROOT) === 0) out.push(u);
      } catch (e) { }
    }
    return out;
  }).catch(function () { return []; });
}

self.addEventListener('install', function (event) {
  event.waitUntil(
    descubrir().then(function (extra) {
      return caches.open(CACHE).then(function (cache) {
        var urls = CACHED_URLS.filter(function (url) {
          return url.indexOf('Source/') !== 0;
        }).concat(EXTRA_URLS, extra, [ROOT, HOME]);
        // sin repetidos; uno por uno: si un archivo falla, los demás se guardan igual
        urls = urls.filter(function (u, i) { return urls.indexOf(u) === i; });
        return Promise.all(urls.map(function (url) { return guardar(cache, url); }));
      });
    }).then(function () { return self.skipWaiting(); })
  );
});

self.addEventListener('activate', function (event) {
  event.waitUntil(
    caches.keys().then(function (keys) {
      // solo borra versiones viejas de ESTA app (el origen puede alojar otras); las fotos se conservan
      return Promise.all(keys
        .filter(function (k) { return k.indexOf(CACHE_NAME) === 0 && k !== CACHE; })
        .map(function (k) { return caches.delete(k); }));
    }).then(function () { return self.clients.claim(); })
  );
});

// Abrir la app (cualquier ruta #/...): la página guardada al instante, y se actualiza detrás
function paginaInicial() {
  return caches.open(CACHE).then(function (cache) {
    return cache.match(ROOT).then(function (hit) {
      return hit || cache.match(HOME);
    }).then(function (hit) {
      var red = fetch(ROOT).then(limpia).then(function (res) {
        if (res && res.ok) cache.put(ROOT, res.clone());
        return res;
      }).catch(function () { return hit || Response.error(); });
      return hit || red;
    });
  });
}

// JS, CSS, iconos, fuentes: lo guardado al instante, y se actualiza detrás
function guardadoYActualiza(peticion) {
  return caches.open(CACHE).then(function (cache) {
    return cache.match(peticion, { ignoreSearch: true }).then(function (hit) {
      var red = fetch(peticion).then(function (res) {
        if (res && (res.ok || res.type === 'opaque')) cache.put(peticion, res.clone());
        return res;
      }).catch(function () { return hit || Response.error(); });
      return hit || red;
    });
  });
}

// Pide una URL con tiempo límite (si la conexión está muerta no se queda esperando)
function pedir(url, ms) {
  var ctrl = new AbortController();
  var t = setTimeout(function () { ctrl.abort(); }, ms);
  return fetch(url, { mode: 'cors', credentials: 'omit', signal: ctrl.signal }).then(function (r) {
    clearTimeout(t);
    return r;
  }, function (e) {
    clearTimeout(t);
    throw e;
  });
}

// Fotos: la copia guardada manda. Solo si no está se descarga (con CORS, para que la copia no sea
// "opaca": las opacas ocupan muchísimo más cupo en el navegador) y se guarda para siempre.
// Fotos: la copia guardada manda. Solo si no está se descarga (con CORS, para que la copia no sea
// "opaca": las opacas ocupan muchísimo más cupo en el navegador) y se guarda para siempre.
function fotoGuardada(req) {
  return caches.open(FOTOS).then(function (cache) {
    return cache.match(req.url, { ignoreSearch: true }).then(function (hit) {
      if (hit) return hit;
      return pedir(req.url, 30000).then(function (res) {
        if (res && res.ok) cache.put(req.url, res.clone());
        return res;
      }).catch(function () {
        return fetch(req).catch(function () { return Response.error(); });
      });
    });
  });
}

// La app avisa qué fotos tienen los productos: se bajan las que falten, de 2 en 2
// Fotos que se están bajando ahora mismo (para no bajar la misma dos veces)
var bajando = {};

// La app avisa qué fotos tienen los productos: se bajan las que falten, de 2 en 2
function bajarFotos(urls) {
  return caches.open(FOTOS).then(function (cache) {
    var cola = urls.filter(function (u, i) { return urls.indexOf(u) === i; });
    function uno() {
      var u = cola.shift();
      if (!u) return Promise.resolve();
      if (bajando[u]) return uno();
      return cache.match(u, { ignoreSearch: true }).then(function (hit) {
        if (hit) return;
        bajando[u] = true;
        return pedir(u, 30000).then(function (r) {
          if (r && r.ok) return cache.put(u, r);
        }).catch(function () { }).then(function () { delete bajando[u]; });
      }).then(uno);
    }
    return Promise.all([uno(), uno()]);
  });
}

self.addEventListener('message', function (event) {
  var d = event.data || {};
  if (d.tipo === 'fotos' && Array.isArray(d.urls) && d.urls.length) {
    event.waitUntil(bajarFotos(d.urls));
  }
});

self.addEventListener('fetch', function (event) {
  var req = event.request;
  if (req.method !== 'GET') return;
  if (!/^https?:/.test(req.url)) return;
  if (esApi(req.url)) return;

  if (esFoto(req.url)) {
    event.respondWith(fotoGuardada(req));
    return;
  }
  if (req.mode === 'navigate') {
    event.respondWith(paginaInicial());
    return;
  }
  event.respondWith(guardadoYActualiza(req));
});
