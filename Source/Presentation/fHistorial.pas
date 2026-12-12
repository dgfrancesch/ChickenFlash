unit fHistorial;

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, WEBLib.WebCtrls, Vcl.StdCtrls, WEBLib.StdCtrls,
  Vcl.Controls;

type
  TForm9 = class(TWebForm)
    hvList: TWebHTMLDiv;
    hvRoot: TWebHTMLDiv;
    lblInicial: TWebHTMLDiv;
    hvBusca: TWebEdit;
    hvChips: TWebHTMLDiv;
    procedure WebFormCreate(Sender: TObject);
  end;

var
  Form9: TForm9;

implementation

{$R *.dfm}

uses
  uShell, uNavegacion, uHttp, uSession,uHistorialService,uCajaService;

function El(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function Cerca(E: TJSElement; const Selector: string): TJSElement;
begin
  asm
    Result = E.closest(Selector);
  end;
end;

procedure IniciarEstado;
begin
  asm
    window.__hv = { f: 'hoy', t: '', open: null, ventas: [], seq: 0,
                    cargando: true, error: false, cache: '',
                    perf: {}, perfOk: false,
                    cajaKnown: false, cajaId: null, del: null, busy: false,
                    msg: '', msgErr: false };
  end;
end;

function FiltroActual: string;
begin
  asm
    Result = window.__hv.f;
  end;
end;

function SeqActual: Integer;
begin
  asm
    Result = window.__hv.seq;
  end;
end;

function SiguienteSeq: Integer;
begin
  asm
    window.__hv.seq++;
    Result = window.__hv.seq;
  end;
end;

function PerfilesListos: Boolean;
begin
  asm
    Result = window.__hv.perfOk;
  end;
end;

procedure PonerPerfiles(const Body: string);
begin
  asm
    var m = {};
    try {
      JSON.parse(Body).forEach(function (p) { m[p.id] = p.nombre; });
      window.__hv.perfOk = true;
    } catch (e) {}
    window.__hv.perf = m;
  end;
end;

// "hoy" y "ayer" se filtran en el servidor; efectivo/transfer se filtran en el cliente
// "hoy" y "ayer" se filtran en el servidor; efectivo/transfer se filtran en el cliente
// (misma ruta que RutaHistorial de uPrecarga: si cambias una, cambia la otra)
function Ruta(const Filtro: string): string;
begin
  asm
   var q = '/rest/v1/ventas?select=id,codigo,fecha,total_cup,estado,nota,usuario_id,cierre_id,motivo_anulacion,' +
            'venta_items(producto_id,nombre,cantidad,subtotal_cup),' +
            'pagos(metodo,moneda,monto,monto_cup,creado_en),' +
            'deudas(estado,deudores(nombre))' +
            '&order=fecha.desc&limit=500';
    var hoy = new Date(); hoy.setHours(0, 0, 0, 0);
    if (Filtro === 'hoy') {
      q += '&fecha=gte.' + hoy.toISOString();
    } else if (Filtro === 'ayer') {
      var ayer = new Date(hoy); ayer.setDate(ayer.getDate() - 1);
      q += '&fecha=gte.' + ayer.toISOString() + '&fecha=lt.' + hoy.toISOString();
    }
    Result = q;
  end;
end;

procedure PonerDatos(const Body: string; Ok: Boolean; const Cache: string);
begin
  asm
    var h = window.__hv;
    h.error = !Ok;
    h.cache = Cache;
    h.cargando = false;
    try { h.ventas = Ok ? JSON.parse(Body) : []; } catch (e) { h.ventas = []; h.error = true; }
  end;
end;
// Qué caja está abierta (si hay): decide qué ventas se pueden eliminar
procedure PonerCaja(Ok: Boolean; const Json: string);
begin
  asm
    var h = window.__hv;
    h.cajaKnown = false;
    h.cajaId = null;
    if (Ok) {
      try {
        var o = JSON.parse(Json);
        h.cajaKnown = true;
        h.cajaId = (o && o.abierta) ? o.abierta.id : null;
      } catch (e) { }
    }
  end;
end;

procedure PonerMensaje(const Txt: string; EsError: Boolean);
begin
  asm
    window.__hv.msg = Txt;
    window.__hv.msgErr = EsError;
  end;
end;

procedure Pintar;
begin
  asm
    var h = window.__hv;
    var $ = function (id) { return document.getElementById(id); };
    var fmt = function (n) {
      return Math.round(Number(n) || 0).toLocaleString("en-US").split(",").join(" ");
    };
    var esc = function (s) {
      var x = String(s == null ? "" : s);
      x = x.split("&").join("&amp;");
      x = x.split("<").join("&lt;");
      x = x.split(">").join("&gt;");
      x = x.split(String.fromCharCode(34)).join("&quot;");
      return x;
    };
     var hora = function (f) {
      if (!f) return "";
      return new Date(f).toLocaleTimeString("es", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
    };
    var linea = function (i) {
      var c = Number(i.cantidad);
      return (isNaN(c) ? "" : c + " ") + (i.nombre || "");
    };
    var num = function (v) { return String(v.codigo || String(v.id).slice(0, 4).toUpperCase()); };
    var anulada = function (v) { return String(v.estado || "").toLowerCase().indexOf("anul") >= 0; };
    var uno = function (x) { return Array.isArray(x) ? (x[0] || null) : (x || null); };
    var tipo = function (p) {
      return String(p.metodo || "").toLowerCase().indexOf("transf") >= 0 ? "transfer" : "efectivo";
    };
    var pagadoDe = function (v) {
      return (v.pagos || []).reduce(function (s, p) { return s + (Number(p.monto_cup) || 0); }, 0);
    };
    // un pago hecho mucho despues de la venta es un abono de deuda
    var etiqueta = function (p, v) {
      var mon = String(p.moneda || "CUP").toUpperCase();
      var abono = p.creado_en && v.fecha && (new Date(p.creado_en) - new Date(v.fecha)) > 120000;
      var pre = abono ? "Abono " : "";
      if (mon !== "CUP") return { m: pre + mon + " " + Number(p.monto), c: " usd" };
      return tipo(p) === "transfer" ? { m: pre + "Transferencia", c: " tr" } : { m: pre + "Efectivo", c: "" };
    };

    var t = h.t.trim().toLowerCase();
    var lista = h.ventas.filter(function (v) {
      var pagos = v.pagos || [];
      if ((h.f === "efectivo" || h.f === "transfer") &&
          !pagos.some(function (p) { return tipo(p) === h.f; })) return false;
      if (!t) return true;
      if (num(v).toLowerCase().indexOf(t) >= 0) return true;
      return (v.venta_items || []).some(function (i) {
        return linea(i).toLowerCase().indexOf(t) >= 0;
      });
    });

    var suma = 0, cobrado = 0, porCobrar = 0;
    lista.forEach(function (v) {
      if (anulada(v)) return;
      var tot = Number(v.total_cup) || 0, pag = pagadoDe(v);
      suma += tot;
      cobrado += Math.min(pag, tot);
      porCobrar += Math.max(0, tot - pag);
    });
    $("hvSum").textContent = fmt(suma) + " CUP";
    if ($("hvSub")) { $("hvSub").textContent = "Cobrado " + fmt(cobrado) + " · Por cobrar " + fmt(porCobrar); }
    $("hvCnt").textContent = lista.length + (lista.length === 1 ? " venta" : " ventas");

    document.querySelectorAll("#hvChips button").forEach(function (b) {
      b.classList.toggle("on", b.getAttribute("data-v") === h.f);
    });

    var html = "";
    if (h.cargando) {
      html = `<div class="hv-empty">Cargando…</div>`;
    } else if (h.error) {
      html = `<div class="hv-empty">No se pudo cargar el historial.</div>`;
    } else if (!lista.length) {
      html = `<div class="hv-empty">No hay ventas en este filtro.</div>`;
    } else {
      if (h.cache) {
        html += `<div class="hv-cache">Sin conexión · datos guardados a las ${esc(h.cache)}</div>`;
      }
      html += lista.map(function (v) {
        var abierta = h.open === v.id;
        var items = v.venta_items || [];
        var anu = anulada(v);
        var total = Number(v.total_cup) || 0, pagado = pagadoDe(v);
        var falta = Math.round((total - pagado) * 100) / 100;
        var d = uno(v.deudas);
        var deudor = d ? ((uno(d.deudores) || {}).nombre || "") : "";
        var puede = !anu && h.cajaKnown && (v.cierre_id == null || v.cierre_id === h.cajaId);

        var tags = (v.pagos || []).map(function (p) {
          var e = etiqueta(p, v);
          return `<span class="hv-tag${e.c}">${esc(e.m)} · ${fmt(p.monto_cup)}</span>`;
        }).join("");
        if (anu) {
          tags += `<span class="hv-tag anu">Anulada</span>`;
        } else {
          if (d && d.estado === "pendiente") {
            tags += `<span class="hv-tag warn">Debe ${fmt(falta)}${deudor ? " · " + esc(deudor) : ""}</span>`;
          } else if (d && d.estado === "pagada") {
            tags += `<span class="hv-tag ok">Deuda pagada${deudor ? " · " + esc(deudor) : ""}</span>`;
          } else if (falta > 0.5) {
            tags += `<span class="hv-tag warn">Revisar: faltan ${fmt(falta)}</span>`;
          } else if (falta < -0.5) {
            tags += `<span class="hv-tag ok">Vuelto dejado ${fmt(-falta)}</span>`;
          }
          if (v.pendiente) {
            tags += `<span class="hv-tag pend">Por enviar</span>`;
          } else if (v.cierre_id == null) {
            tags += `<span class="hv-tag pend">Sin caja aún</span>`;
          }
        }

        var quien = h.perf[v.usuario_id] || "";
        var s = `<article class="hv-sale">` +
          `<button class="hv-head" type="button" data-hv="abrir" data-id="${esc(v.id)}">` +
            `<div class="hv-id"><b>#${esc(num(v))}</b>${tags}</div>` +
            `<span class="hv-tot">${fmt(v.total_cup)} CUP</span>` +
          `</button>` +
          `<div class="hv-sub"><span>${hora(v.fecha)}${quien ? " · " + esc(quien) : ""}</span>` +
                   `<button class="hv-more" type="button" data-hv="abrir" data-id="${esc(v.id)}">${abierta ? "Ocultar detalle" : "Ver detalle"}</button></div>`;
        if (abierta) {
          s += `<div class="hv-items">` + items.map(function (i) {
            return `<div class="hv-line"><span>${esc(linea(i))}</span><span>${fmt(i.subtotal_cup)} CUP</span></div>`;
          }).join("");
          (v.pagos || []).forEach(function (p) {
            var e = etiqueta(p, v);
            s += `<div class="hv-line"><span>${hora(p.creado_en)} · ${esc(e.m)}</span><span>${fmt(p.monto_cup)} CUP</span></div>`;
          });
          s += `<div class="hv-line"><span>Pagado</span><span>${fmt(pagado)} de ${fmt(total)} CUP</span></div>`;
          if (v.nota) s += `<div class="hv-line"><span>Nota: ${esc(v.nota)}</span></div>`;
          if (anu && v.motivo_anulacion) s += `<div class="hv-line"><span>Motivo: ${esc(v.motivo_anulacion)}</span></div>`;
          if (!anu && !puede && v.cierre_id != null) {
            s += `<div class="hv-line"><span>Pertenece a una caja cerrada: ya no se puede eliminar.</span></div>`;
          }
          s += `</div>`;
          if (puede) {
            if (h.del === v.id) {
              s += `<div class="hv-del">` +
                `<p>¿Eliminar esta venta? El stock vuelve al inventario${d ? " y la deuda se anula" : ""}${pagado > 0 ? ". Devuelve " + fmt(pagado) + " CUP al cliente" : ""}.</p>` +
                `<input id="hvMotivo" type="text" placeholder="Motivo (opcional)" autocomplete="off">` +
                `<div class="hv-del-acts"><button type="button" class="hv-cancel" data-hv="cancelar">Cancelar</button>` +
                `<button type="button" class="hv-danger" data-hv="anular" data-id="${esc(v.id)}"${h.busy ? " disabled" : ""}>${h.busy ? "Eliminando…" : "Sí, eliminar venta"}</button></div></div>`;
            } else {
              s += `<button type="button" class="hv-delbtn" data-hv="pedir" data-id="${esc(v.id)}">Eliminar venta</button>`;
            }
          }
        } else {
          s += `<div class="hv-sub hv-res">` + items.map(function (i) { return esc(linea(i)); }).join(" · ") + `</div>`;
        }
        return s + `</article>`;
      }).join("");
    }
    var aviso = h.msg ? `<div class="hv-msg${h.msgErr ? " err" : ""}">${esc(h.msg)}</div>` : "";
    $("hvList").innerHTML = aviso + html;
  end;
end;

[async]
procedure Cargar;
var
  R, RP: TApiResponse;
  RC: TResultadoCaja;
  Mi: Integer;
begin
  Mi := SiguienteSeq;
  asm
    window.__hv.cargando = true;
  end;
  Pintar;

  // nombres de los admins: se piden una sola vez
  if not PerfilesListos then
  begin
    RP := await(TApiResponse, THistorialService.Perfiles);
    if RP.Ok then
      PonerPerfiles(RP.Body);
  end;

  R := await(TApiResponse, THttp.Send('GET', Ruta(FiltroActual), '', TSession.Token));
  RC := await(TResultadoCaja, TCajaService.Estado);

  if Mi <> SeqActual then Exit; // llegó tarde: el usuario ya cambió de filtro

  PonerCaja(RC.Ok, RC.Json);
  if R.DeCache then
    PonerDatos(R.Body, R.Ok, R.CacheHora)
  else
    PonerDatos(R.Body, R.Ok, '');
  Pintar;
end;

function MotivoEscrito: string;
var
  E: TJSElement;
begin
  Result := '';
  E := El('hvMotivo');
  if E <> nil then
    Result := string(TJSHTMLInputElement(E).value);
end;

[async]
procedure Anular(const Id, Motivo: string);
var
  R: TResultadoAnular;
begin
  asm
    var h = window.__hv;
    h.busy = true;
    h.msg = '';
    // datos de la venta para que la copia local ajuste stock, caja y deudas sin conexion
    var v = h.ventas.filter(function (q) { return q.id === Id; })[0] || {};
    var uno = function (x) { return Array.isArray(x) ? (x[0] || null) : (x || null); };
    window.CFAnularInfo = window.CFAnularInfo || {};
    window.CFAnularInfo[Id] = {
      fecha: v.fecha ? new Date(v.fecha).getTime() : 0,
      total: Number(v.total_cup) || 0,
      deuda: !!uno(v.deudas),
      efecto: (v.venta_items || []).filter(function (i) { return i.producto_id != null; }).map(function (i) {
        return { p: Number(i.producto_id), c: Number(i.cantidad) || 0, s: Number(i.subtotal_cup) || 0 };
      }),
      pagos: (v.pagos || []).map(function (p) {
        var m = Number(p.monto) || 0;
        return { metodo: p.metodo, moneda: p.moneda || 'CUP', monto: m,
                 tasa_cup: m > 0 ? (Number(p.monto_cup) || 0) / m : 1 };
      })
    };
  end;
  Pintar;
  R := await(TResultadoAnular, THistorialService.Anular(Id, Motivo));
  if R.Ok then
  begin
    if R.Pendiente then
      PonerMensaje('Venta eliminada. Se enviará al servidor cuando vuelva el internet.', False)
    else
      PonerMensaje('Venta eliminada. El stock volvió al inventario.', False);
  end
  else
    PonerMensaje(R.Error, True);
  asm
    window.__hv.busy = false;
    window.__hv.del = null;
    if (window.CFAnularInfo) { delete window.CFAnularInfo[Id]; }
  end;
  Cargar;
end;

function AlClic(Event: TJSEvent): Boolean;
var
  B: TJSElement;
  Acc, Val: string;
begin
  Result := True;
  B := Cerca(TJSElement(Event.target), '[data-hv]');
  if B = nil then Exit;
  Acc := string(B.getAttribute('data-hv'));
  Val := string(B.getAttribute('data-v'));

  if Acc = 'filtro' then
  begin
    asm
      window.__hv.f = Val;
      window.__hv.open = null;
      window.__hv.del = null;
      window.__hv.msg = '';
    end;
    Cargar;
  end
  else if Acc = 'abrir' then
  begin
    asm
      var id = B.getAttribute('data-id');
      window.__hv.open = (window.__hv.open === id) ? null : id;
      window.__hv.del = null;
      window.__hv.msg = '';
    end;
    Pintar;
  end
  else if Acc = 'pedir' then
  begin
    asm
      window.__hv.del = B.getAttribute('data-id');
      window.__hv.msg = '';
    end;
    Pintar;
  end
  else if Acc = 'cancelar' then
  begin
    asm
      window.__hv.del = null;
    end;
    Pintar;
  end
  else if Acc = 'anular' then
    Anular(string(B.getAttribute('data-id')), MotivoEscrito)
  else if Acc = 'atras' then
  begin
    if window.history.length > 1 then
      window.history.back
    else
      window.location.hash := '/vender';
  end;
end;

function AlBuscar(Event: TJSEvent): Boolean;
begin
  Result := True;
  asm
    window.__hv.t = Event.target.value;
  end;
  Pintar;
end;

// Evita que el teclado se abra solo: el input nace readonly y se libera al tocarlo
procedure QuitarFocoBusca;
begin
  asm
    var inp = document.getElementById('hvBusca');
    if (!inp) { return; }
    inp.readOnly = true;
    inp.blur();

    var liberar = function () {
      if (inp.readOnly) {
        inp.readOnly = false;
        inp.focus();            // abre el teclado solo cuando el usuario toca
      }
    };
    inp.addEventListener('pointerdown', liberar);
    inp.addEventListener('blur', function () { inp.readOnly = true; });

    // El framework puede enfocar después de crear el form: se quita otra vez
    [0, 100, 300, 600].forEach(function (ms) {
      setTimeout(function () {
        if (document.activeElement === inp) { inp.blur(); }
      }, ms);
    });
  end;
end;

type
  TTick = procedure;

procedure RecargarSync;
begin
  Cargar;
end;

procedure TForm9.WebFormCreate(Sender: TObject);
var
  Fn: TTick;
begin
  TNavegacion.Registrar(Self);
  TShell.Activar('mas');

  IniciarEstado;
  El('hvRoot').addEventListener('click', @AlClic);
  El('hvBusca').addEventListener('input', @AlBuscar);
  QuitarFocoBusca;

  // al terminar de enviarse la cola, el historial se vuelve a leer
  Fn := @RecargarSync;
  asm
    if (window.__hvSync) { window.removeEventListener('cf-sync', window.__hvSync); }
    window.__hvSync = function () {
      if (!document.getElementById('hvRoot')) { return; }
      Fn();
    };
    window.addEventListener('cf-sync', window.__hvSync);
  end;

  Cargar; // por defecto: filtro "Hoy"
end;

end.
