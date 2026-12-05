unit uOffline;

// Almacenamiento local en IndexedDB. NO se borra al cerrar sesión.
//   - "cache": última copia de cada lectura (GET) de la base de datos
//   - "cola":  operaciones hechas sin conexión (o detrás de otras pendientes), en orden
// Todas las funciones devuelven una promesa de { ok, v } y nunca fallan.
// La copia guarda siempre lo que dijo el servidor; lo pendiente se aplica al leer (Aplicar),
// así nunca se descuenta dos veces.
//
// Tipos de operación en la cola: venta, caja_abrir, caja_cerrar, caja_mov, caja_quitar.
// Desde la consola: CFCola.lista() muestra la cola y CFCola.descartar(seq) quita una entrada.

interface

uses
  System.SysUtils, JS, Web;

type
  TOffline = class
  public
    class procedure Iniciar;
    // copia de las lecturas: v = { v: cuerpo, t: milisegundos } o null
    class function LeerCopia(const Clave: string): TJSPromise;
    class function GuardarCopia(const Clave, Cuerpo: string): TJSPromise;
    class function LimpiarCopia: TJSPromise;
    // cola: v = arreglo en orden de llegada
    class function Cola: TJSPromise;
    // Ruta y Cuerpo son lo que se enviará tal cual; del Cuerpo se saca lo que cambia en pantalla
    class function Encolar(const Tipo, Ruta, Cuerpo, Usuario: string): TJSPromise;
    class function Quitar(Seq: Integer): TJSPromise;
    class function Marcar(Seq: Integer; const Estado, Detalle: string): TJSPromise;
    // v = el mismo cuerpo, ajustado con lo pendiente (stock, jabas, ventas de hoy, caja)
    class function Aplicar(const Ruta, Cuerpo: string): TJSPromise;
  end;

implementation

