unit fAdminPedidos;

// Pedidos web y remesas pendientes (ruta #/pedidos, solo admin).
// Igual que fDeudas: Pascal solo hace de puente con la BD (uAdminService) y con las tasas (uTasas);
// la pantalla vive en JavaScript dentro de un asm. El cobro es el mismo de Deudas (vuelto incluido).
// En Delphi: form nuevo, pega fAdminPedidos.html como plantilla y suelta UN TWebHTMLDiv llamado "ap".

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, Vcl.Controls, Vcl.StdCtrls, WEBLib.StdCtrls,
  WEBLib.WebCtrls;

type
  TForm22 = class(TWebForm)
    procedure WebFormCreate(Sender: TObject);
  private
    [async]
    procedure ActualizarTasas;
  public
  end;

var
  Form22: TForm22;

implementation

uses
  uShell, uNavegacion, uTasas, uAdminPedidosService, uCajaService;

{$R *.dfm}

// ---- Tasas (se usa la ultima guardada y elToque actualiza detras) ----

function EstadoDe(T: TTasasCup): string;
begin
  if T.Origen = 'toque' then
    Result := 'actualizada ' + T.Hora
  else if T.Origen = 'guardada' then
    Result := 'sin conexión, guardada de las ' + T.Hora
  else
    Result := 'SIN CONEXIÓN: tasa de ejemplo, no es real';
end;

procedure PonerTasasA(ValUsd, ValEur, ValMlc: Double; ManUsd, ManEur, ManMlc: Boolean;
  const Estado: string; Aviso: Boolean);
begin
  asm
    window.CFATasas = { USD: ValUsd, EUR: ValEur, MLC: ValMlc,
      man: { USD: ManUsd, EUR: ManEur, MLC: ManMlc }, estado: Estado, aviso: Aviso };
  end;
end;

procedure AplicarTasasA(ValUsd, ValEur, ValMlc: Double; ManUsd, ManEur, ManMlc: Boolean;
  const Estado: string; Aviso: Boolean);
begin
  asm
    if (window.CFAPedidos) {
      window.CFAPedidos.tasas({ USD: ValUsd, EUR: ValEur, MLC: ValMlc,
        man: { USD: ManUsd, EUR: ManEur, MLC: ManMlc } }, Estado, Aviso);
    }
  end;
end;

// ---- Puentes hacia la BD: JS los llama con un callback ----

type
  TCargarFn = procedure(Cb: TJSFunction);
  TEntregarFn = procedure(const Id, PagosJson: string; Cb: TJSFunction);
  TAccionFn = procedure(const Que, Id, Motivo: string; Cb: TJSFunction);
  TCompletarFn = procedure(const Id, Codigo, Retiro: string; Cb: TJSFunction);

[async]
procedure CargarInterno(Cb: TJSFunction);
var
  R: TResultadoAdmin;
  Ok: Boolean;
  Err, Json: string;
begin
  try
    R := await(TResultadoAdmin, TAdminService.Cargar);
    Ok := R.Ok;
    Err := R.Error;
    Json := R.Json;
  except
    Ok := False;
    Err := 'No se pudieron cargar los pedidos.';
    Json := '[]';
  end;
  asm
    Cb(Ok, Err, Json);
  end;
end;

procedure CargarPuente(Cb: TJSFunction);
begin
  CargarInterno(Cb);
end;

[async]
procedure EntregarInterno(const Id, PagosJson: string; Cb: TJSFunction);
var
  R: TResultadoAdmin;
  Ok, Pend: Boolean;
  Err: string;
begin
  Pend := False;
  try
    R := await(TResultadoAdmin, TAdminService.Entregar(Id, PagosJson));
    Ok := R.Ok;
    Err := R.Error;
    Pend := R.Pendiente;
  except
    Ok := False;
    Err := 'No se pudo registrar el cobro. Actualiza la lista antes de reintentar.';
  end;
  asm
    Cb(Ok, Err, Pend);
  end;
end;

procedure EntregarPuente(const Id, PagosJson: string; Cb: TJSFunction);
begin
  EntregarInterno(Id, PagosJson, Cb);
end;

[async]
procedure AccionInterno(const Que, Id, Motivo: string; Cb: TJSFunction);
var
  R: TResultadoAdmin;
  Ok: Boolean;
  Err: string;
begin
  try
    R := await(TResultadoAdmin, TAdminService.Accion(Que, Id, Motivo));
    Ok := R.Ok;
    Err := R.Error;
  except
    Ok := False;
    Err := 'No se pudo completar la operación.';
  end;
  asm
    Cb(Ok, Err);
  end;
end;

procedure AccionPuente(const Que, Id, Motivo: string; Cb: TJSFunction);
begin
  AccionInterno(Que, Id, Motivo, Cb);
