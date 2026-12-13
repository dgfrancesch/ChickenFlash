unit uOffline;

// Almacenamiento local en IndexedDB. NO se borra al cerrar sesión.
//   - "cache": última copia de cada lectura (GET) de la base de datos
//   - "cola":  operaciones hechas sin conexión (o detrás de otras pendientes), en orden
// Todas las funciones devuelven una promesa de { ok, v } y nunca fallan.
// La copia guarda siempre lo que dijo el servidor; lo pendiente se aplica al leer (Aplicar),
// así nunca se descuenta dos veces.
//
// Tipos de operación en la cola: venta, abono, anular, producto, seccion, stock, foto,
// caja_abrir, caja_cerrar, caja_mov, caja_quitar y, para Ajustes y Pedidos, cualquier Tipo que
// llegue con window.CFOpInfo puesto (ver abajo).
//
// window.CFOpInfo = { t: Date.now(), kind: 'ped' | 'ajuste', ... }: la pantalla lo deja puesto justo
// antes de llamar al servicio. Si esa operación pasa a la cola, se guarda en it.info (y se borra);
// así Aplicar sabe qué cambia sin depender del nombre del Tipo ni del formato del cuerpo.
//   kind 'ped'    : { cola, accion: 'cobrar'|'cancelar'|'completar', pid, codigo, tipo: 'compra'|'remesa',
//                    total, pagos, items: [{ p, n, c }] }   (items solo al cancelar una compra: devuelven stock)
// Si trae cola, solo se adjunta a la operación cuyo Tipo sea ese (así un retiro de caja no la roba).
//   kind 'ajuste' : { clave, valor }   (tienda_ajustes)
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
    // igual, pero con otro método HTTP (PATCH, DELETE...)
    class function EncolarM(const Metodo, Tipo, Ruta, Cuerpo, Usuario: string): TJSPromise;
    class function Quitar(Seq: Integer): TJSPromise;
    class function Marcar(Seq: Integer; const Estado, Detalle: string): TJSPromise;
    // v = el mismo cuerpo, ajustado con lo pendiente (stock, jabas, ventas de hoy, caja)
    class function Aplicar(const Ruta, Cuerpo: string): TJSPromise;
        // fotos pendientes de subir (se guardan en el equipo): v = el archivo o null
    class function FotoGuardar(const Ruta: string; Archivo: TJSObject): TJSPromise;
    class function FotoLeer(const Ruta: string): TJSPromise;
    class function FotoQuitar(const Ruta: string): TJSPromise;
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
          var rq = indexedDB.open('chickenflash', 2);
          rq.onupgradeneeded = function () {
            var db = rq.result;
            if (!db.objectStoreNames.contains('cache')) { db.createObjectStore('cache', { keyPath: 'k' }); }
            if (!db.objectStoreNames.contains('cola')) { db.createObjectStore('cola', { keyPath: 'seq', autoIncrement: true }); }
            if (!db.objectStoreNames.contains('fotos')) { db.createObjectStore('fotos', { keyPath: 'k' }); }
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
        // un abono de deuda suma lo cobrado a la caja, pero no cuenta como venta
        var sumarCobro = function (a, p) {
          var t = a.totales;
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
          // pedidos web (Pedidos): un cobro entra a la caja como una venta; cancelar/completar no la tocan
          if (x.info && x.info.kind === 'ped') {
            if (x.info.accion === 'cobrar') {
              var pdp = pagosDe(x.info.pagos), pdt = Number(x.info.total) || 0;
              if (ab) {
                sumar(ab, pdp, pdt, 1);
              } else {
                pe.n_ventas += 1;
                pe.total_ventas = r2(pe.total_ventas + pdt);
                pe.efectivo = r2(pe.efectivo + pdp.efe);
                pe.transferencia = r2(pe.transferencia + pdp.trf);
                pe.exterior_cup = r2(pe.exterior_cup + pdp.ext);
                pe.items.push({ tipo: 'venta', fecha: iso(x.fecha), total: pdt, resumen: 'Pedido ' + (x.info.codigo || ''),
                  metodos: x.metodos || etiqueta(x.info.pagos), pagado: pdp.efe + pdp.trf + pdp.ext, deudor: null, es_deuda: false });
              }
            }
            return;
          }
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
          } else if (x.tipo === 'abono') {
            var pc = pagosDe(x.pagos);
            if (ab) {
              sumarCobro(ab, pc);
            } else {
              pe.n_cobros += 1;
              pe.efectivo = r2(pe.efectivo + pc.efe);
              pe.transferencia = r2(pe.transferencia + pc.trf);
              pe.exterior_cup = r2(pe.exterior_cup + pc.ext);
              pe.items.push({ tipo: 'cobro', fecha: iso(x.fecha), total: x.total, resumen: 'Abono de deuda',
                metodos: x.metodos || '', pagado: x.total, deudor: null, es_deuda: false });
            }
          } else if (x.tipo === 'anular') {
            // venta eliminada: se le quita a la caja lo que había sumado
            var pa = pagosDe(x.pagos);
            var negE = (x.efecto || []).map(function (e) { return { p: e.p, c: -e.c, s: -e.s }; });
            if (ab) {
              var tt = ab.totales;
              tt.ventas = r2(tt.ventas - x.total);
              tt.num_ventas = Math.max(0, tt.num_ventas - 1);
              tt.efectivo = r2(tt.efectivo - pa.efe);
              tt.transferencia = r2(tt.transferencia - pa.trf);
              tt.exterior_cup = r2(tt.exterior_cup - pa.ext);
              tt.usd = r2(tt.usd - pa.usd);
              tt.eur = r2(tt.eur - pa.eur);
              tt.mlc = r2(tt.mlc - pa.mlc);
              esperado(ab);
              ipveVenta(ab, negE);
            } else if (pe.n_ventas > 0) {
              pe.n_ventas -= 1;
              pe.total_ventas = r2(pe.total_ventas - x.total);
              pe.efectivo = r2(pe.efectivo - pa.efe);
              pe.transferencia = r2(pe.transferencia - pa.trf);
              pe.exterior_cup = r2(pe.exterior_cup - pa.ext);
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
                fotoPut: function (k, blob) {
          return seguro(tx('fotos', 'readwrite', function (s) { return s.put({ k: k, b: blob }); }));
        },
        fotoGet: function (k) {
          return seguro(tx('fotos', 'readonly', function (s) { return s.get(k); })
            .then(function (r) { return r ? r.b : null; }));
        },
        fotoDel: function (k) {
          return seguro(tx('fotos', 'readwrite', function (s) { return s.delete(k); }));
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
                            encolar: function (tipo, ruta, cuerpo, usuario, metodo) {
          var b = {};
          try { b = JSON.parse(cuerpo) || {}; } catch (e) { b = {}; }
          var ms = function (v) { return v ? new Date(v).getTime() : Date.now(); };
          var it = { tipo: tipo, metodo: metodo || 'POST', ruta: ruta, cuerpo: cuerpo, usuario: usuario,
                     estado: 'pendiente', error: '', creada: Date.now() };
          if (tipo === 'venta') {
            var v = b.p_venta || {};
            it.fecha = ms(v.fecha);
            it.venta_id = v.id || null;
            it.nota = v.nota || '';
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
            // lineas tal como las muestra el Historial
            it.items = (v.items || []).map(function (i) {
              var c = Number(i.cantidad) || 0;
              return { producto_id: i.producto_id != null ? Number(i.producto_id) : null, nombre: i.nombre,
                       cantidad: c, subtotal_cup: c * (Number(i.precio_cup) || 0) };
            });
            it.resumen = (v.items || []).map(function (i) { return i.cantidad + ' ' + i.nombre; }).join(' \u00b7 ');
            it.efecto = (v.items || []).map(function (i) {
              var c = Number(i.cantidad) || 0;
              return { p: Number(i.producto_id), c: c, s: c * (Number(i.precio_cup) || 0),
                       j: i.jaba_id != null ? Number(i.jaba_id) : null };
            });
          } else if (tipo === 'abono') {
            var pgA = pagosDe(b.p_pagos);
            it.fecha = ms(b.p_hora);
            it.deuda_id = Number(b.p_deuda_id) || 0;
            it.venta_id = b.p_venta_id || null;
            it.pagos = b.p_pagos || [];
            it.metodos = etiqueta(b.p_pagos);
            it.total = r2(pgA.efe + pgA.trf + pgA.ext);
          } else if (tipo === 'anular') {
            // el Historial deja los datos de la venta en window.CFAnularInfo antes de llamar
            var inf = (window.CFAnularInfo && window.CFAnularInfo[b.p_id]) || {};
            it.fecha = ms(b.p_hora);
            it.venta_id = b.p_id;
            it.motivo = b.p_motivo || '';
            it.fecha_venta = Number(inf.fecha) || 0;
            it.total = Number(inf.total) || 0;
            it.pagos = inf.pagos || [];
            it.deuda = !!inf.deuda;
            it.efecto = inf.efecto || [];
          } else if (tipo === 'producto') {
            // producto creado o editado: lo que se manda tal cual al servidor
            var pp = b.p_producto || {};
            it.fecha = ms(b.p_hora);
            it.pid = Number(pp.id) || 0;
            it.prod = pp;
          } else if (tipo === 'seccion') {
            var ss = b.p_seccion || {};
            it.fecha = ms(b.p_hora);
            it.sid = Number(ss.id) || 0;
            it.sec = ss;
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
            it.fecha = ms(b.p_hora);
          }
          // lo que la pantalla dejó dicho sobre esta operación (Pedidos, Ajustes)
          var oi = window.CFOpInfo;
          if (oi && (Date.now() - (Number(oi.t) || 0)) < 30000 && (!oi.cola || oi.cola === tipo)) { it.info = oi; window.CFOpInfo = null; }
          // un pedido que ya tiene algo pendiente no se vuelve a encolar (si no, el servidor rechazaria el segundo)
          if (it.info && it.info.kind === 'ped') {
            return seguro(todas().then(function (all) {
              var dup = (all || []).some(function (x) {
                return x.estado === 'pendiente' && x.info && x.info.kind === 'ped' && String(x.info.pid) === String(it.info.pid);
              });
              return dup ? null : tx('cola', 'readwrite', function (s) { return s.add(it); });
            }));
          }
          return seguro(tx('cola', 'readwrite', function (s) { return s.add(it); }));
        },

        // Ajusta una lectura con lo que sigue pendiente de enviar
                              rebase: function (ruta, cuerpo) {
          var esP = ruta.indexOf('/rest/v1/productos?') === 0;
          var esPL = ruta.indexOf('/rest/v1/productos?select=id,seccion_id,nombre') === 0;
          var esJ = ruta.indexOf('/rest/v1/jabas?') === 0;
          var esS = ruta.indexOf('/rest/v1/secciones?select=id,nombre,orden,activa') === 0;
          var esV = ruta.indexOf('/rest/v1/ventas?select=total_cup') === 0;
          var esH = ruta.indexOf('/rest/v1/ventas?select=id,fecha') === 0;
          var esC = ruta === '/rest/v1/rpc/caja_resumen';
          var esE = ruta === '/rest/v1/rpc/caja_estado';
          var esD = ruta === '/rest/v1/rpc/deudores_con_saldo';
          var otro = !esP && !esJ && !esS && !esV && !esH && !esC && !esE && !esD;
          if (otro && ruta.indexOf('/rest/v1/') !== 0) { return Promise.resolve({ ok: true, v: cuerpo }); }
          return todas().then(function (all) {
            var pend = (all || []).filter(function (x) { return x.estado === 'pendiente'; });
            var ventas = pend.filter(function (x) { return x.tipo === 'venta'; });
            var anuls = pend.filter(function (x) { return x.tipo === 'anular'; });
            var prods = pend.filter(function (x) { return x.tipo === 'producto'; });
            var peds = pend.filter(function (x) { return x.info && x.info.kind === 'ped'; });
            var ajs = pend.filter(function (x) { return x.info && x.info.kind === 'ajuste'; });
            // pedidos web cancelados: lo reservado vuelve al stock (igual que una venta eliminada)
            var pedC = peds.filter(function (x) {
              return x.info.accion === 'cancelar' && x.info.tipo === 'compra' && x.info.items;
            });
            if (!pend.length) { return cuerpo; }
            // lectura que no es de las conocidas: solo se toca si hay pedidos o ajustes pendientes
            if (otro && !peds.length && !ajs.length) { return cuerpo; }
            var obj;
            try { obj = JSON.parse(cuerpo); } catch (e) { return cuerpo; }

            if (otro) {
              if (!Array.isArray(obj)) { return cuerpo; }
              var cambio = false;
              // lista de Pedidos: lo cobrado, cancelado o completado sin conexion ya no sale como pendiente
              if (peds.length && obj.some(function (q) { return q && q.codigo && (q.tipo === 'compra' || q.tipo === 'remesa'); })) {
                var fuera = {};
                peds.forEach(function (x) { fuera[String(x.info.pid)] = true; });
                var nuevo = obj.filter(function (q) { return !(q && fuera[String(q.id)]); });
                if (nuevo.length !== obj.length) { obj = nuevo; cambio = true; }
              }
              // tienda_ajustes: filas { clave, valor }; lo guardado sin conexion se aplica encima
              if (ajs.length && obj.some(function (q) { return q && q.clave !== undefined && q.valor !== undefined; })) {
                var conv = function (viejo, v) {
                  if (typeof viejo === 'boolean') { return v === 'true'; }
                  if (typeof viejo === 'number') { return Number(v); }
                  return v;
                };
                ajs.forEach(function (x) {
                  var c = x.info.clave, v = String(x.info.valor);
                  var e = obj.filter(function (q) { return q && q.clave === c; })[0];
                  if (e) { e.valor = conv(e.valor, v); } else { obj.push({ clave: c, valor: v }); }
                });
                cambio = true;
              }
              return cambio ? JSON.stringify(obj) : cuerpo;
            }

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

            // secciones creadas o editadas sin conexion
            if (esS) {
              var secs = pend.filter(function (x) { return x.tipo === 'seccion'; });
              if (!Array.isArray(obj) || !secs.length) { return cuerpo; }
              secs.forEach(function (x) {
                var q = x.sec || {}, e = null;
                for (var i = 0; i < obj.length; i++) { if (obj[i].id === q.id) { e = obj[i]; break; } }
                if (!e) {
                  if (q.nombre == null) { return; }
                  obj.push({ id: q.id, nombre: q.nombre, orden: Number(q.orden) || 0, activa: q.activa !== false });
                  return;
                }
                if (q.nombre != null) { e.nombre = q.nombre; }
                if (q.orden != null) { e.orden = Number(q.orden); }
                if (q.activa != null) { e.activa = !!q.activa; }
              });
              obj.sort(function (a, b) { return (Number(a.orden) || 0) - (Number(b.orden) || 0) || (a.id - b.id); });
              return JSON.stringify(obj);
            }

            // deudas hechas sin conexion: aparecen en Deudas con id negativo y marcadas "pendiente";
            // los abonos pendientes bajan el saldo; una venta eliminada quita su deuda
            if (esD) {
              if (!Array.isArray(obj)) { return cuerpo; }
              var conDeuda = ventas.filter(function (x) { return x.deuda; });
              var abonosP = pend.filter(function (x) { return x.tipo === 'abono'; });
              if (!conDeuda.length && !abonosP.length && !anuls.length) { return cuerpo; }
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
                  id: -x.seq, venta_id: x.venta_id, fecha: isoDe(x.fecha), total: x.total, pagado: pagado,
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
              abonosP.forEach(function (x) {
                for (var k = 0; k < obj.length; k++) {
                  var dd = (obj[k].deudas || []).filter(function (q) {
                    return (x.deuda_id && q.id === x.deuda_id) || (x.venta_id && q.venta_id && q.venta_id === x.venta_id);
                  })[0];
                  if (!dd) { continue; }
                  var falta = Math.max(0, r2(Number(dd.total) - Number(dd.pagado)));
                  var ap = Math.min(x.total, falta);
                  dd.pagado = r2(Number(dd.pagado) + ap);
                  dd.abonos = dd.abonos || [];
                  dd.abonos.push({ fecha: isoDe(x.fecha), metodo: x.metodos || 'Abono', monto: x.total });
                  obj[k].saldo = r2(Math.max(0, (Number(obj[k].saldo) || 0) - ap));
                  break;
                }
              });
              anuls.forEach(function (x) {
                if (!x.venta_id) { return; }
                for (var k = 0; k < obj.length; k++) {
                  var lst = obj[k].deudas || [];
                  for (var j = 0; j < lst.length; j++) {
                    if (lst[j].venta_id === x.venta_id) {
                      var resta = Math.max(0, r2(Number(lst[j].total) - Number(lst[j].pagado)));
                      obj[k].saldo = r2(Math.max(0, (Number(obj[k].saldo) || 0) - resta));
                      lst.splice(j, 1);
                      return;
                    }
                  }
                }
              });
              obj.sort(function (a, b) {
                return (Number(b.saldo) || 0) - (Number(a.saldo) || 0) || String(a.nombre).localeCompare(String(b.nombre));
              });
              return JSON.stringify(obj);
            }

            // Historial: las ventas pendientes aparecen y las eliminadas salen como anuladas
            if (esH) {
              if (!Array.isArray(obj)) { return cuerpo; }
              var mD = /fecha=gte\.([^&]+)/.exec(ruta), mH = /fecha=lt\.([^&]+)/.exec(ruta);
              var dsd = mD ? new Date(decodeURIComponent(mD[1])).getTime() : 0;
              var hst = mH ? new Date(decodeURIComponent(mH[1])).getTime() : Infinity;
              var tengo = {};
              obj.forEach(function (q) { tengo[q.id] = true; });
              var pagosH = function (pagos, ms) {
                return (pagos || []).map(function (q) {
                  var m = Number(q.monto) || 0, t = Number(q.tasa_cup) || 1;
                  return { metodo: q.metodo, moneda: q.moneda || 'CUP', monto: m, monto_cup: r2(m * t), creado_en: isoDe(ms) };
                });
              };
              ventas.forEach(function (x) {
                if (!x.venta_id || tengo[x.venta_id] || x.fecha < dsd || x.fecha >= hst) { return; }
                var pg = pagosDe(x.pagos);
                var saldoH = r2(x.total - (pg.efe + pg.trf + pg.ext));
                obj.push({
                  id: x.venta_id, fecha: isoDe(x.fecha), total_cup: x.total, estado: 'completada',
                  nota: x.nota || null, usuario_id: x.usuario, cierre_id: null, motivo_anulacion: null,
                  pendiente: true, venta_items: x.items || [], pagos: pagosH(x.pagos, x.fecha),
                  deudas: x.deuda ? [{ estado: saldoH > 0.005 ? 'pendiente' : 'pagada',
                                       deudores: { nombre: x.deudor_nuevo ? String(x.deudor_nuevo.nombre || '') : '' } }] : []
                });
              });
              pend.filter(function (x) { return x.tipo === 'abono' && x.venta_id; }).forEach(function (x) {
                var vv = obj.filter(function (q) { return q.id === x.venta_id; })[0];
                if (vv) { vv.pagos = (vv.pagos || []).concat(pagosH(x.pagos, x.fecha)); }
              });
              anuls.forEach(function (x) {
                var vv = obj.filter(function (q) { return q.id === x.venta_id; })[0];
                if (vv) { vv.estado = 'anulada'; vv.motivo_anulacion = x.motivo || null; }
              });
              obj.sort(function (a, b) { return new Date(b.fecha).getTime() - new Date(a.fecha).getTime(); });
              return JSON.stringify(obj);
            }

            var arr = obj;
            var stocks = pend.filter(function (x) { return x.tipo === 'stock'; });
            var hayP = prods.length > 0 && (esP || esJ);
            if (!Array.isArray(arr) || (!ventas.length && !anuls.length && !hayP && !(esP && (stocks.length || pedC.length)))) { return cuerpo; }
            if (esP) {
              var resta = {};
              // productos nuevos o editados sin conexion
              var CAMPOS = ['seccion_id', 'nombre', 'tipo_venta', 'libras_por_paquete', 'costo_cup',
                            'costo_extra_cup', 'insumo_cup', 'precio_cup', 'visible', 'nota', 'foto_url','visible_tienda'];
              prods.forEach(function (x) {
                var q = x.prod || {};
                if (esPL) {
                  var e = arr.filter(function (p) { return p.id === x.pid; })[0];
                  if (!e) {
                    e = { id: x.pid, stock: Number(q.stock) || 0, activo: true };
                    arr.push(e);
                  }
                  CAMPOS.forEach(function (k) { if (q[k] !== undefined) { e[k] = q[k]; } });
                }
                if (q.stock_delta) { resta[x.pid] = (resta[x.pid] || 0) - Number(q.stock_delta); }
              });
              ventas.forEach(function (x) {
                (x.efecto || []).forEach(function (e) { resta[e.p] = (resta[e.p] || 0) + e.c; });
              });
              // una venta eliminada devuelve su stock
              anuls.forEach(function (x) {
                (x.efecto || []).forEach(function (e) { resta[e.p] = (resta[e.p] || 0) - e.c; });
              });
              // pedido web cancelado: sus productos vuelven al inventario (por id, o por nombre si no vino el id)
              pedC.forEach(function (x) {
                x.info.items.forEach(function (e) {
                  var id = e.p;
                  if (!id) { var mm = arr.filter(function (p) { return p.nombre === e.n; })[0]; id = mm ? mm.id : 0; }
                  if (id) { resta[id] = (resta[id] || 0) - (Number(e.c) || 0); }
                });
              });
              // ajustes de stock pendientes: una entrada suma stock y una salida lo resta
              stocks.forEach(function (x) { resta[x.producto] = (resta[x.producto] || 0) - x.delta; });
              arr.forEach(function (p) {
                if (resta[p.id]) { p.stock = Math.round((Number(p.stock) - resta[p.id]) * 1000) / 1000; }
              });
            } else if (esJ) {
              // jabas de productos guardados sin conexion
              var mp = /producto_id=eq\.(\d+)/.exec(ruta);
              var soloP = mp ? Number(mp[1]) : 0;
              prods.forEach(function (x) {
                var q = x.prod || {};
                if (!q.tocar_jabas) { return; }
                var lista = q.jabas || [], ids = {};
                lista.forEach(function (j) { ids[j.id] = true; });
                arr = arr.filter(function (j) { return j.producto_id !== x.pid || ids[j.id]; });
                lista.forEach(function (j) {
                  var e = arr.filter(function (z) { return z.id === j.id; })[0];
                  if (e) { e.peso = j.peso; }
                  else if (!soloP || soloP === x.pid) { arr.push({ id: j.id, producto_id: x.pid, peso: j.peso }); }
                });
              });
              var usadas = {};
              ventas.forEach(function (x) {
                (x.efecto || []).forEach(function (e) { if (e.j != null) { usadas[e.j] = true; } });
              });
              arr = arr.filter(function (j) { return !usadas[j.id]; });
            } else {
              var m = /fecha=gte\.([^&]+)/.exec(ruta);
              var desde = m ? new Date(decodeURIComponent(m[1])).getTime() : 0;
              ventas.forEach(function (x) { if (x.fecha >= desde) { arr.push({ total_cup: x.total }); } });
              // una venta eliminada deja de contar en "ventas de hoy"
              anuls.forEach(function (x) {
                if (x.fecha_venta && x.fecha_venta < desde) { return; }
                for (var q = 0; q < arr.length; q++) {
                  if (Math.abs(Number(arr[q].total_cup) - x.total) < 0.005) { arr.splice(q, 1); break; }
                }
              });
            }
            return JSON.stringify(arr);
          }).then(function (v) { return { ok: true, v: v }; },
                  function () { return { ok: true, v: cuerpo }; });
        }
      };
    })();
           // Productos cuya foto aun no se ha subido: muestran la copia guardada en este equipo
    window.CFDB.fotosLocales = function (ruta, r) {
      if (ruta.indexOf('/rest/v1/productos?select=id,seccion_id,nombre') !== 0) { return Promise.resolve(r); }
      return window.CFDB.colaAll().then(function (c) {
        var rutas = {};
        ((c && c.v) || []).forEach(function (x) {
          if (x.tipo === 'foto' && x.estado === 'pendiente') { rutas[x.ruta] = true; }
        });
        if (!Object.keys(rutas).length) { return r; }
        var arr;
        try { arr = JSON.parse(r.v); } catch (e) { return r; }
        if (!Array.isArray(arr)) { return r; }
        var marca = '/storage/v1/object/public/productos/';
        window.CFFotoUrls = window.CFFotoUrls || {};
        var trabajos = [];
        arr.forEach(function (p) {
          var u = String(p.foto_url || ''), i = u.indexOf(marca);
          if (i < 0) { return; }
          var k = u.slice(i + marca.length);
          if (!rutas[k]) { return; }
          if (window.CFFotoUrls[k]) { p.foto_url = window.CFFotoUrls[k]; return; }
          trabajos.push(window.CFDB.fotoGet(k).then(function (g) {
            if (g && g.v) {
              window.CFFotoUrls[k] = URL.createObjectURL(g.v);
              p.foto_url = window.CFFotoUrls[k];
            }
          }));
        });
        return Promise.all(trabajos).then(function () { return { ok: true, v: JSON.stringify(arr) }; });
      }).catch(function () { return r; });
    };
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

class function TOffline.EncolarM(const Metodo, Tipo, Ruta, Cuerpo, Usuario: string): TJSPromise;
begin
  asm
    Result = window.CFDB.encolar(Tipo, Ruta, Cuerpo, Usuario, Metodo);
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
    Result = window.CFDB.rebase(Ruta, Cuerpo).then(function (r) {
      return window.CFDB.fotosLocales(Ruta, r);
    });
  end;
end;

class function TOffline.FotoGuardar(const Ruta: string; Archivo: TJSObject): TJSPromise;
begin
  asm
    Result = window.CFDB.fotoPut(Ruta, Archivo);
  end;
end;

class function TOffline.FotoLeer(const Ruta: string): TJSPromise;
begin
  asm
    Result = window.CFDB.fotoGet(Ruta);
  end;
end;

class function TOffline.FotoQuitar(const Ruta: string): TJSPromise;
begin
  asm
    Result = window.CFDB.fotoDel(Ruta);
  end;
end;

initialization
  TOffline.Iniciar;

end.