class procedure TOffline.Iniciar;
begin
  asm
    if (window.CFDB) { return; }
    window.CFDB = (function () {
      var dbp = null;
      var r2 = function (x) { return Math.round(x * 100) / 100; };
      var isoDe = function (ms) { return new Date(ms).toISOString(); };

      function abrir() {
        if (dbp) { return dbp; }
        dbp = new Promise(function (ok, no) {
          var rq = indexedDB.open('chickenflash', 1);
          rq.onupgradeneeded = function () {
            var db = rq.result;
            if (!db.objectStoreNames.contains('cache')) { db.createObjectStore('cache', { keyPath: 'k' }); }
            if (!db.objectStoreNames.contains('cola')) { db.createObjectStore('cola', { keyPath: 'seq', autoIncrement: true }); }
          };
          rq.onsuccess = function () { ok(rq.result); };
          rq.onerror = function () { dbp = null; no(rq.error); };
        });
        return dbp;
      }

      // Una transacción: fn recibe el almacén y devuelve la petición cuyo resultado se quiere
      function tx(almacen, modo, fn) {
        return abrir().then(function (db) {
          return new Promise(function (ok, no) {
            var t = db.transaction(almacen, modo);
            var rq = fn(t.objectStore(almacen));
            t.oncomplete = function () { ok(rq ? rq.result : null); };
            t.onerror = function () { no(t.error); };
            t.onabort = function () { no(t.error); };
          });
        });
      }

      function seguro(p) {
        return p.then(function (v) { return { ok: true, v: v === undefined ? null : v }; })
          .catch(function (e) { console.warn('IndexedDB:', e); return { ok: false, v: null }; });
      }

      function todas() {
        return tx('cola', 'readonly', function (s) { return s.getAll(); });
      }

      // ---------- cobros de una venta ----------
      function pagosDe(pagos) {
        var r = { efe: 0, trf: 0, ext: 0, usd: 0, eur: 0, mlc: 0 };
        (pagos || []).forEach(function (p) {
          var m = Number(p.monto) || 0, t = Number(p.tasa_cup) || 1, cup = r2(m * t);
          if (p.metodo === 'efectivo') { r.efe += cup; }
          else if (p.metodo === 'transferencia') { r.trf += cup; }
          else { r.ext += cup; }
          if (p.moneda === 'USD') { r.usd += m; }
          else if (p.moneda === 'EUR') { r.eur += m; }
          else if (p.moneda === 'MLC') { r.mlc += m; }
        });
        return r;
      }

      function etiqueta(pagos) {
        var vistos = {}, lista = [];
        (pagos || []).forEach(function (p) {
          var t = p.metodo === 'efectivo' ? 'Efectivo CUP' : (p.metodo === 'transferencia' ? 'Transferencia' : 'Divisas ' + p.moneda);
          if (!vistos[t]) { vistos[t] = true; lista.push(t); }
        });
        return lista.join(' + ');
      }

      // ---------- la caja con lo pendiente aplicado ----------
      // S = { abierta, ultima, fondo_sugerido, pendientes } tal como lo devuelve caja_resumen
      function cajaAplicar(S, ops) {
        var iso = function (ms) { return new Date(ms).toISOString(); };
        var CLAVES = ['ventas', 'num_ventas', 'efectivo', 'transferencia', 'usd', 'eur', 'mlc',
                      'exterior_cup', 'ingresos', 'retiros', 'esperado'];
        var norm = function (a) {
          var t = a.totales || (a.totales = {});
          CLAVES.forEach(function (k) { t[k] = Number(t[k]) || 0; });
          a.fondo = Number(a.fondo) || 0;
          a.movimientos = a.movimientos || [];
          return a;
        };
        var ab = S.abierta ? norm(S.abierta) : null;
        var ul = S.ultima || null;
        var pe = S.pendientes || {};
        pe.n_ventas = Number(pe.n_ventas) || 0;
        pe.n_cobros = Number(pe.n_cobros) || 0;
        pe.total_ventas = Number(pe.total_ventas) || 0;
        pe.efectivo = Number(pe.efectivo) || 0;
        pe.transferencia = Number(pe.transferencia) || 0;
        pe.exterior_cup = Number(pe.exterior_cup) || 0;
        pe.items = pe.items || [];

        var esperado = function (a) {
          var t = a.totales;
          t.esperado = r2(a.fondo + t.efectivo + t.ingresos - t.retiros);
        };
        var sumar = function (a, p, total, nv) {
          var t = a.totales;
          t.ventas = r2(t.ventas + total);
          t.num_ventas = t.num_ventas + nv;
          t.efectivo = r2(t.efectivo + p.efe);
          t.transferencia = r2(t.transferencia + p.trf);
          t.exterior_cup = r2(t.exterior_cup + p.ext);
          t.usd = r2(t.usd + p.usd);
          t.eur = r2(t.eur + p.eur);
          t.mlc = r2(t.mlc + p.mlc);
          esperado(a);
        };
        // vista previa IPVE: solo se ajustan las filas que traen el id del producto
        var ipveVenta = function (a, efecto) {
          var ip = a.ipve;
          if (!ip || !ip.filas) { return; }
          (efecto || []).forEach(function (e) {
            for (var i = 0; i < ip.filas.length; i++) {
              var f = ip.filas[i];
              if (f.id === e.p) {
                var ct = Number(f.costo) + Number(f.extra) + Number(f.insumo);
                f.ven = Math.round((Number(f.ven) + e.c) * 1000) / 1000;
                f.ipve = Math.round((Number(f.ipve) - e.c) * 1000) / 1000;
                f.tot = Math.round(Number(f.tot) + e.s);
                f.neto = Math.round(Number(f.neto) + e.s - e.c * ct);
                f.tim = Math.round(f.ipve * ct);
                break;
              }
            }
          });
          var tim = 0;
          ip.filas.forEach(function (f) { tim += Number(f.tim) || 0; });
          ip.tim_final = tim;
        };

        ops.forEach(function (x) {
          if (x.tipo === 'venta') {
            var p = pagosDe(x.pagos);
            if (ab) {
              sumar(ab, p, x.total, 1);
              ipveVenta(ab, x.efecto);
            } else {
              pe.n_ventas += 1;
              pe.total_ventas = r2(pe.total_ventas + x.total);
              pe.efectivo = r2(pe.efectivo + p.efe);
              pe.transferencia = r2(pe.transferencia + p.trf);
              pe.exterior_cup = r2(pe.exterior_cup + p.ext);
              pe.items.push({ tipo: 'venta', fecha: iso(x.fecha), total: x.total, resumen: x.resumen || '',
                metodos: x.metodos || '', pagado: p.efe + p.trf + p.ext, deudor: null, es_deuda: !!x.deuda });
            }
          } else if (x.tipo === 'caja_abrir') {
            if (!ab) {
              ab = norm({ id: null, abierto_en: iso(x.fecha), cerrado_en: null, usuario: '', fondo: x.fondo,
                nota_apertura: x.nota || null, notas: null, contado: null, diferencia: null, totales: {},
                movimientos: [], ipve: { filas: [], tim_final: 0 } });
              // lo que estaba pendiente pasa a esta caja
              sumar(ab, { efe: pe.efectivo, trf: pe.transferencia, ext: pe.exterior_cup, usd: 0, eur: 0, mlc: 0 },
                pe.total_ventas, pe.n_ventas);
              pe = { n_ventas: 0, n_cobros: 0, total_ventas: 0, efectivo: 0, transferencia: 0, exterior_cup: 0, items: [] };
            }
          } else if (x.tipo === 'caja_mov') {
            if (ab) {
              var m = x.mov;
              ab.movimientos.unshift({ id: 'p' + x.seq, tipo: m.tipo, monto: m.monto,
                motivo: m.motivo || (m.tipo === 'ingreso' ? 'Entrada manual' : 'Salida manual'),
                creado_en: iso(x.fecha), usuario: '', pendiente: true });
              if (m.tipo === 'ingreso') { ab.totales.ingresos = r2(ab.totales.ingresos + m.monto); }
              else { ab.totales.retiros = r2(ab.totales.retiros + m.monto); }
              esperado(ab);
            }
          } else if (x.tipo === 'caja_quitar') {
            if (ab) {
              for (var i = 0; i < ab.movimientos.length; i++) {
                var q = ab.movimientos[i];
                if (Number(q.id) === x.mov_id) {
                  if (q.tipo === 'ingreso') { ab.totales.ingresos = r2(ab.totales.ingresos - Number(q.monto)); }
                  else { ab.totales.retiros = r2(ab.totales.retiros - Number(q.monto)); }
                  ab.movimientos.splice(i, 1);
                  esperado(ab);
                  break;
                }
              }
            }
          } else if (x.tipo === 'caja_cerrar') {
            if (ab) {
              ul = JSON.parse(JSON.stringify(ab));
              ul.cerrado_en = iso(x.fecha);
              ul.contado = x.contado;
              ul.diferencia = r2(x.contado - ul.totales.esperado);
              ul.notas = x.nota || null;
              ul.cerrado_por = ul.usuario;
              ab = null;
              S.fondo_sugerido = x.contado;
            }
          }
        });
        S.abierta = ab;
        S.ultima = ul;
        S.pendientes = pe;
        return S;
      }

      return {
        cacheGet: function (k) {
          return seguro(tx('cache', 'readonly', function (s) { return s.get(k); }));
        },
        cachePut: function (k, v) {
          return seguro(tx('cache', 'readwrite', function (s) { return s.put({ k: k, v: v, t: Date.now() }); }));
        },
        cacheClear: function () {
          return seguro(tx('cache', 'readwrite', function (s) { return s.clear(); }));
        },
        colaAll: function () { return seguro(todas()); },
        colaDel: function (seq) {
          return seguro(tx('cola', 'readwrite', function (s) { return s.delete(seq); }));
        },
        colaMark: function (seq, estado, detalle) {
          return seguro(abrir().then(function (db) {
            return new Promise(function (ok, no) {
              var t = db.transaction('cola', 'readwrite');
              var s = t.objectStore('cola');
              var rq = s.get(seq);
              rq.onsuccess = function () {
                var it = rq.result;
                if (it) { it.estado = estado; it.error = detalle; s.put(it); }
              };
              t.oncomplete = function () { ok(true); };
              t.onerror = function () { no(t.error); };
              t.onabort = function () { no(t.error); };
            });
          }));
        },

        // Guarda una operación y de su cuerpo saca lo que cambia en pantalla
        encolar: function (tipo, ruta, cuerpo, usuario) {
          var b = {};
          try { b = JSON.parse(cuerpo) || {}; } catch (e) { b = {}; }
          var ms = function (v) { return v ? new Date(v).getTime() : Date.now(); };
          var it = { tipo: tipo, metodo: 'POST', ruta: ruta, cuerpo: cuerpo, usuario: usuario,
                     estado: 'pendiente', error: '', creada: Date.now() };
          if (tipo === 'venta') {
            var v = b.p_venta || {};
            it.fecha = ms(v.fecha);
            it.total = Number(v.total_cup) || 0;
            it.pagos = v.pagos || [];
            it.metodos = etiqueta(v.pagos);
            it.deuda = !!(v.deudor_id || v.deudor_nuevo);
            it.deudor_id = v.deudor_id != null ? Number(v.deudor_id) : null;
            it.deudor_nuevo = v.deudor_nuevo || null;
            it.lineas = (v.items || []).map(function (i) {
              var c = Number(i.cantidad) || 0;
              return { n: c + ' ' + i.nombre, p: c * (Number(i.precio_cup) || 0) };
            });
            it.resumen = (v.items || []).map(function (i) { return i.cantidad + ' ' + i.nombre; }).join(' \u00b7 ');
            it.efecto = (v.items || []).map(function (i) {
              var c = Number(i.cantidad) || 0;
              return { p: Number(i.producto_id), c: c, s: c * (Number(i.precio_cup) || 0),
                       j: i.jaba_id != null ? Number(i.jaba_id) : null };
            });
          } else if (tipo === 'caja_abrir') {
            it.fecha = ms(b.p_hora);
            it.fondo = Number(b.p_fondo) || 0;
            it.nota = b.p_nota || '';
          } else if (tipo === 'caja_mov') {
            it.fecha = ms(b.p_hora);
            it.mov = { tipo: b.p_tipo, monto: Number(b.p_monto) || 0, motivo: b.p_motivo || '' };
          } else if (tipo === 'caja_cerrar') {
            it.fecha = ms(b.p_hora);
            it.contado = Number(b.p_contado) || 0;
            it.nota = b.p_nota || '';
          } else if (tipo === 'caja_quitar') {
            it.fecha = Date.now();
            it.mov_id = Number(b.p_id) || 0;
          } else if (tipo === 'stock') {
            it.fecha = ms(b.p_hora);
            it.producto = Number(b.p_producto_id) || 0;
            it.delta = Number(b.p_delta) || 0;
          } else {
            it.fecha = Date.now();
          }
          return seguro(tx('cola', 'readwrite', function (s) { return s.add(it); }));
        },

        // Ajusta una lectura con lo que sigue pendiente de enviar
        rebase: function (ruta, cuerpo) {
          var esP = ruta.indexOf('/rest/v1/productos?') === 0;
          var esJ = ruta.indexOf('/rest/v1/jabas?') === 0;
          var esV = ruta.indexOf('/rest/v1/ventas?select=total_cup') === 0;
          var esC = ruta === '/rest/v1/rpc/caja_resumen';
          var esE = ruta === '/rest/v1/rpc/caja_estado';
          var esD = ruta === '/rest/v1/rpc/deudores_con_saldo';
          if (!esP && !esJ && !esV && !esC && !esE && !esD) { return Promise.resolve({ ok: true, v: cuerpo }); }
          return todas().then(function (all) {
            var pend = (all || []).filter(function (x) { return x.estado === 'pendiente'; });
            var ventas = pend.filter(function (x) { return x.tipo === 'venta'; });
            if (!pend.length) { return cuerpo; }
            var obj;
            try { obj = JSON.parse(cuerpo); } catch (e) { return cuerpo; }

            if (esC) {
              if (!obj || typeof obj !== 'object') { return cuerpo; }
              return JSON.stringify(cajaAplicar(obj, pend));
            }
            if (esE) {
              if (!obj || typeof obj !== 'object') { return cuerpo; }
              var a = obj.abierta;
              var base = a ? (Number(a.esperado) - Number(a.fondo) - Number(a.efectivo)) : 0;
              var S = { abierta: a ? { id: a.id, abierto_en: a.abierto_en, fondo: a.fondo, usuario: '',
                          totales: { ventas: a.ventas, num_ventas: a.num_ventas, efectivo: a.efectivo,
                                     ingresos: base > 0 ? base : 0, retiros: base < 0 ? -base : 0 },
                          movimientos: [], ipve: null } : null,
                        ultima: null, pendientes: obj.pendientes || {} };
              S = cajaAplicar(S, pend);
              var b = S.abierta, t = b ? b.totales : null;
              delete S.pendientes.items;
              return JSON.stringify({
                abierta: b ? { id: b.id, abierto_en: b.abierto_en, fondo: b.fondo, ventas: t.ventas,
                               num_ventas: t.num_ventas, efectivo: t.efectivo, esperado: t.esperado } : null,
                pendientes: S.pendientes });
            }

            // deudas hechas sin conexión: aparecen en Deudas con id negativo y marcadas "pendiente"
            if (esD) {
              if (!Array.isArray(obj)) { return cuerpo; }
              var conDeuda = ventas.filter(function (x) { return x.deuda; });
              if (!conDeuda.length) { return cuerpo; }
              conDeuda.forEach(function (x) {
                var pg = pagosDe(x.pagos);
                var pagado = r2(pg.efe + pg.trf + pg.ext);
                var saldoV = Math.max(0, r2(x.total - pagado));
                var d = null;
                if (x.deudor_id != null) {
                  d = obj.filter(function (q) { return q.id === x.deudor_id; })[0];
                } else if (x.deudor_nuevo) {
                  var nm = String(x.deudor_nuevo.nombre || '').trim().toLowerCase();
                  d = obj.filter(function (q) { return q.id < 0 && String(q.nombre || '').trim().toLowerCase() === nm; })[0];
                  if (!d) {
                    d = { id: -x.seq, nombre: String(x.deudor_nuevo.nombre || '').trim(),
                          telefono: x.deudor_nuevo.telefono || null, saldo: 0, deudas: [] };
                    obj.push(d);
                  }
                }
                if (!d) { return; }
                d.deudas = d.deudas || [];
                d.deudas.unshift({
                  id: -x.seq, fecha: isoDe(x.fecha), total: x.total, pagado: pagado,
                  items: x.lineas || [], pendiente: true,
                  abonos: (x.pagos || []).map(function (q) {
                    var m = Number(q.monto) || 0, t = Number(q.tasa_cup) || 1;
                    return { fecha: isoDe(x.fecha),
                             metodo: q.metodo === 'efectivo' ? 'Efectivo CUP'
                               : (q.metodo === 'transferencia' ? 'Transferencia' : 'Exterior ' + q.moneda),
                             monto: r2(m * t) };
                  })
                });
                d.saldo = r2((Number(d.saldo) || 0) + saldoV);
              });
              obj.sort(function (a, b) {
                return (Number(b.saldo) || 0) - (Number(a.saldo) || 0) || String(a.nombre).localeCompare(String(b.nombre));
              });
              return JSON.stringify(obj);
            }

            var arr = obj;
            var stocks = pend.filter(function (x) { return x.tipo === 'stock'; });
            if (!Array.isArray(arr) || (!ventas.length && !(esP && stocks.length))) { return cuerpo; }
            if (esP) {
              var resta = {};
              ventas.forEach(function (x) {
                (x.efecto || []).forEach(function (e) { resta[e.p] = (resta[e.p] || 0) + e.c; });
              });
              // ajustes de stock pendientes: una entrada suma stock y una salida lo resta
              stocks.forEach(function (x) { resta[x.producto] = (resta[x.producto] || 0) - x.delta; });
              arr.forEach(function (p) {
                if (resta[p.id]) { p.stock = Math.round((Number(p.stock) - resta[p.id]) * 1000) / 1000; }
              });
            } else if (esJ) {
              var usadas = {};
              ventas.forEach(function (x) {
                (x.efecto || []).forEach(function (e) { if (e.j != null) { usadas[e.j] = true; } });
              });
              arr = arr.filter(function (j) { return !usadas[j.id]; });
            } else {
              var m = /fecha=gte\.([^&]+)/.exec(ruta);
              var desde = m ? new Date(decodeURIComponent(m[1])).getTime() : 0;
              ventas.forEach(function (x) { if (x.fecha >= desde) { arr.push({ total_cup: x.total }); } });
            }
            return JSON.stringify(arr);
          }).then(function (v) { return { ok: true, v: v }; },
                  function () { return { ok: true, v: cuerpo }; });
        }
      };
    })();

    // Para revisar la cola desde la consola del navegador
    window.CFCola = {
      lista: function () { return window.CFDB.colaAll().then(function (r) { return r.v; }); },
      descartar: function (seq) { return window.CFDB.colaDel(seq); }
    };

    // pide al navegador que no borre estos datos si falta espacio
    try { if (navigator.storage && navigator.storage.persist) { navigator.storage.persist(); } } catch (e) { }
  end;