end;

[async]
procedure CompletarInterno(const Id, Codigo, Retiro: string; Cb: TJSFunction);
var
  R: TResultadoAdmin;
  Ok: Boolean;
  Err: string;
begin
  try
    R := await(TResultadoAdmin, TAdminService.CompletarRemesa(Id, Codigo, StrToFloatDef(Retiro, 0)));
    Ok := R.Ok;
    Err := R.Error;
  except
    Ok := False;
    Err := 'No se pudo completar la remesa.';
  end;
  asm
    Cb(Ok, Err);
  end;
end;

procedure CompletarPuente(const Id, Codigo, Retiro: string; Cb: TJSFunction);
begin
  CompletarInterno(Id, Codigo, Retiro, Cb);
end;

[async]
procedure CajaEstadoInterno(Cb: TJSFunction);
var
  R: TResultadoCaja;
  Ok: Boolean;
  Json: string;
begin
  try
    R := await(TResultadoCaja, TCajaService.Estado);
    Ok := R.Ok;
    Json := R.Json;
  except
    Ok := False;
    Json := 'null';
  end;
  asm
    Cb(Ok, Json);
  end;
end;

procedure CajaEstadoPuente(Cb: TJSFunction);
begin
  CajaEstadoInterno(Cb);
end;

procedure PonerPuentes;
var
  FnC: TCargarFn;
  FnE: TEntregarFn;
  FnA: TAccionFn;
  FnM: TCompletarFn;
  FnK: TCargarFn;
begin
  FnC := @CargarPuente;
  FnE := @EntregarPuente;
  FnA := @AccionPuente;
  FnM := @CompletarPuente;
  FnK := @CajaEstadoPuente;
  asm
    window.CFAPCargar = FnC;
    window.CFAPEntregar = FnE;
    window.CFAPAccion = FnA;
    window.CFAPCompletar = FnM;
    window.CFAPCaja = FnK;
  end;
end;

// ---- Toda la pantalla ----