end;

class function TOffline.LeerCopia(const Clave: string): TJSPromise;
begin
  asm
    Result = window.CFDB.cacheGet(Clave);
  end;
end;

class function TOffline.GuardarCopia(const Clave, Cuerpo: string): TJSPromise;
begin
  asm
    Result = window.CFDB.cachePut(Clave, Cuerpo);
  end;
end;

class function TOffline.LimpiarCopia: TJSPromise;
begin
  asm
    Result = window.CFDB.cacheClear();
  end;
end;

class function TOffline.Cola: TJSPromise;
begin
  asm
    Result = window.CFDB.colaAll();
  end;
end;

class function TOffline.Encolar(const Tipo, Ruta, Cuerpo, Usuario: string): TJSPromise;
begin
  asm
    Result = window.CFDB.encolar(Tipo, Ruta, Cuerpo, Usuario);
  end;
end;

class function TOffline.Quitar(Seq: Integer): TJSPromise;
begin
  asm
    Result = window.CFDB.colaDel(Seq);
  end;
end;

class function TOffline.Marcar(Seq: Integer; const Estado, Detalle: string): TJSPromise;
begin
  asm
    Result = window.CFDB.colaMark(Seq, Estado, Detalle);
  end;
end;

class function TOffline.Aplicar(const Ruta, Cuerpo: string): TJSPromise;
begin
  asm
    Result = window.CFDB.rebase(Ruta, Cuerpo);
  end;
end;

initialization
  TOffline.Iniciar;

end.