procedure InstalarPedidos;
begin
  asm
    (function () {
      var todos = document.querySelectorAll('[id="ap"]');
      var root = todos.length ? todos[todos.length - 1] : null;
      if (!root) { return; }
      var g = function (id) { return root.querySelector('[id="' + id + '"]'); };

      var ITEMS = [], HECHOS = {}, tipoF = 'all', fechaF = 'all', avisoT = 0;
      var cajaCerrada = false, ultimoPend = false, accion = null, rc = 'no';
      var ctx = null, guardando = false, fxC = 'USD', chC = 'CUP', man = null, dejar = false;
      var t0 = window.CFATasas || {};
      var R = { USD: Number(t0.USD) || 400, EUR: Number(t0.EUR) || 430, MLC: Number(t0.MLC) || 280 };
      var MAN = t0.man || { USD: false, EUR: false, MLC: false };
      var estadoT = t0.estado || 'consultando...', avisoT2 = !!t0.aviso;

      var r2 = function (x) { return Math.round(x * 100) / 100; };
      var fa = function (x) {
        return Number(x).toLocaleString('es', { minimumFractionDigits: 0, maximumFractionDigits: 2 }).replace(/\u00a0|\u202f/g, ' ');
      };
      var f = function (x, d) {
        d = d || 0;
        return x.toLocaleString('es', { minimumFractionDigits: d, maximumFractionDigits: d }).replace(/\u00a0|\u202f/g, ' ');
      };
      var fl = function (x, d) { return Math.floor(x * Math.pow(10, d) + 1e-9) / Math.pow(10, d); };
      var esc = function (s) {
        return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
          .replace(/>/g, '&gt;').replace(/\x22/g, '&quot;');
      };
     var fmtF = function (iso) {
  var p = {};
  new Intl.DateTimeFormat('es', { day: 'numeric', month: 'short',
    hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
    .formatToParts(new Date(iso)).forEach(function (x) { p[x.type] = x.value; });
  return p.day + ' ' + String(p.month).replace('.', '') + ' \u00b7 ' + p.hour + ':' + p.minute;
};
var diaKey = function (iso) {
  return new Intl.DateTimeFormat('en-CA').format(new Date(iso));
};
      var n = function (id) {
        var v = parseFloat(String(g(id).value).replace(',', '.'));
        return isNaN(v) || v < 0 ? 0 : v;
      };
      var aviso = function (txt) {
        var a = g('apAviso');
        a.textContent = txt;
        a.hidden = false;
        clearTimeout(avisoT);
        avisoT = setTimeout(function () { a.hidden = true; }, 6000);
      };
      var cupDe = function (pagos) {
        var s = 0;
        pagos.forEach(function (p) { s += p.monto * p.tasa_cup; });
        return Math.round(s * 100) / 100;
      };

      // ---------- lista ----------
      var itemsTxt = function (o) {
        return (o.items || []).map(function (i) {
          return fa(Number(i.cantidad)) + ' ' + esc(i.unidad || '') + ' ' + esc(i.nombre);
        }).join(', ');
      };
      var card = function (o) {
        var d = o.destinatario || {};
        var quien = (o.cliente ? '<b>' + esc(o.cliente) + '</b> \u2192 ' : '') + esc(d.nombre || '') +
          (d.parentesco ? ' (' + esc(d.parentesco) + ')' : '') + (d.telefono ? ' \u00b7 ' + esc(d.telefono) : '');
        var dir;
        if (o.tipo === 'compra' && o.tipo_entrega === 'recoger') { dir = 'Recoge en el mercado'; }
        else { dir = [d.direccion, d.municipio].filter(function (x) { return x; }).map(esc).join(', '); }
        var cab = function (badge, cls) {
          return '<div class="ap-top"><div class="ap-id"><b>' + esc(o.codigo) + '</b><span class="ap-badge ' + cls + '">' + badge +
            '</span></div><span class="ap-time">' + esc(fmtF(o.fecha)) + '</span></div>' +
            '<div class="ap-who">' + quien + (dir ? '<small>' + dir + '</small>' : '') + '</div>';
        };
        if (o.tipo === 'compra') {
          return '<article class="ap-card">' + cab(o.tipo_entrega === 'recoger' ? 'Recoger' : 'Domicilio', 'ent') +
            '<div class="ap-items">' + itemsTxt(o) + '</div>' +
            '<div class="ap-foot"><div class="ap-tot"><small>Total a cobrar</small><b>' + fa(Number(o.total)) + ' CUP</b></div>' +
            '<div class="ap-acts"><button type="button" class="ap-btn-no" data-cancel="' + o.id + '">Cancelar</button>' +
            '<button type="button" class="ap-btn-cob" data-cobrar="' + o.id + '">Cobrar</button></div></div></article>';
        }
        var cur = o.modo === 'mn' ? 'CUP' : 'USD';
        var mod = o.modo === 'mn' ? 'Moneda nacional \u00b7 ' + fa(Number(o.tasa)) : 'Entrega en USD';
        return '<article class="ap-card">' + cab(mod, 'rem') +
          '<div class="ap-foot"><div class="ap-tot"><small>Entregar (' + fa(Number(o.total)) + ' USD enviados)</small><b class="ok">' +
          fa(Number(o.recibe)) + ' ' + cur + '</b></div>' +
          '<div class="ap-acts"><button type="button" class="ap-btn-no" data-cancel="' + o.id + '">Cancelar</button>' +
          '<button type="button" class="ap-btn-ok" data-complete="' + o.id + '">Completar</button></div></div></article>';
      };
      var render = function () {
        var hoy = diaKey(new Date().toISOString());
        var vis = ITEMS.filter(function (x) { return fechaF === 'all' || diaKey(x.fecha) === hoy; });
        var nc = 0, nr = 0;
        vis.forEach(function (x) { if (x.tipo === 'compra') { nc++; } else { nr++; } });
        g('apKComp').textContent = nc;
        g('apKRem').textContent = nr;
        var L = vis.filter(function (x) { return tipoF === 'all' || x.tipo === tipoF; });
        if (!L.length) {
          g('apList').innerHTML = '<div class="dd-empty">No hay pedidos ni remesas pendientes en esta vista.</div>';
          return;
        }
        g('apList').innerHTML = L.map(card).join('');
      };
      var porId = function (id) { return ITEMS.filter(function (x) { return x.id === id; })[0]; };

      var cargar = function (silencioso) {
        if (!silencioso) { g('apList').innerHTML = '<div class="dd-empty">Cargando pedidos...</div>'; }
        window.CFAPCargar(function (ok, err, json) {
          if (!ok) { if (!silencioso) { g('apList').innerHTML = '<div class="dd-empty">' + esc(err) + '</div>'; } return; }
          var arr = [];
          try { arr = JSON.parse(json) || []; } catch (e) { arr = []; }
          ITEMS = arr.filter(function (x) { return !HECHOS[x.id]; });
          render();
        });
      };

      // ---------- cancelar / completar ----------
      var abrirConf = function (tipo, o) {
        accion = { tipo: tipo, it: o };
        var d = o.destinatario || {}, yes = g('apConfYes');
        g('apConfMsg').textContent = '';
        if (tipo === 'cancelar') {
          g('apConfTit').textContent = '\u00bfCancelar ' + o.codigo + '?';
          g('apConfTxt').textContent = o.tipo === 'remesa'
            ? 'Se cancelar\u00e1 la remesa. El cliente la ver\u00e1 como cancelada.'
            : 'Se cancelar\u00e1 el pedido y el stock reservado vuelve al inventario.';
          g('apConfMotBox').hidden = false;
          g('apRcBox').hidden = true;
          g('apConfMot').value = '';
          yes.textContent = 'S\u00ed, cancelar';
          yes.classList.remove('ok');
        } else {
          g('apConfTit').textContent = 'Completar ' + o.codigo;
          g('apConfTxt').textContent = '\u00bfYa entregaste ' + fa(Number(o.recibe)) + ' ' + (o.modo === 'mn' ? 'CUP' : 'USD') +
            ' a ' + (d.nombre || 'el beneficiario') + '?';
          g('apConfMotBox').hidden = true;
          // el retiro de caja solo aplica a remesas en moneda nacional (se entrega CUP)
          var mn = o.modo === 'mn';
          g('apRcBox').hidden = !mn;
          if (mn) {
            rc = 'no';
            var bs = g('apRcSeg').querySelectorAll('button');
            for (var i = 0; i < bs.length; i++) { bs[i].classList.toggle('sel', bs[i].getAttribute('data-r') === 'no'); }
            bs[0].disabled = cajaCerrada;
            g('apRcAmtBox').hidden = true;
            g('apRcAmt').value = String(o.recibe);
            g('apRcAviso').textContent = cajaCerrada ? 'Caja cerrada: no se puede registrar un retiro. Abre la caja primero si lo necesitas.' : '';
          }
          yes.textContent = 'S\u00ed, completar';
          yes.classList.add('ok');
        }
        g('apConf').hidden = false;
      };
      var cerrarConf = function () { g('apConf').hidden = true; accion = null; };
      var ejecutarConf = function () {
        if (!accion || guardando) { return; }
        var a = accion, o = a.it, retiro = 0;
        if (a.tipo === 'completar' && o.modo === 'mn' && rc === 'si') {
          retiro = parseFloat(String(g('apRcAmt').value).replace(',', '.')) || 0;
          if (retiro <= 0) { g('apConfMsg').textContent = 'Escribe el monto que sacaste de la caja.'; return; }
        }
        guardando = true;
        g('apConfYes').disabled = true;
        g('apConfMsg').textContent = 'Guardando...';
        var fin = function (ok, err) {
          window.CFOpInfo = null;
          guardando = false;
          g('apConfYes').disabled = false;
          if (!ok) { g('apConfMsg').textContent = err || 'No se pudo completar la operaci\u00f3n.'; return; }
          cerrarConf();
          HECHOS[o.id] = true;
          ITEMS = ITEMS.filter(function (x) { return x.id !== o.id; });
          render();
          aviso(o.codigo + (a.tipo === 'cancelar' ? ' cancelado' : ' completado') +
            (retiro > 0 ? ' \u00b7 Caja: -' + fa(retiro) + ' CUP' : ''));
          window.dispatchEvent(new Event('cf-pedidos'));
          cargar(true);
        };
        // se avisa a la cola offline qué es esta operación (para ajustar listas y caja mientras no se envía)
        window.CFOpInfo = { t: Date.now(), kind: 'ped', cola: a.tipo === 'completar' ? 'remesa_completar' : 'pedido_accion',
                            accion: a.tipo === 'completar' ? 'completar' : 'cancelar',
                            pid: o.id, codigo: o.codigo, tipo: o.tipo,
                            items: (a.tipo === 'cancelar' && o.tipo === 'compra') ? (o.items || []).map(function (i) {
                              var pid = i.producto_id != null ? i.producto_id : (i.id_producto != null ? i.id_producto : null);
                              return { p: pid != null ? Number(pid) : null, n: i.nombre, c: Number(i.cantidad) || 0 };
                            }) : null };
        if (a.tipo === 'completar') {
          window.CFAPCompletar(o.id, o.codigo, String(retiro), fin);
        } else {
          window.CFAPAccion(o.tipo === 'remesa' ? 'cancelar_remesa' : 'cancelar_pedido', o.id, g('apConfMot').value.trim(), fin);
        }
      };

      // ---------- cobro (igual que abonar en Deudas) ----------
      var totalText = function (diff) {
        if (chC === 'CUP' || !calc().fx) { return fa(diff) + ' CUP'; }
        return f(fl(diff / R[chC], 2), 2) + ' ' + chC;
      };
      var rotulo = function () {
        var s = function (k) { return MAN[k] ? 'manual' : 'elToque'; };
        g('apRates').innerHTML = '1 USD = ' + R.USD + ' CUP (' + s('USD') + ') \u00b7 1 EUR = ' + R.EUR +
          ' CUP (' + s('EUR') + ') \u00b7 1 MLC = ' + R.MLC + ' CUP (' + s('MLC') + ')<br>elToque: ' + esc(estadoT) +
          ' \u00b7 <a href="#/ajustes" style="color:var(--dd-gold);text-decoration:underline">Cambiar en Ajustes</a>';
        g('apRates').style.color = avisoT2 ? 'var(--dd-warn)' : '';
      };
      var sel = function (seg, c) {
        var bs = g(seg).querySelectorAll('button');
        for (var i = 0; i < bs.length; i++) { bs[i].classList.toggle('sel', bs[i].getAttribute('data-c') === c); }
      };
      var calc = function () {
        var cash = n('apCash'), fx = n('apFx'), trf = n('apTrf'), mlc = n('apMlc');
        var fxCup = r2(fx * R[fxC]), mlcCup = r2(mlc * R.MLC);
        var paid = r2(cash + fxCup + trf + mlcCup);
        return { cash: cash, fx: fx, trf: trf, mlc: mlc, fxCup: fxCup, mlcCup: mlcCup,
                 paid: paid, diff: r2(paid - ctx.it.total) };
      };
      var getSplit = function (diff) {
        var r = R[chC], fx, cup, tope = fl(diff / r, 2);
        if (man && man.field === 'fx') { fx = r2(Math.min(man.v, tope)); cup = diff - fx * r; }
        else if (man) { fx = r2(Math.min(man.fx, tope)); cup = Math.min(man.v, diff - fx * r); }
        else { fx = Math.floor(diff / r + 1e-9); cup = diff - fx * r; }
        return { fx: fx, cup: Math.max(0, r2(cup)) };
      };
      var changeText = function (diff) {
        if (chC === 'CUP' || !calc().fx) { return fa(diff) + ' CUP'; }
        var sp = getSplit(diff), P = [];
        if (sp.fx > 0) { P.push(f(sp.fx, sp.fx % 1 ? 2 : 0) + ' ' + chC); }
        if (sp.cup > 0) { P.push(fa(sp.cup) + ' CUP'); }
        return P.length ? P.join(' + ') : '0 CUP';
      };
      var fillSplit = function (which) {
        var d = calc().diff, sp = getSplit(d);
        if (which !== 'fx') { g('apChFx').value = sp.fx ? String(sp.fx) : ''; }
        if (which !== 'cup') { g('apChCup').value = sp.cup ? String(sp.cup) : ''; }
        var over = false, r = R[chC];
        if (man && man.field === 'fx') { over = man.v * r > d + 0.01; }
        else if (man) { over = man.v > d - sp.fx * r + 0.01; }
        g('apChgAmt').textContent = over
          ? 'No puedes devolver m\u00e1s del vuelto total (' + totalText(d) + ')'
          : 'Vuelto total: ' + totalText(d) + ' = ' + fa(d) + ' CUP';
      };
      var updPay = function () {
        if (!ctx) { return; }
        man = null;
        var c = calc(), s = g('apPayStat'), ok = g('apPayOk');
        g('apFxEq').textContent = c.fx ? fa(c.fx) + ' ' + fxC + ' \u00d7 ' + R[fxC] + ' = ' + fa(c.fxCup) + ' CUP'
                                        : '1 ' + fxC + ' = ' + R[fxC] + ' CUP';
        g('apMlcEq').textContent = c.mlc ? fa(c.mlc) + ' MLC \u00d7 ' + R.MLC + ' = ' + fa(c.mlcCup) + ' CUP'
                                          : 'Cuenta como transferencia';
        g('apSumCash').textContent = fa(r2(c.cash + c.fxCup)) + ' CUP';
        g('apSumTrf').textContent = fa(r2(c.trf + c.mlcCup)) + ' CUP';

        var hayVuelto = c.diff > 0.005;
        if (!hayVuelto) { dejar = false; g('apDejar').checked = false; }
        g('apKeep').hidden = !hayVuelto;
        g('apDejarAmt').textContent = '(' + fa(c.diff) + ' CUP)';
        var showChg = hayVuelto && c.fx > 0 && !dejar;
        if (!(hayVuelto && c.fx > 0) && chC !== 'CUP') { chC = 'CUP'; sel('apChgSeg', 'CUP'); }

        var invalido = false, color;
        if (c.paid <= 0) {
          color = 'var(--dd-mut)'; s.textContent = 'Escribe cu\u00e1nto paga el cliente'; invalido = true;
        } else if (c.diff < -0.005) {
          color = 'var(--dd-warn)'; s.textContent = 'Faltan ' + fa(-c.diff) + ' CUP'; invalido = true;
        } else if (c.diff <= 0.005) {
          color = 'var(--dd-ok)'; s.textContent = 'Pago exacto';
        } else if (dejar) {
          color = 'var(--dd-ok)'; s.textContent = 'Vuelto dejado: ' + fa(c.diff) + ' CUP (ganancia)';
        } else {
          color = 'var(--dd-gold)'; s.textContent = 'Vuelto: ' + totalText(c.diff);
        }
        s.style.color = color;
        var fill = g('apPayFill');
        fill.style.width = Math.min(100, ctx.it.total > 0 ? c.paid / ctx.it.total * 100 : 0) + '%';
        fill.style.background = color;

        g('apChg').hidden = !showChg;
        if (showChg) {
          g('apBrk').hidden = chC === 'CUP';
          g('apChFxL').textContent = 'Entregas en ' + chC;
          fillSplit();
        }
        ok.disabled = invalido || guardando;
        g('apPayMsg').textContent = '';
      };
      var abrirPago = function (o) {
        ctx = { it: o };
        var d = o.destinatario || {};
        g('apPayTitle').textContent = 'Cobrar pedido';
        g('apPayWho').textContent = o.codigo + (o.cliente ? ' \u00b7 ' + o.cliente : (d.nombre ? ' \u00b7 ' + d.nombre : ''));
        g('apPaySaldo').textContent = fa(o.total) + ' CUP';
        var ids = ['apCash', 'apFx', 'apTrf', 'apMlc', 'apChFx', 'apChCup'];
        for (var i = 0; i < ids.length; i++) { g(ids[i]).value = ''; }
        g('apCash').value = String(o.total);
        fxC = 'USD'; sel('apFxSeg', 'USD');
        chC = 'CUP'; sel('apChgSeg', 'CUP');
        dejar = false; g('apDejar').checked = false; man = null;
        rotulo();
        g('apPayForm').hidden = false;
        g('apPayDone').hidden = true;
        g('apMain').hidden = true;
        g('apPayView').hidden = false;
        window.scrollTo(0, 0);
        updPay();
      };
      var cerrarPago = function () {
        g('apPayView').hidden = true;
        g('apMain').hidden = false;
        ctx = null;
      };
      var setAll = function (id) {
        var ids = ['apCash', 'apFx', 'apTrf', 'apMlc'];
        for (var i = 0; i < ids.length; i++) { g(ids[i]).value = ''; }
        g(id).value = String(ctx.it.total);
        updPay();
      };
      var mostrarHecho = function (c, k, vueltoTxt) {
        var L = [];
        if (c.cash) { L.push('Efectivo (CUP): <b>' + fa(c.cash) + ' CUP</b>'); }
        if (c.fx) { L.push('Divisa en efectivo: <b>' + fa(c.fx) + ' ' + fxC + '</b> (' + fa(c.fxCup) + ' CUP)'); }
        if (c.trf) { L.push('Transferencia (CUP): <b>' + fa(c.trf) + ' CUP</b>'); }
        if (c.mlc) { L.push('MLC (transferencia): <b>' + fa(c.mlc) + ' MLC</b> (' + fa(c.mlcCup) + ' CUP)'); }
        if (c.diff > 0.005) {
          L.push('Recibido: <b>' + fa(c.paid) + ' CUP</b>');
          L.push('Total del pedido: <b>' + fa(k.it.total) + ' CUP</b>');
          if (dejar) { L.push('Vuelto dejado (ganancia): <b>' + fa(c.diff) + ' CUP</b>'); }
          else { L.push('Vuelto entregado: <b>' + esc(vueltoTxt) + '</b>'); }
        } else {
          L.push('Total cobrado: <b>' + fa(c.paid) + ' CUP</b>');
        }
        if (ultimoPend) { L.push('<b>Guardado en este equipo:</b> se enviar\u00e1 solo al servidor'); }
        if (cajaCerrada) { L.push('<b>Pendiente:</b> se agregar\u00e1 a la pr\u00f3xima caja que abras'); }
        g('apDoneTit').textContent = 'Pedido cobrado';
        g('apDoneWho').textContent = k.it.codigo;
        g('apDoneTxt').innerHTML = L.join('<br>');
        g('apPayForm').hidden = true;
        g('apPayDone').hidden = false;
        window.scrollTo(0, 0);
      };
      // Pagos tal como entraron, restando el vuelto de la MISMA moneda en que se devolvio
      var armarPagos = function (c) {
        var b = [
          { m: 'efectivo',      mo: 'CUP', tasa: 1,      left: c.cash },
          { m: 'exterior',      mo: fxC,   tasa: R[fxC], left: c.fx },
          { m: 'transferencia', mo: 'CUP', tasa: 1,      left: c.trf },
          { m: 'exterior',      mo: 'MLC', tasa: R.MLC,  left: c.mlc }
        ];
        var rest = 0;
        if (!dejar && c.diff > 0.005) {
          var fxOut = 0, cupOut = c.diff;
          if (chC !== 'CUP' && c.fx) {
            var sp = getSplit(c.diff);
            fxOut = sp.fx;
            cupOut = sp.cup;
          }
          if (fxOut > 0) {
            var t1 = (chC === fxC) ? Math.min(fxOut, b[1].left) : 0;
            b[1].left = Math.round((b[1].left - t1) * 10000) / 10000;
            rest += (fxOut - t1) * R[chC];
          }
          var tc = Math.min(cupOut, b[0].left);
          b[0].left = r2(b[0].left - tc);
          rest += cupOut - tc;
          b.forEach(function (x) {
            if (rest <= 0.004) { return; }
            var v = x.left * x.tasa, q = Math.min(v, rest);
            rest = r2(rest - q);
            x.left = x.tasa === 1 ? r2(x.left - q) : (v - q) / x.tasa;
          });
        }
        var out = [];
        b.forEach(function (x) {
          if (x.left * x.tasa <= 0.004) { return; }
          out.push({ metodo: x.m, moneda: x.mo,
                     monto: x.tasa === 1 ? r2(x.left) : Math.round(x.left * 10000) / 10000,
                     tasa_cup: x.tasa });
        });
        return out;
      };
      var confirmar = function () {
        if (guardando || !ctx) { return; }
        var c = calc();
        if (c.paid <= 0 || c.diff < -0.005) { updPay(); return; }
        var k = ctx;
        var vueltoTxt = c.diff > 0.005 && !dejar ? changeText(c.diff) : '';
        var pagos = armarPagos(c);
        // el servidor exige cubrir el total: si por redondeo de divisas falta menos de 1 CUP, se completa en efectivo
        var dif = r2(k.it.total - cupDe(pagos));
        if (dif > 0.004 && dif < 1) {
          var puesto = false;
          pagos.forEach(function (p) {
            if (!puesto && p.metodo === 'efectivo' && p.moneda === 'CUP') { p.monto = r2(p.monto + dif); puesto = true; }
          });
          if (!puesto) { pagos.push({ metodo: 'efectivo', moneda: 'CUP', monto: dif, tasa_cup: 1 }); }
        }
        guardando = true;
        ultimoPend = false;
        g('apPayOk').disabled = true;
        g('apPayMsg').textContent = 'Guardando...';
        window.CFOpInfo = { t: Date.now(), kind: 'ped', cola: 'pedido_cobro', accion: 'cobrar', pid: k.it.id, codigo: k.it.codigo,
                            tipo: k.it.tipo, total: k.it.total, pagos: pagos };
        window.CFAPEntregar(k.it.id, JSON.stringify(pagos), function (ok, err, pend) {
          window.CFOpInfo = null;
          guardando = false;
          if (!ok) { g('apPayOk').disabled = false; g('apPayMsg').textContent = err || 'No se pudo cobrar el pedido.'; return; }
          if (pend) { ultimoPend = true; }
          HECHOS[k.it.id] = true;
          ITEMS = ITEMS.filter(function (x) { return x.id !== k.it.id; });
          render();
          if (ctx === k) { mostrarHecho(c, k, vueltoTxt); }
          g('apPayMsg').textContent = '';
          window.dispatchEvent(new Event('cf-pedidos'));
          cajaEstado();
          if (!pend) { cargar(true); }
        });
      };

      // ---------- eventos ----------
      root.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) { return; }
        // la ventana de confirmar NO se cierra al tocar el fondo (arrastrar una seleccion fuera del campo disparaba el cierre)

        var cb = t.closest('[data-cobrar]');
        if (cb) { var o1 = porId(cb.getAttribute('data-cobrar')); if (o1) { abrirPago(o1); } return; }
        var cm = t.closest('[data-complete]');
        if (cm) { var o2 = porId(cm.getAttribute('data-complete')); if (o2) { abrirConf('completar', o2); } return; }
        var ca = t.closest('[data-cancel]');
        if (ca) { var o3 = porId(ca.getAttribute('data-cancel')); if (o3) { abrirConf('cancelar', o3); } return; }

        var b = t.closest('button');
        if (!b) { return; }
        var id = b.id, pid = b.parentNode ? b.parentNode.id : '';
        if (id === 'apConfX' || id === 'apConfNo') { cerrarConf(); }
        else if (id === 'apConfYes') { ejecutarConf(); }
        else if (id === 'apPayClose' || id === 'apDoneBack') { cerrarPago(); }
        else if (id === 'apBack') {
          if (window.history.length > 1) { window.history.back(); }
          else { window.location.hash = '/vender'; }
        }
        else if (id === 'apPayOk') { confirmar(); }
        else if (id === 'apAllCash') { if (ctx) { setAll('apCash'); } }
        else if (id === 'apAllTrf') { if (ctx) { setAll('apTrf'); } }
        else if (pid === 'apRcSeg') {
          rc = b.getAttribute('data-r');
          var rb = g('apRcSeg').querySelectorAll('button');
          for (var j = 0; j < rb.length; j++) { rb[j].classList.toggle('sel', rb[j] === b); }
          g('apRcAmtBox').hidden = rc !== 'si';
        }
        else if (pid === 'apFxSeg') { fxC = b.getAttribute('data-c'); sel('apFxSeg', fxC); updPay(); }
        else if (pid === 'apChgSeg') { chC = b.getAttribute('data-c'); sel('apChgSeg', chC); updPay(); }
        else if (pid === 'apTipo' || pid === 'apFecha') {
          if (pid === 'apTipo') { tipoF = b.getAttribute('data-t'); } else { fechaF = b.getAttribute('data-d'); }
          var bs = g(pid).querySelectorAll('button');
          for (var i = 0; i < bs.length; i++) { bs[i].classList.toggle('on', bs[i] === b); }
          render();
        }
      });
      root.addEventListener('input', function (e) {
        var id = e.target ? e.target.id : '';
        if (id === 'apCash' || id === 'apFx' || id === 'apTrf' || id === 'apMlc') { updPay(); }
        else if (id === 'apChFx') { man = { field: 'fx', v: n('apChFx') }; fillSplit('fx'); }
        else if (id === 'apChCup') { man = { field: 'cup', v: n('apChCup'), fx: n('apChFx') }; fillSplit('cup'); }
      });
      root.addEventListener('change', function (e) {
        if (e.target && e.target.id === 'apDejar') { dejar = !!e.target.checked; updPay(); }
      });

      // Para que Pascal cambie las tasas cuando elToque responde
      window.CFAPedidos = {
        tasas: function (t, estado, avisoFlag) {
          R = { USD: Number(t.USD), EUR: Number(t.EUR), MLC: Number(t.MLC) };
          MAN = t.man || MAN;
          estadoT = estado; avisoT2 = !!avisoFlag;
          rotulo();
          if (ctx && g('apPayDone').hidden) { updPay(); }
        }
      };
      var cajaEstado = function () {
        window.CFAPCaja(function (ok, json) {
          if (!ok) { return; }
          var o = null;
          try { o = JSON.parse(json); } catch (e) { o = null; }
          if (!o) { return; }
          cajaCerrada = !o.abierta;
          var pe = o.pendientes || {}, nn = Number(pe.n_ventas || 0) + Number(pe.n_cobros || 0);
          g('apCaja').hidden = !cajaCerrada;
          var l = g('apCajaLink');
          l.hidden = !(cajaCerrada && nn > 0);
          l.textContent = nn + (nn === 1 ? ' pendiente' : ' pendientes') + ' \u00b7 Ver en Caja';
        });
      };
      var red = function () {
        if (!root.isConnected) {
          window.removeEventListener('online', red);
          window.removeEventListener('offline', red);
          return;
        }
        g('apNet').textContent = navigator.onLine ? 'En l\u00ednea' : 'Sin conexi\u00f3n';
        g('apNet').classList.toggle('dd-off', !navigator.onLine);
      };
      window.addEventListener('online', red);
      window.addEventListener('offline', red);
      var alSync = function () {
        if (!root.isConnected) { window.removeEventListener('cf-sync', alSync); return; }
        if (!ctx) { cargar(true); cajaEstado(); }
      };
      window.addEventListener('cf-sync', alSync);
      // refresco automatico: aparece lo nuevo sin tocar nada
      var iv = setInterval(function () {
        if (!root.isConnected) { clearInterval(iv); return; }
        if (!ctx && g('apConf').hidden && !guardando) { cargar(true); }
      }, 20000);
      red();
      cargar(false);
      cajaEstado();
    })();
  end;
end;

procedure TForm22.WebFormCreate(Sender: TObject);
var
  T: TTasasCup;
  Estado: string;
begin
  TNavegacion.Registrar(Self);
  TShell.Actual := Self;
  TShell.Activar('mas');         // marca "Más" en el menú inferior

  T := TTasas.Guardada;
  if T.Origen = 'ejemplo' then
    Estado := 'sin tasa guardada, consultando...'
  else
    Estado := 'consultando...';
  PonerTasasA(T.EfUsd, T.EfEur, T.EfMlc, T.ManUsd, T.ManEur, T.ManMlc, Estado, T.Origen = 'ejemplo');
  PonerPuentes;
  InstalarPedidos;
  ActualizarTasas;
end;

procedure TForm22.ActualizarTasas;
var
  T: TTasasCup;
begin
  T := await(TTasasCup, TTasas.Consultar);
  if TShell.Actual <> Self then Exit;
  AplicarTasasA(T.EfUsd, T.EfEur, T.EfMlc, T.ManUsd, T.ManEur, T.ManMlc, EstadoDe(T), T.Origen <> 'toque');
end;

end.
