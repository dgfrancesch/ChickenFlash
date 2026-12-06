unit fCaja;

// Pantalla de caja (ruta #/caja): abrir, movimientos, vista previa IPVE, cerrar,
// historial y CSV. Pascal solo hace de puente con la BD (uCajaService); la pantalla
// vive en JavaScript dentro de un asm, igual que fDeudas.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, WEBLib.StdCtrls, WEBLib.WebCtrls, Vcl.Controls,
  Vcl.StdCtrls;

type
  TForm13 = class(TWebForm)
    cjDivSub: TWebHTMLDiv;
    lblInicial: TWebHTMLDiv;
    cjCloseNota: TWebEdit;
    cjConfirm: TWebButton;
    cjHistTitle: TWebLabel;
    cjCloseErr: TWebHTMLDiv;
    cjLastCsv: TWebButton;
    cjIpveList: TWebHTMLDiv;
    cjOpenNota: TWebEdit;
    cjHistWhy: TWebHTMLDiv;
    cjAbierta: TWebHTMLDiv;
    cjTabs: TWebHTMLDiv;
    cjAddOut: TWebButton;
    cjCerrar: TWebHTMLDiv;
    cjBackOpen: TWebButton;
    cjOpen: TWebButton;
    cjOver15: TWebHTMLDiv;
    cjCountBtn: TWebButton;
    cjMovMotivo: TWebEdit;
    cjErr: TWebHTMLDiv;
    cjMovCnt: TWebHTMLSpan;
    cjAddIn: TWebButton;
    cjMovSave: TWebButton;
    cjToastTxt: TWebHTMLSpan;
    cjToast: TWebHTMLDiv;
    cjMovForm: TWebHTMLDiv;
    cjDivSubL: TWebHTMLSpan;
    cjMovMonto: TWebSpinEdit;
    cjMovCancel: TWebButton;
    cjHistList: TWebHTMLDiv;
    cjCVentasL: TWebHTMLSpan;
    cjMovList: TWebHTMLDiv;
    cjCounted: TWebSpinEdit;
    cjOpenCount: TWebButton;
    cjOpenFondo: TWebSpinEdit;
    cjTabHist: TWebHTMLDiv;
    cjCerrada: TWebHTMLDiv;
    cjTabDot: TWebHTMLSpan;
    cjHistCsv: TWebButton;
    cjErrTxt: TWebHTMLSpan;
    cjTabCaja: TWebHTMLDiv;
    cjNet: TWebHTMLSpan;
    cjIpveTabs: TWebHTMLDiv;
    cjLastWhy: TWebHTMLDiv;
    cj: TWebHTMLDiv;
    cjLastTime: TWebHTMLSpan;
    cjTabLbl: TWebHTMLSpan;
    cjGoClose: TWebButton;
    cjHistLines: TWebHTMLDiv;
    procedure WebFormCreate(Sender: TObject);
  end;

var
  Form13: TForm13;

implementation

uses
  uShell, uNavegacion, uCajaService;

{$R *.dfm}

type
  TLeerFn = procedure(const Ruta: string; Cb: TJSFunction);
  TEjecutarFn = procedure(const Funcion, Body: string; Cb: TJSFunction);

[async]
procedure LeerInterno(const Ruta: string; Cb: TJSFunction);
var
  R: TResultadoCaja;
  Ok, Cache: Boolean;
  Err, Json: string;
begin
  try
    R := await(TResultadoCaja, TCajaService.Leer(Ruta));
    Ok := R.Ok;
    Err := R.Error;
    Json := R.Json;
    Cache := R.DeCache;
  except
    Ok := False;
    Err := 'No se pudo cargar la caja.';
    Json := 'null';
    Cache := False;
  end;
  asm
    Cb(Ok, Err, Json, Cache);
  end;
end;

procedure LeerPuente(const Ruta: string; Cb: TJSFunction);
begin
  LeerInterno(Ruta, Cb);
end;

[async]
procedure EjecutarInterno(const Funcion, Body: string; Cb: TJSFunction);
var
  R: TResultadoCaja;
  Ok, Pend: Boolean;
  Err, Json: string;
begin
  try
    R := await(TResultadoCaja, TCajaService.Ejecutar(Funcion, Body));
    Ok := R.Ok;
    Err := R.Error;
    Json := R.Json;
    Pend := R.Pendiente;
  except
    Ok := False;
    Err := 'No se pudo completar la operación. Intenta de nuevo.';
    Json := 'null';
    Pend := False;
  end;
  asm
    Cb(Ok, Err, Json, Pend);
  end;
end;

procedure EjecutarPuente(const Funcion, Body: string; Cb: TJSFunction);
begin
  EjecutarInterno(Funcion, Body, Cb);
end;

procedure PonerPuentes;
var
  FnL: TLeerFn;
  FnE: TEjecutarFn;
begin
  FnL := @LeerPuente;
  FnE := @EjecutarPuente;
  asm
    window.CFCajaLeer = FnL;
    window.CFCajaEjecutar = FnE;
  end;
end;

procedure InstalarCaja;
begin
  asm
    (function () {
      var todos = document.querySelectorAll('[id="cj"]');
      var root = todos.length ? todos[todos.length - 1] : null;
      if (!root) { return; }
      var g = function (id) { return root.querySelector('[id="' + id + '"]'); };

      var TZ = 'America/Havana';
      var MES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
      var S = { abierta: null, ultima: null, sug: 0, pend: null }, adoptado = false;
      var HIST = [], histId = null;
      var tab = 'caja', sub = 'abierta', ipveF = 'vendidos', movType = 'in';
      var busy = false, cargado = false, fondoTocado = false, pendConteo = null, toastT = 0, errT = 0;

      // ---------- utilidades ----------
      var num = function (x) { x = Number(x); return isNaN(x) ? 0 : x; };
      var r2 = function (x) { return Math.round(x * 100) / 100; };
      var grp = function (s) { return s.replace(/\B(?=(\d{3})+(?!\d))/g, ' '); };
      var q = function (x) {
        var p = String(Math.round(num(x) * 100) / 100).split('.');
        p[0] = grp(p[0]);
        return p.join(',');
      };
      var f = q;
      var esc = function (s) {
        return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
          .replace(/>/g, '&gt;').replace(/\x22/g, '&quot;');
      };
      var uuid = function () {
        return (window.crypto && crypto.randomUUID) ? crypto.randomUUID()
          : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (ch) {
              var r = Math.random() * 16 | 0;
              return (ch === 'x' ? r : (r & 3 | 8)).toString(16);
            });
      };
      var p2 = function (x) { return (x < 10 ? '0' : '') + x; };
      var hv = function (iso) {
        var p = {};
        new Intl.DateTimeFormat('en-US', { timeZone: TZ, year: 'numeric', month: 'numeric', day: 'numeric',
          hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
          .formatToParts(new Date(iso)).forEach(function (x) { p[x.type] = x.value; });
        return { y: +p.year, m: +p.month, d: +p.day, h: +p.hour, n: +p.minute };
      };
      var ampm = function (x) { return p2(x.h % 12 || 12) + ':' + p2(x.n) + (x.h < 12 ? ' am' : ' pm'); };
      var fechaH = function (iso) {
        if (!iso) { return ''; }
        var x = hv(iso), t = hv(new Date().toISOString());
        var dia = (x.y === t.y && x.m === t.m && x.d === t.d) ? 'hoy' : x.d + ' ' + MES[x.m - 1];
        return dia + ' \u00b7 ' + ampm(x);
      };
      var dur = function (iso) {
        var m = Math.max(0, Math.floor((Date.now() - new Date(iso).getTime()) / 60000));
        return m < 60 ? m + ' min' : Math.floor(m / 60) + ' h' + (m % 60 ? ' ' + (m % 60) + ' min' : '');
      };
      var cls = function (d) { return d === 0 ? 'ok' : (Math.abs(d) <= 500 ? 'warn' : 'bad'); };
      var difTxt = function (d) { return d === 0 ? '0 CUP' : (d > 0 ? '+' : '\u2212') + f(Math.abs(d)) + ' CUP'; };
      var vacio = function (t) { return '<div class="cj-empty">' + t + '</div>'; };

      var toast = function (t) {
        var el = g('cjToast');
        g('cjToastTxt').textContent = t;
        el.hidden = false;
        clearTimeout(toastT);
        toastT = setTimeout(function () { el.hidden = true; }, 2400);
      };
      var err = function (t) {
        var el = g('cjErr');
        g('cjErrTxt').textContent = t || '';
        el.hidden = !t;
        clearTimeout(errT);
        if (t) { errT = setTimeout(function () { el.hidden = true; }, 7000); }
      };
      var setBusy = function (v) {
        busy = v;
        g('cjOpen').disabled = v;
        g('cjMovSave').disabled = v;
        g('cjConfirm').disabled = v;
      };

      // Misma accion repetida = mismo op_id y misma hora, asi un reintento no duplica nada
      var opDe = function (clave, params) {
        var k = JSON.stringify(params), o = null;
        try { o = JSON.parse(sessionStorage.getItem('cf_op_' + clave) || 'null'); } catch (e) { o = null; }
        if (!o || o.k !== k) {
          o = { k: k, id: uuid(), hora: new Date().toISOString() };
          try { sessionStorage.setItem('cf_op_' + clave, JSON.stringify(o)); } catch (e) { }
        }
        return o;
      };
      var opLimpia = function (clave) { try { sessionStorage.removeItem('cf_op_' + clave); } catch (e) { } };

      var ejecutar = function (fn, prm, cb) {
        window.CFCajaEjecutar(fn, JSON.stringify(prm), function (ok, er, json, pend) {
          var o = null;
          if (ok) { try { o = JSON.parse(json); } catch (e) { o = null; } }
          cb(ok, er, o, pend);
        });
      };

      // ---------- Excel (mismo formato que tu hoja de inventario) ----------
      var rd = function (x) { return Math.round(x * 1e6) / 1e6; };
      var fechaC = function (iso) {
        var x = hv(iso);
        return p2(x.d) + '/' + p2(x.m) + '/' + x.y + ' ' + p2(x.h) + ':' + p2(x.n);
      };
      var cargarLib = function (cb) {
        if (window.ExcelJS) { cb(true); return; }
        var urls = ['exceljs.min.js', 'https://cdn.jsdelivr.net/npm/exceljs@4.4.0/dist/exceljs.min.js'], i = 0;
        var probar = function () {
          if (i >= urls.length) { cb(false); return; }
          var s = document.createElement('script');
          s.src = urls[i++];
          s.onload = function () { if (window.ExcelJS) { cb(true); } else { s.remove(); probar(); } };
          s.onerror = function () { s.remove(); probar(); };
          document.head.appendChild(s);
        };
        probar();
      };

      var libroDe = function (d) {
        var wb = new ExcelJS.Workbook();
        wb.creator = 'Chicken Flash';
        var YEL = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFFFF00' } };
        var NUM = '#,##0', thin = { style: 'thin', color: { argb: 'FF7F7F7F' } }, ctr = { horizontal: 'center' };
        var t = d.totales || {};
        var fil = (d.ipve && d.ipve.filas) || [];

        // ===== Hoja IPVE =====
        var ws = wb.addWorksheet('IPVE', { views: [{ state: 'frozen', ySplit: 3 }] });
        [27.4, 14.4, 15.1, 10.9, 12, 10.9, 12, 12.3, 11, 16.9, 12, 12, 13, 3, 11].forEach(function (w, i) {
          ws.getColumn(i + 1).width = w;
        });
        var xf = hv(d.cerrado_en || d.abierto_en);
        ws.getCell('A1').value = 'Al d\u00eda - ' + p2(xf.d) + '/' + p2(xf.m) + '/' + xf.y + (d.cerrado_en ? '' : ' (caja abierta)');
        ws.getCell('A1').font = { bold: true };
        ['Producto', 'Unidad', 'Cantidad', 'Costo', 'Costo Extra', 'Insumo', 'Precio Total', 'Precio Venta', 'Neto',
         'Cantidad Vendida', 'Total', 'Neto T', 'TIM', '', 'IPVE'].forEach(function (h, i) {
          var hc = ws.getCell(3, i + 1);
          hc.value = h || null;
          hc.font = { bold: true };
          hc.alignment = { horizontal: 'center', vertical: 'middle' };
          hc.border = { bottom: thin };
        });

        var grupos = [], cur = null;
        fil.forEach(function (x) {
          var sn = x.sec || 'Productos';
          if (!cur || cur.n !== sn) { cur = { n: sn, f: [] }; grupos.push(cur); }
          cur.f.push(x);
        });
        var r = 4, secRows = [], porSec = [];
        grupos.forEach(function (gr) {
          var sr = r++, first = r, tk = 0, tl = 0, tm = 0;
          gr.f.forEach(function (x) {
            var C = num(x.ini), D = num(x.costo), E = num(x.extra), F = num(x.insumo), Hh = num(x.precio), J = num(x.ven);
            var G = D + E + F, I = Hh - G, K = J * Hh, L = J * I, O = C - J, M = O * G;
            tk += K; tl += L; tm += M;
            var set = function (col, val, fmt, al) {
              var c = ws.getCell(col + r);
              c.value = val;
              if (fmt) { c.numFmt = fmt; }
              if (al) { c.alignment = al; }
              return c;
            };
            set('A', x.p, null, ctr);
            set('B', String(x.u == null ? '' : x.u), null, ctr);
            set('C', C);
            set('D', D, NUM); set('E', E, NUM); set('F', F, NUM);
            set('G', { formula: 'SUM(D' + r + ',E' + r + ',F' + r + ')', result: rd(G) }, NUM, ctr);
            set('H', Hh, NUM, ctr);
            set('I', { formula: 'H' + r + '-G' + r, result: rd(I) }, NUM, ctr);
            if (J) { set('J', J); }
            set('K', { formula: 'J' + r + '*H' + r, result: rd(K) }, NUM);
            set('L', { formula: 'J' + r + '*I' + r, result: rd(L) }, NUM);
            set('M', { formula: 'O' + r + '*G' + r, result: rd(M) }, NUM);
            var co = set('O', { formula: 'SUM(C' + r + ',-J' + r + ')', result: rd(O) });
            if (O < 0) { co.font = { bold: true, color: { argb: 'FFC00000' } }; }
            r++;
          });
          for (var cn = 1; cn <= 15; cn++) {
            var sc = ws.getCell(sr, cn);
            sc.fill = YEL;
            sc.font = { bold: true };
          }
          ws.getCell(sr, 1).value = gr.n + ':';
          ws.getCell(sr, 1).alignment = { horizontal: 'left' };
          if (gr.f.length) {
            var tots = { K: tk, L: tl, M: tm };
            ['K', 'L', 'M'].forEach(function (cl) {
              var c = ws.getCell(cl + sr);
              c.value = { formula: 'SUM(' + cl + first + ':' + cl + (r - 1) + ')', result: rd(tots[cl]) };
              c.numFmt = NUM;
            });
          }
          secRows.push(sr);
          porSec.push({ n: gr.n, k: tk, l: tl, m: tm });
        });
        var tr = r, gk = 0, gl = 0, gm = 0;
        porSec.forEach(function (s) { gk += s.k; gl += s.l; gm += s.m; });
        ws.getCell('A' + tr).value = 'TOTAL';
        ws.getCell('A' + tr).alignment = ctr;
        var gt = { K: gk, L: gl, M: gm };
        ['K', 'L', 'M'].forEach(function (cl) {
          var c = ws.getCell(cl + tr);
          c.value = secRows.length
            ? { formula: 'SUM(' + secRows.map(function (n) { return cl + n; }).join(',') + ')', result: rd(gt[cl]) } : 0;
          c.numFmt = NUM;
        });
        for (var c2 = 1; c2 <= 15; c2++) {
          var tc = ws.getCell(tr, c2);
          tc.font = { bold: true };
          tc.border = { top: thin };
        }

        // ===== Hoja Resumen =====
        var rs = wb.addWorksheet('Resumen');
        [30, 20, 26, 30, 18].forEach(function (w, i) { rs.getColumn(i + 1).width = w; });
        var cab = function (row, txt, n) {
          for (var k = 1; k <= n; k++) { var h = rs.getCell(row, k); h.fill = YEL; h.font = { bold: true }; }
          rs.getCell(row, 1).value = txt;
        };
        rs.getCell('A1').value = 'CAJA #' + d.id;
        rs.getCell('A1').font = { bold: true, size: 14 };
        rs.getCell('A2').value = 'Abri\u00f3';
        rs.getCell('B2').value = fechaC(d.abierto_en);
        rs.getCell('C2').value = d.usuario || '';
        rs.getCell('A3').value = 'Cerr\u00f3';
        rs.getCell('B3').value = d.cerrado_en ? fechaC(d.cerrado_en) : 'ABIERTA';
        rs.getCell('C3').value = d.cerrado_por || '';
        cab(5, 'RESUMEN', 2);
        var lineas = [
          ['fondo', 'Fondo inicial', num(d.fondo), NUM],
          ['ventas', 'Ventas del turno', num(t.ventas), NUM],
          ['nv', 'N\u00famero de ventas', num(t.num_ventas), '0'],
          ['efe', 'Efectivo CUP', num(t.efectivo), NUM],
          ['trf', 'Transferencia', num(t.transferencia), NUM],
          ['div', 'Divisas (equivalente CUP)', num(t.exterior_cup), NUM],
          ['usd', 'USD', num(t.usd), '#,##0.00'],
          ['eur', 'EUR', num(t.eur), '#,##0.00'],
          ['mlc', 'MLC', num(t.mlc), '#,##0.00'],
          ['in', 'Entradas manuales', num(t.ingresos), NUM],
          ['out', 'Salidas manuales', num(t.retiros), NUM]
        ];
        var rw = 6, at = {};
        lineas.forEach(function (l) {
          at[l[0]] = rw;
          rs.getCell('A' + rw).value = l[1];
          var c = rs.getCell('B' + rw);
          c.value = l[2];
          c.numFmt = l[3];
          rw++;
        });
        at.esp = rw;
        rs.getCell('A' + rw).value = 'Efectivo esperado';
        var ce = rs.getCell('B' + rw);
        ce.value = { formula: 'B' + at.fondo + '+B' + at.efe + '+B' + at.in + '-B' + at.out, result: rd(num(t.esperado)) };
        ce.numFmt = NUM;
        rs.getCell('A' + rw).font = { bold: true };
        ce.font = { bold: true };
        ce.border = { top: thin };
        rw++;
        if (d.cerrado_en) {
          at.cnt = rw;
          rs.getCell('A' + rw).value = 'Efectivo contado';
          rs.getCell('B' + rw).value = num(d.contado);
          rs.getCell('B' + rw).numFmt = NUM;
          rw++;
          var dif = num(d.diferencia), k = cls(dif);
          var P = { ok: ['FFC6EFCE', 'FF006100'], warn: ['FFFFEB9C', 'FF9C5700'], bad: ['FFFFC7CE', 'FF9C0006'] }[k];
          rs.getCell('A' + rw).value = 'Diferencia';
          var cd = rs.getCell('B' + rw);
          cd.value = { formula: 'B' + at.cnt + '-B' + at.esp, result: rd(dif) };
          cd.numFmt = '+#,##0;-#,##0;0';
          var cx = rs.getCell('C' + rw);
          cx.value = dif === 0 ? 'Cuadrada' : (dif > 0 ? 'Sobra' : 'Falta');
          [rs.getCell('A' + rw), cd, cx].forEach(function (cc) {
            cc.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: P[0] } };
            cc.font = { bold: true, color: { argb: P[1] } };
          });
          rw++;
        }
        rs.getCell('A' + rw).value = 'Nota de apertura';
        rs.getCell('B' + rw).value = d.nota_apertura || '';
        rw++;
        rs.getCell('A' + rw).value = 'Nota de cierre';
        rs.getCell('B' + rw).value = d.notas || '';
        rw += 2;

        cab(rw, 'POR SECCI\u00d3N', 4);
        rs.getCell('B' + rw).value = 'Vendido';
        rs.getCell('C' + rw).value = 'Neto T';
        rs.getCell('D' + rw).value = 'TIM';
        rw++;
        porSec.forEach(function (s) {
          rs.getCell('A' + rw).value = s.n;
          [['B', s.k], ['C', s.l], ['D', s.m]].forEach(function (p) {
            rs.getCell(p[0] + rw).value = rd(p[1]);
            rs.getCell(p[0] + rw).numFmt = NUM;
          });
          rw++;
        });
        rw++;

        cab(rw, 'MOVIMIENTOS DE CAJA', 5);
        rw++;
        ['Hora', 'Tipo', 'Monto CUP', 'Motivo', 'Usuario'].forEach(function (h, i) {
          var c = rs.getCell(rw, i + 1);
          c.value = h;
          c.font = { bold: true };
          c.border = { bottom: thin };
        });
        rw++;
        (d.movimientos || []).forEach(function (m) {
          var en = m.tipo === 'ingreso';
          rs.getCell('A' + rw).value = fechaC(m.creado_en);
          var ct2 = rs.getCell('B' + rw);
          ct2.value = en ? 'Entrada' : 'Salida';
          ct2.font = { bold: true, color: { argb: en ? 'FF006100' : 'FF9C5700' } };
          rs.getCell('C' + rw).value = num(m.monto);
          rs.getCell('C' + rw).numFmt = NUM;
          rs.getCell('D' + rw).value = m.motivo || '';
          rs.getCell('E' + rw).value = m.usuario || '';
          rw++;
        });
        return wb;
      };

      var descargar = function (d) {
        cargarLib(function (ok) {
          if (!ok) { err('No se pudo cargar exceljs.min.js. Con\u00e9ctate una vez para guardarla.'); return; }
          var wb = null;
          try { wb = libroDe(d); } catch (e) { err('No se pudo armar el Excel.'); return; }
          wb.xlsx.writeBuffer().then(function (buf) {
            var x = hv(d.abierto_en);
            var blob = new Blob([buf], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
            var a = document.createElement('a');
            a.href = URL.createObjectURL(blob);
            a.download = 'caja_' + x.y + '-' + p2(x.m) + '-' + p2(x.d) + '_' + p2(x.h) + p2(x.n) + '.xlsx';
            document.body.appendChild(a);
            a.click();
            setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 600);
            toast('Excel descargado');
          }).catch(function () { err('No se pudo generar el Excel.'); });
        });
      };
      // el boton del historial sigue llamando a este nombre
      var csvDeId = function (id) {
        if (S.abierta && S.abierta.id === id) { descargar(S.abierta); return; }
        if (S.ultima && S.ultima.id === id) { descargar(S.ultima); return; }
        window.CFCajaLeer('detalle:' + id, function (ok, er, json) {
          if (!ok) { err(er); return; }
          var d = null;
          try { d = JSON.parse(json); } catch (e) { d = null; }
          if (!d) { err('No se encontr\u00f3 esa caja.'); return; }
          descargar(d);
        });
      };

      // ---------- Reporte del mes ----------
      var MESN = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
      var repBusy = false;

      var mesDe = function (off) {
        var t = hv(new Date().toISOString()), m = t.m + off, y = t.y;
        if (m < 1) { m += 12; y--; }
        return { y: y, m: m, hoy: t.d, actual: off === 0 };
      };

      var netoDe = function (c) {
        var n = 0;
        ((c.ipve && c.ipve.filas) || []).forEach(function (r) { n += num(r.neto); });
        return n;
      };

      var resumirMes = function (cajas) {
        var s = { ventas: 0, nv: 0, efe: 0, trf: 0, div: 0, usd: 0, eur: 0, mlc: 0, inn: 0, out: 0, neto: 0,
                  ncajas: cajas.length, cuad: 0, sobra: 0, falta: 0, dias: {}, ndias: 0, mejor: null, peor: null };
        cajas.forEach(function (c) {
          var t = c.totales || {}, d = hv(c.abierto_en).d, n = netoDe(c);
          var di = s.dias[d] || (s.dias[d] = { neto: 0, ventas: 0, nv: 0, efe: 0, trf: 0, div: 0 });
          di.neto += n; di.ventas += num(t.ventas); di.nv += num(t.num_ventas);
          di.efe += num(t.efectivo); di.trf += num(t.transferencia); di.div += num(t.exterior_cup);
          s.neto += n; s.ventas += num(t.ventas); s.nv += num(t.num_ventas);
          s.efe += num(t.efectivo); s.trf += num(t.transferencia); s.div += num(t.exterior_cup);
          s.usd += num(t.usd); s.eur += num(t.eur); s.mlc += num(t.mlc);
          s.inn += num(t.ingresos); s.out += num(t.retiros);
          if (c.cerrado_en) {
            var df = num(c.diferencia);
            if (df === 0) { s.cuad++; } else if (df > 0) { s.sobra += df; } else { s.falta += -df; }
          }
        });
        var ks = Object.keys(s.dias);
        s.ndias = ks.length;
        ks.forEach(function (k) {
          var v = s.dias[k].neto;
          if (!s.mejor || v > s.mejor.v) { s.mejor = { d: +k, v: v }; }
          if (!s.peor || v < s.peor.v) { s.peor = { d: +k, v: v }; }
        });
        return s;
      };

      var libroMes = function (info, cajas, prev, extra) {
        var wb = new ExcelJS.Workbook();
        wb.creator = 'Chicken Flash';
        var YEL = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFFFFF00' } };
        var NUM = '#,##0', thin = { style: 'thin', color: { argb: 'FF7F7F7F' } }, ctr = { horizontal: 'center' };
        var mes = MESN[info.m - 1];
        var S1 = resumirMes(cajas), P = prev ? resumirMes(prev) : null;
        var nd = info.actual ? info.hoy : new Date(info.y, info.m, 0).getDate();
        var titulo = mes.charAt(0).toUpperCase() + mes.slice(1) + ' ' + info.y +
          (info.actual ? ' (hasta el ' + info.hoy + ')' : '');
        var nuevas = (extra && extra.deudas_nuevas) || [];
        var cobros = (extra && extra.cobros) || [];
        var porc = (extra && extra.por_cobrar) || [];
        var debeDe = function (x) { return Math.max(0, num(x.total) - num(x.pagado)); };
        var sNuevas = 0, sCobros = 0, sPorc = 0;
        nuevas.forEach(function (x) { sNuevas += debeDe(x); });
        cobros.forEach(function (x) { sCobros += num(x.monto); });
        porc.forEach(function (x) { sPorc += num(x.saldo); });

        var cabec = function (ws, row, arr) {
          arr.forEach(function (h, i) {
            var c = ws.getCell(row, i + 1);
            c.value = h;
            c.font = { bold: true };
            c.alignment = { horizontal: 'center', vertical: 'middle' };
            c.border = { bottom: thin };
          });
        };
        var amarillo = function (ws, row, n) {
          for (var k = 1; k <= n; k++) { var c = ws.getCell(row, k); c.fill = YEL; c.font = { bold: true }; }
        };

        // ===== Hoja 1: Cierre de mes (por dia, sin fondo) =====
        var w1 = wb.addWorksheet('Cierre de mes', { views: [{ state: 'frozen', ySplit: 2 }] });
        [22, 16, 14, 12, 14, 16, 16].forEach(function (w, i) { w1.getColumn(i + 1).width = w; });
        w1.getCell('A1').value = 'Mes de ' + titulo;
        w1.getCell('A1').font = { bold: true, size: 13 };
        cabec(w1, 2, ['D\u00edas', 'Ganancia Neta', 'Ventas', 'N\u00ba ventas', 'Efectivo', 'Transferencia', 'Divisas (CUP)']);
        for (var d = 1; d <= nd; d++) {
          var di = S1.dias[d], rr = d + 2;
          w1.getCell('A' + rr).value = d + ' de ' + mes;
          if (di) {
            [['B', di.neto], ['C', di.ventas], ['D', di.nv], ['E', di.efe], ['F', di.trf], ['G', di.div]].forEach(function (p) {
              var c = w1.getCell(p[0] + rr);
              c.value = rd(p[1]);
              c.numFmt = p[0] === 'D' ? '0' : NUM;
            });
          }
        }
        var ft = nd + 3;
        w1.getCell('A' + ft).value = 'TOTAL';
        var T1 = { B: S1.neto, C: S1.ventas, D: S1.nv, E: S1.efe, F: S1.trf, G: S1.div };
        Object.keys(T1).forEach(function (cl) {
          var c = w1.getCell(cl + ft);
          c.value = { formula: 'SUM(' + cl + '3:' + cl + (ft - 1) + ')', result: rd(T1[cl]) };
          c.numFmt = cl === 'D' ? '0' : NUM;
        });
        for (var c1 = 1; c1 <= 7; c1++) {
          var tc = w1.getCell(ft, c1);
          tc.font = { bold: true };
          tc.border = { top: thin };
        }

        // ===== Hoja 2: Resumen =====
        var rs = wb.addWorksheet('Resumen');
        [38, 22, 26, 14].forEach(function (w, i) { rs.getColumn(i + 1).width = w; });
        rs.getCell('A1').value = 'RESUMEN \u00b7 ' + titulo;
        rs.getCell('A1').font = { bold: true, size: 14 };
        cabec(rs, 3, P ? ['Concepto', 'Este mes', 'Mes pasado (mismo corte)', 'Variaci\u00f3n'] : ['Concepto', 'Valor']);
        var filas = [
          ['Ganancia neta', S1.neto, P && P.neto, NUM],
          ['Ventas', S1.ventas, P && P.ventas, NUM],
          ['N\u00famero de ventas', S1.nv, P && P.nv, '0'],
          ['Ticket promedio', S1.nv ? S1.ventas / S1.nv : 0, P && (P.nv ? P.ventas / P.nv : 0), NUM],
          ['Efectivo CUP', S1.efe, P && P.efe, NUM],
          ['Transferencia', S1.trf, P && P.trf, NUM],
          ['Divisas (equivalente CUP)', S1.div, P && P.div, NUM],
          ['USD', S1.usd, P && P.usd, '#,##0.00'],
          ['EUR', S1.eur, P && P.eur, '#,##0.00'],
          ['MLC', S1.mlc, P && P.mlc, '#,##0.00'],
          ['Entradas manuales', S1.inn, P && P.inn, NUM],
          ['Salidas manuales', S1.out, P && P.out, NUM],
          ['Cajas', S1.ncajas, P && P.ncajas, '0'],
          ['Cajas cuadradas', S1.cuad, P && P.cuad, '0'],
          ['Sobrante total', S1.sobra, P && P.sobra, NUM],
          ['Faltante total', S1.falta, P && P.falta, NUM],
          ['D\u00edas con caja', S1.ndias, P && P.ndias, '0'],
          ['Ganancia neta promedio por d\u00eda', S1.ndias ? S1.neto / S1.ndias : 0, P && (P.ndias ? P.neto / P.ndias : 0), NUM]
        ];
        var rw = 4;
        filas.forEach(function (x) {
          rs.getCell('A' + rw).value = x[0];
          var cb = rs.getCell('B' + rw);
          cb.value = rd(x[1]);
          cb.numFmt = x[3];
          if (P) {
            var cc = rs.getCell('C' + rw);
            cc.value = rd(x[2]);
            cc.numFmt = x[3];
            var cd = rs.getCell('D' + rw);
            cd.value = { formula: 'IF(C' + rw + '=0,"",B' + rw + '/C' + rw + '-1)', result: x[2] ? rd(x[1] / x[2] - 1) : '' };
            cd.numFmt = '+0.0%;-0.0%;0.0%';
          }
          rw++;
        });
        rs.getCell('A4').font = { bold: true };
        rs.getCell('B4').font = { bold: true };
        rw++;
        var dd = function (o) { return o ? o.d + ' de ' + mes + ' \u00b7 ' + f(o.v) + ' CUP' : '-'; };
        rs.getCell('A' + rw).value = 'Mejor d\u00eda (ganancia neta)';
        rs.getCell('B' + rw).value = dd(S1.mejor);
        rw++;
        rs.getCell('A' + rw).value = 'Peor d\u00eda (ganancia neta)';
        rs.getCell('B' + rw).value = dd(S1.peor);
        rw++;
        var ult = cajas[cajas.length - 1];
        rs.getCell('A' + rw).value = 'TIM al cierre de la \u00faltima caja';
        var ctm = rs.getCell('B' + rw);
        ctm.value = num(ult.ipve && ult.ipve.tim_final);
        ctm.numFmt = NUM;
        rw += 2;
        [['Deudas nuevas del mes (cantidad)', nuevas.length, '0'],
         ['Deudas nuevas: lo que deben hoy', sNuevas, NUM],
         ['Cobrado de deudas en el mes', sCobros, NUM],
         ['Por cobrar al d\u00eda de hoy (todas las deudas)', sPorc, NUM]].forEach(function (x) {
          rs.getCell('A' + rw).value = x[0];
          var cx = rs.getCell('B' + rw);
          cx.value = rd(x[1]);
          cx.numFmt = x[2];
          rw++;
        });

        // ===== Consolidado por seccion / producto =====
        var secs = {}, orden = [];
        cajas.forEach(function (c) {
          ((c.ipve && c.ipve.filas) || []).forEach(function (r) {
            var sn = r.sec || 'Productos';
            if (!secs[sn]) { secs[sn] = { n: sn, tot: 0, neto: 0, tim: 0, prods: {}, lista: [] }; orden.push(sn); }
            var sc = secs[sn], k = r.p + '|' + r.u, pr = sc.prods[k];
            if (!pr) { pr = sc.prods[k] = { p: r.p, u: r.u, ven: 0, tot: 0, neto: 0 }; sc.lista.push(pr); }
            pr.ven += num(r.ven); pr.tot += num(r.tot); pr.neto += num(r.neto);
            sc.tot += num(r.tot); sc.neto += num(r.neto);
          });
        });
        ((ult && ult.ipve && ult.ipve.filas) || []).forEach(function (r) {
          var sc = secs[r.sec || 'Productos'];
          if (sc) { sc.tim += (num(r.ini) - num(r.ven)) * (num(r.costo) + num(r.extra) + num(r.insumo)); }
        });
        var gt3 = { D: 0, E: 0, tim: 0 };
        orden.forEach(function (sn) { gt3.D += secs[sn].tot; gt3.E += secs[sn].neto; gt3.tim += secs[sn].tim; });

        // ===== Hoja 3: IPVE del mes =====
        var w3 = wb.addWorksheet('IPVE del mes', { views: [{ state: 'frozen', ySplit: 2 }] });
        [34, 12, 14, 16, 16].forEach(function (w, i) { w3.getColumn(i + 1).width = w; });
        w3.getCell('A1').value = 'IPVE \u00b7 ' + titulo;
        w3.getCell('A1').font = { bold: true, size: 13 };
        cabec(w3, 2, ['Producto', 'Unidad', 'Vendida', 'Total vendido', 'Neto T']);
        var r3 = 3, hdrs = [], sin = [];
        orden.forEach(function (sn) {
          var sc = secs[sn];
          var vend = sc.lista.filter(function (x) { return x.ven > 0; }).sort(function (a, b) { return b.tot - a.tot; });
          sc.lista.forEach(function (x) { if (!(x.ven > 0)) { sin.push(sn + ' \u00b7 ' + x.p); } });
          var hr = r3++, first = r3;
          vend.forEach(function (x) {
            w3.getCell('A' + r3).value = x.p;
            w3.getCell('B' + r3).value = String(x.u == null ? '' : x.u);
            w3.getCell('C' + r3).value = rd(x.ven);
            var ct = w3.getCell('D' + r3); ct.value = rd(x.tot); ct.numFmt = NUM;
            var cn = w3.getCell('E' + r3); cn.value = rd(x.neto); cn.numFmt = NUM;
            r3++;
          });
          amarillo(w3, hr, 5);
          w3.getCell('A' + hr).value = sn + ':';
          if (vend.length) {
            [['D', sc.tot], ['E', sc.neto]].forEach(function (p) {
              var c = w3.getCell(p[0] + hr);
              c.value = { formula: 'SUM(' + p[0] + first + ':' + p[0] + (r3 - 1) + ')', result: rd(p[1]) };
              c.numFmt = NUM;
            });
          }
          hdrs.push(hr);
        });
        w3.getCell('A' + r3).value = 'TOTAL';
        [['D', gt3.D], ['E', gt3.E]].forEach(function (p) {
          var c = w3.getCell(p[0] + r3);
          c.value = hdrs.length
            ? { formula: 'SUM(' + hdrs.map(function (n) { return p[0] + n; }).join(',') + ')', result: rd(p[1]) } : 0;
          c.numFmt = NUM;
        });
        for (var c3 = 1; c3 <= 5; c3++) {
          var t3 = w3.getCell(r3, c3);
          t3.font = { bold: true };
          t3.border = { top: thin };
        }
        if (sin.length) {
          r3 += 2;
          amarillo(w3, r3, 5);
          w3.getCell('A' + r3).value = 'SIN VENTAS EN EL MES:';
          r3++;
          sin.forEach(function (s) { w3.getCell('A' + r3).value = s; r3++; });
        }

        // ===== Hoja 4: Por seccion =====
        var w4 = wb.addWorksheet('Por secci\u00f3n');
        [26, 16, 16, 14, 18].forEach(function (w, i) { w4.getColumn(i + 1).width = w; });
        w4.getCell('A1').value = 'POR SECCI\u00d3N \u00b7 ' + titulo;
        w4.getCell('A1').font = { bold: true, size: 13 };
        cabec(w4, 2, ['Secci\u00f3n', 'Vendido', 'Neto T', '% del neto', 'TIM al cierre']);
        var lst = orden.slice().sort(function (a, b) { return secs[b].tot - secs[a].tot; });
        var tr4 = lst.length + 3;
        lst.forEach(function (sn, i) {
          var r = i + 3, sc = secs[sn];
          w4.getCell('A' + r).value = sn;
          var a1 = w4.getCell('B' + r); a1.value = rd(sc.tot); a1.numFmt = NUM;
          var a2 = w4.getCell('C' + r); a2.value = rd(sc.neto); a2.numFmt = NUM;
          var a3 = w4.getCell('D' + r);
          a3.value = { formula: 'IF(C$' + tr4 + '=0,0,C' + r + '/C$' + tr4 + ')', result: gt3.E ? rd(sc.neto / gt3.E) : 0 };
          a3.numFmt = '0.0%';
          var a4 = w4.getCell('E' + r); a4.value = rd(sc.tim); a4.numFmt = NUM;
        });
        w4.getCell('A' + tr4).value = 'TOTAL';
        [['B', gt3.D], ['C', gt3.E], ['E', gt3.tim]].forEach(function (p) {
          var c = w4.getCell(p[0] + tr4);
          c.value = lst.length ? { formula: 'SUM(' + p[0] + '3:' + p[0] + (tr4 - 1) + ')', result: rd(p[1]) } : 0;
          c.numFmt = NUM;
        });
        for (var c4 = 1; c4 <= 5; c4++) {
          var t4 = w4.getCell(tr4, c4);
          t4.font = { bold: true };
          t4.border = { top: thin };
        }

        // ===== Hoja 5: Cajas del mes =====
        var w5 = wb.addWorksheet('Cajas del mes', { views: [{ state: 'frozen', ySplit: 2 }] });
        [8, 18, 18, 16, 14, 14, 14, 14, 14, 44].forEach(function (w, i) { w5.getColumn(i + 1).width = w; });
        w5.getCell('A1').value = 'CAJAS \u00b7 ' + titulo;
        w5.getCell('A1').font = { bold: true, size: 13 };
        cabec(w5, 2, ['#', 'Abri\u00f3', 'Cerr\u00f3', 'Usuario', 'Ventas', 'Esperado', 'Contado', 'Diferencia', 'Estado', 'Nota de cierre']);
        cajas.forEach(function (c, i) {
          var r = i + 3, t = c.totales || {}, cer = !!c.cerrado_en, dif = num(c.diferencia);
          w5.getCell('A' + r).value = c.id;
          w5.getCell('B' + r).value = fechaC(c.abierto_en);
          w5.getCell('C' + r).value = cer ? fechaC(c.cerrado_en) : 'ABIERTA';
          w5.getCell('D' + r).value = c.usuario || '';
          var v1 = w5.getCell('E' + r); v1.value = num(t.ventas); v1.numFmt = NUM;
          var v2 = w5.getCell('F' + r); v2.value = num(t.esperado); v2.numFmt = NUM;
          if (cer) {
            var v3 = w5.getCell('G' + r); v3.value = num(c.contado); v3.numFmt = NUM;
            var v4 = w5.getCell('H' + r); v4.value = dif; v4.numFmt = '+#,##0;-#,##0;0';
          }
          var es = w5.getCell('I' + r);
          es.value = !cer ? 'Abierta' : (dif === 0 ? 'Cuadrada' : (dif > 0 ? 'Sobra' : 'Falta'));
          if (cer) {
            var PL = { ok: ['FFC6EFCE', 'FF006100'], warn: ['FFFFEB9C', 'FF9C5700'], bad: ['FFFFC7CE', 'FF9C0006'] }[cls(dif)];
            es.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: PL[0] } };
            es.font = { bold: true, color: { argb: PL[1] } };
          }
          w5.getCell('J' + r).value = c.notas || '';
        });

        // ===== Hoja 6: Deudas =====
        var w6 = wb.addWorksheet('Deudas');
        [26, 26, 16, 16, 16, 14].forEach(function (w, i) { w6.getColumn(i + 1).width = w; });
        w6.getCell('A1').value = 'DEUDAS \u00b7 ' + titulo;
        w6.getCell('A1').font = { bold: true, size: 13 };
        var sumas = function (ws, row, first, last, cols) {
          ws.getCell('A' + row).value = 'TOTAL';
          cols.forEach(function (p) {
            var c = ws.getCell(p[0] + row);
            c.value = last >= first ? { formula: 'SUM(' + p[0] + first + ':' + p[0] + last + ')', result: rd(p[1]) } : 0;
            c.numFmt = NUM;
          });
          for (var k = 1; k <= 6; k++) {
            var tt = ws.getCell(row, k);
            tt.font = { bold: true };
            tt.border = { top: thin };
          }
        };
        var r6 = 3, f6 = 0;

        amarillo(w6, r6, 6);
        w6.getCell('A' + r6).value = 'COBROS DE DEUDAS EN EL MES';
        r6++;
        cabec(w6, r6, ['Fecha', 'Deudor', 'M\u00e9todo', 'Monto CUP']);
        r6++;
        f6 = r6;
        cobros.forEach(function (x) {
          w6.getCell('A' + r6).value = fechaC(x.fecha);
          w6.getCell('B' + r6).value = x.deudor || '';
          w6.getCell('C' + r6).value = x.metodo === 'efectivo' ? 'Efectivo CUP'
            : (x.metodo === 'transferencia' ? 'Transferencia' : 'Divisas ' + (x.moneda || ''));
          var cm = w6.getCell('D' + r6); cm.value = num(x.monto); cm.numFmt = NUM;
          r6++;
        });
        sumas(w6, r6, f6, r6 - 1, [['D', sCobros]]);
        r6 += 2;

        amarillo(w6, r6, 6);
        w6.getCell('A' + r6).value = 'DEUDAS NUEVAS DEL MES';
        r6++;
        cabec(w6, r6, ['Fecha', 'Deudor', 'Total venta', 'Pagado a hoy', 'Debe a hoy', 'Estado']);
        r6++;
        f6 = r6;
        var sTot = 0, sPag = 0;
        nuevas.forEach(function (x) {
          var tv = num(x.total), pg = num(x.pagado);
          sTot += tv; sPag += pg;
          w6.getCell('A' + r6).value = fechaC(x.creada_en);
          w6.getCell('B' + r6).value = x.deudor || '';
          var n1 = w6.getCell('C' + r6); n1.value = tv; n1.numFmt = NUM;
          var n2 = w6.getCell('D' + r6); n2.value = pg; n2.numFmt = NUM;
          var n3 = w6.getCell('E' + r6);
          n3.value = { formula: 'MAX(0,C' + r6 + '-D' + r6 + ')', result: rd(Math.max(0, tv - pg)) };
          n3.numFmt = NUM;
          w6.getCell('F' + r6).value = x.estado || '';
          r6++;
        });
        sumas(w6, r6, f6, r6 - 1, [['C', sTot], ['D', sPag], ['E', sNuevas]]);
        r6 += 2;

        amarillo(w6, r6, 6);
        w6.getCell('A' + r6).value = 'POR COBRAR AL D\u00cdA DE HOY (TODAS LAS DEUDAS)';
        r6++;
        cabec(w6, r6, ['Deudor', 'N\u00ba de deudas', 'Saldo']);
        r6++;
        f6 = r6;
        porc.forEach(function (x) {
          w6.getCell('A' + r6).value = x.deudor || '(sin nombre)';
          w6.getCell('B' + r6).value = num(x.n);
          var cs = w6.getCell('C' + r6); cs.value = num(x.saldo); cs.numFmt = NUM;
          r6++;
        });
        sumas(w6, r6, f6, r6 - 1, [['C', sPorc]]);
        return wb;
      };

      var bajar = function (wb, nombre, fin) {
        wb.xlsx.writeBuffer().then(function (buf) {
          var blob = new Blob([buf], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
          var a = document.createElement('a');
          a.href = URL.createObjectURL(blob);
          a.download = nombre;
          document.body.appendChild(a);
          a.click();
          setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 600);
          toast('Excel descargado');
          fin();
        }).catch(function () { err('No se pudo generar el Excel.'); fin(); });
      };

      var leerMes = function (y, m, cb) {
        window.CFCajaLeer('reporte:' + y + '-' + p2(m), function (ok, er, json) {
          if (!ok) { err(er); cb(null); return; }
          var o = null;
          try { o = JSON.parse(json); } catch (e) { o = null; }
          if (!o) { err('Respuesta inesperada del servidor.'); cb(null); return; }
          cb(o);
        });
      };

      var reporteMes = function (off) {
        if (repBusy) { return; }
        repBusy = true;
        var bs = [g('cjRepAct'), g('cjRepPas')];
        var fin = function () { repBusy = false; bs.forEach(function (b) { b.disabled = false; }); };
        bs.forEach(function (b) { b.disabled = true; });
        err('');
        var info = mesDe(off);
        var pm = info.m - 1, py = info.y;
        if (pm < 1) { pm = 12; py--; }
        leerMes(info.y, info.m, function (o) {
          if (!o) { fin(); return; }
          var cajas = o.cajas || [];
          if (!cajas.length) { fin(); toast('No hay cajas en ese mes'); return; }
          var seguir = function (prev) {
            cargarLib(function (ok) {
              if (!ok) { fin(); err('No se pudo cargar exceljs.min.js. Con\u00e9ctate una vez para guardarla.'); return; }
              var wb = null;
              try { wb = libroMes(info, cajas, prev, o); } catch (e) { fin(); err('No se pudo armar el Excel.'); return; }
              bajar(wb, 'mes_' + info.y + '-' + p2(info.m) + (info.actual ? '_hasta-' + p2(info.hoy) : '_completo') + '.xlsx', fin);
            });
          };
          if (!info.actual) { seguir(null); return; }
          leerMes(py, pm, function (po) {
            var pc = po ? (po.cajas || []) : [];
            seguir(pc.length ? pc.filter(function (c) { return hv(c.abierto_en).d <= info.hoy; }) : null);
          });
        });
      };

      // ---------- pintar ----------
      var renderAbierta = function () {
        var a = S.abierta;
        if (!a) { return; }
        var t = a.totales || {}, nv = num(t.num_ventas);
        g('cjSince').textContent = 'Abri\u00f3: ' + fechaH(a.abierto_en) + ' \u00b7 ' + dur(a.abierto_en) +
          (a.usuario ? ' \u00b7 ' + a.usuario : '');
        g('cjVentas').textContent = f(t.ventas) + ' CUP';
        g('cjNVentas').textContent = nv + (nv === 1 ? ' venta' : ' ventas');
        g('cjFondoL').textContent = f(a.fondo) + ' CUP';
        g('cjEfe').textContent = f(t.efectivo) + ' CUP';
        g('cjTrf').textContent = f(t.transferencia) + ' CUP';
        g('cjDiv').textContent = f(t.exterior_cup) + ' CUP';
        g('cjDivSub').hidden = num(t.exterior_cup) <= 0;
        g('cjDivSubL').textContent = 'USD ' + q(t.usd) + ' $ \u00b7 EUR ' + q(t.eur) + ' \u20ac \u00b7 MLC ' + q(t.mlc) + ' $';
        g('cjIn').textContent = '+' + f(t.ingresos) + ' CUP';
        g('cjOut').textContent = '\u2212' + f(t.retiros) + ' CUP';
        g('cjEsp').textContent = f(t.esperado) + ' CUP';
        g('cjOver15').hidden = !((Date.now() - new Date(a.abierto_en).getTime()) > 15 * 3600000);

        var mv = a.movimientos || [];
        g('cjMovCnt').textContent = mv.length + (mv.length === 1 ? ' registro' : ' registros');
        g('cjMovList').innerHTML = mv.length ? mv.map(function (m) {
          var en = m.tipo === 'ingreso';
          return '<div class="cj-mov"><div><b>' + esc(m.motivo) + '</b><small>' + fechaH(m.creado_en) +
            ' \u00b7 ' + (en ? 'Entrada' : 'Salida') + (m.pendiente ? ' \u00b7 pendiente' : '') +
            '</small></div><div class="cj-movr"><span class="' +
            (en ? 'in' : 'out') + '">' + (en ? '+' : '\u2212') + f(m.monto) + ' CUP</span>' +
            (m.pendiente ? '' : '<button type="button" class="cj-del" data-del="' + m.id +
              '" aria-label="Eliminar movimiento">\u2715</button>') +
            '</div></div>';
        }).join('') : vacio('Sin movimientos manuales.');

        var ip = a.ipve || {}, fil = ip.filas || [], tv = 0, tn = 0;
        fil.forEach(function (r) { tv += num(r.tot); tn += num(r.neto); });
        g('cjKVen').textContent = f(tv);
        g('cjKNeto').textContent = (tn < 0 ? '\u2212' : '+') + f(Math.abs(tn));
        g('cjKTim').textContent = f(ip.tim_final);
        var list = ipveF === 'vendidos' ? fil.filter(function (r) { return num(r.ven) > 0; }) : fil;
        g('cjIpveList').innerHTML = list.length ? list.map(function (r) {
          return '<div class="cj-irow"><div class="cj-itop"><b>' + esc(r.p) + '</b><span>' + esc(r.u) +
            ' \u00b7 Inicio ' + q(r.ini) + '</span></div><div class="cj-igrid">' +
            '<div><small>Vendida</small><b>' + q(r.ven) + '</b></div>' +
            '<div><small>IPVE</small><b>' + q(r.ipve) + '</b></div>' +
            '<div><small>Total</small><b class="g">' + f(r.tot) + '</b></div>' +
            '<div><small>Neto T</small><b class="ok">' + (num(r.neto) < 0 ? '\u2212' : '+') + f(Math.abs(num(r.neto))) + '</b></div>' +
            '</div></div>';
        }).join('') : vacio('Sin ventas en este turno todav\u00eda.');
      };

      var renderCerrar = function () {
        var a = S.abierta;
        if (!a) { return; }
        var t = a.totales || {};
        g('cjCVentas').textContent = f(t.ventas) + ' CUP';
        g('cjCVentasL').textContent = 'Ventas del turno (' + num(t.num_ventas) + ')';
        g('cjCEfe').textContent = f(t.efectivo) + ' CUP';
        g('cjCTrf').textContent = f(t.transferencia) + ' CUP';
        g('cjCDiv').textContent = f(t.exterior_cup) + ' CUP';
        g('cjCExp').textContent = f(t.esperado) + ' CUP';
        updDiff();
      };

      var updDiff = function () {
        if (!S.abierta) { return; }
        var exp = num(S.abierta.totales.esperado), cnt = Number(g('cjCounted').value) || 0, dif = r2(cnt - exp);
        var el = g('cjDiff');
        el.className = cls(dif);
        el.textContent = dif === 0 ? '0 CUP (Cuadrada)' : difTxt(dif);
        var falta = dif !== 0 && !g('cjCloseNota').value.trim();
        g('cjCloseErr').hidden = !falta;
        g('cjConfirm').disabled = falta || busy;
      };

      var rowPend = function (it) {
        var h = '<div class="cj-prow">';
        var sal = Math.max(0, num(it.total) - num(it.pagado));
        if (it.tipo === 'cobro') {
          h += '<b>Cobro de deuda' + (it.deudor ? ' \u00b7 ' + esc(it.deudor) : '') + ':</b> ' + esc(it.metodos || '') +
            ' \u00b7 <b>' + f(it.total) + ' CUP</b>';
        } else if (it.es_deuda && sal > 0.005) {
          h += '<b>A deuda' + (it.deudor ? ' \u00b7 ' + esc(it.deudor) : '') + ':</b> ' + esc(it.resumen || '') +
            ' \u00b7 <b>' + f(it.total) + ' CUP</b>' + (num(it.pagado) > 0 ? ' \u00b7 abon\u00f3 ' + f(it.pagado) : '') +
            ' \u00b7 debe ' + f(sal);
        } else {
          h += '<b>' + esc(it.metodos || 'Venta') + ':</b> ' + esc(it.resumen || '') + ' \u00b7 <b>' + f(it.total) + ' CUP</b>';
        }
        return h + '<small>' + fechaH(it.fecha) + '</small></div>';
      };

      var renderCerrada = function () {
        var u = S.ultima;
        g('cjLastCard').hidden = !u;
        if (u) {
          var t = u.totales || {}, dif = num(u.diferencia);
          g('cjLastTime').textContent = 'Cerr\u00f3: ' + fechaH(u.cerrado_en);
          g('cjLastSales').textContent = f(t.ventas) + ' CUP';
          g('cjLastExp').textContent = f(t.esperado) + ' CUP';
          g('cjLastCnt').textContent = f(u.contado) + ' CUP';
          var d = g('cjLastDif');
          d.textContent = difTxt(dif);
          d.style.color = dif === 0 ? 'var(--cj-ok)' : (Math.abs(dif) <= 500 ? 'var(--cj-warn)' : '#fca5a5');
          var w = g('cjLastWhy');
          w.className = dif !== 0 ? 'cj-why' : 'cj-note';
          w.textContent = u.notas ? (dif !== 0 ? 'Motivo: ' : 'Nota: ') + u.notas : '';
          w.hidden = !u.notas;
        }
        var pe = S.pend || {}, pn = num(pe.n_ventas) + num(pe.n_cobros);
        g('cjPend').hidden = pn === 0 || !!S.abierta;
        if (pn > 0 && !S.abierta) {
          g('cjPendCnt').textContent = pn + (pn === 1 ? ' pendiente' : ' pendientes');
          g('cjPendList').innerHTML = (pe.items || []).map(rowPend).join('');
          g('cjPendTot').textContent = 'Ventas ' + f(pe.total_ventas) + ' CUP \u00b7 Efectivo pendiente ' + f(pe.efectivo) +
            ' CUP \u00b7 Transferencia ' + f(pe.transferencia) + ' CUP';
        }
        g('cjOpen').textContent = pn > 0 ? 'Abrir caja y agregar ' + (num(pe.n_cobros) > 0 ? 'pendientes' : 'ventas') + ' (' + pn + ')' : 'Abrir caja';
        var hint = g('cjPendHint');
        hint.hidden = num(pe.efectivo) <= 0;
        hint.textContent = 'Hay ' + f(pe.efectivo) + ' CUP en efectivo pendiente: ya est\u00e1n en la caja, no los sumes al fondo.';
        if (!fondoTocado) { g('cjOpenFondo').value = S.sug || 0; }
      };

      var renderHist = function () {
        if (histId === null && HIST.length) { histId = HIST[0].id; }
        g('cjHistList').innerHTML = HIST.length ? HIST.map(function (h) {
          var dif = num(h.diferencia);
          return '<button type="button" class="cj-hit' + (h.id === histId ? ' on' : '') + '" data-hid="' + h.id + '">' +
            '<div class="cj-hrow"><b>Abri\u00f3: ' + fechaH(h.abierto_en) + '</b><span class="' + cls(dif) + '">' +
            (dif === 0 ? 'Cuadrada' : difTxt(dif)) + '</span></div>' +
            '<div class="cj-hsub"><span>Cerr\u00f3: ' + fechaH(h.cerrado_en) + '</span><b>' + f(h.ventas) + ' CUP</b></div>' +
            (h.notas ? '<div class="' + (dif !== 0 ? 'cj-why' : 'cj-note') + '">' + (dif !== 0 ? 'Motivo' : 'Nota') +
              ': ' + esc(h.notas) + '</div>' : '') + '</button>';
        }).join('') : vacio('Todav\u00eda no hay cajas cerradas.');

        var h = HIST.filter(function (x) { return x.id === histId; })[0];
        g('cjHistDet').hidden = !h;
        if (!h) { return; }
        var d = num(h.diferencia);
        var esp = h.esperado != null ? num(h.esperado) : num(h.contado) - d;
        g('cjHistTitle').textContent = 'Abri\u00f3 ' + fechaH(h.abierto_en);
        g('cjHistLines').innerHTML =
          '<div class="cj-line"><span>Cerr\u00f3</span><b>' + fechaH(h.cerrado_en) + '</b></div>' +
          '<div class="cj-line"><span>Ventas (' + num(h.num_ventas) + ')</span><b>' + f(h.ventas) + ' CUP</b></div>' +
          '<div class="cj-line"><span>Esperado</span><b>' + f(esp) + ' CUP</b></div>' +
          '<div class="cj-line"><span>Contado</span><b>' + f(h.contado) + ' CUP</b></div>' +
          '<div class="cj-line tot"><span>Diferencia</span><b>' + difTxt(d) + '</b></div>';
        var w = g('cjHistWhy');
        w.className = d !== 0 ? 'cj-why' : 'cj-note';
        w.textContent = h.notas ? (d !== 0 ? 'Por qu\u00e9 no cuadr\u00f3: ' : 'Nota de cierre: ') + h.notas : '';
        w.hidden = !h.notas;
      };

      var render = function () {
        var ab = !!S.abierta;
        if (!ab) { sub = 'abierta'; }
        g('cjTabLbl').textContent = ab ? 'Caja abierta' : 'Caja cerrada';
        g('cjTabDot').classList.toggle('closed', !ab);
        g('cjTabCaja').hidden = tab !== 'caja';
        g('cjTabHist').hidden = tab !== 'hist';
        g('cjAbierta').hidden = !(ab && sub === 'abierta');
        g('cjCerrar').hidden = !(ab && sub === 'cerrar');
        g('cjCerrada').hidden = ab;
        if (!ab) { g('cjOver15').hidden = true; }
        renderAbierta();
        renderCerrar();
        renderCerrada();
        renderHist();
      };

      // ---------- carga ----------
      var aplicarConteo = function () {
        if (!pendConteo) { return; }
        var p = pendConteo, msg = 'Conteo aplicado: ' + f(p.val) + ' CUP';
        pendConteo = null;
        if (p.org === 'cierre' && S.abierta) {
          sub = 'cerrar';
          g('cjCounted').value = p.val;
          g('cjCloseNota').value = p.notaC || '';
        } else if (p.org === 'apertura' && !S.abierta) {
          var pc = S.pend ? num(S.pend.efectivo) : 0, fo = Math.max(0, r2(p.val - pc));
          fondoTocado = true;
          g('cjOpenFondo').value = fo;
          g('cjOpenNota').value = p.notaA || '';
          if (pc > 0) { msg = 'Contaste ' + f(p.val) + ' \u2212 ' + f(pc) + ' pendientes = fondo ' + f(fo) + ' CUP'; }
        } else { return; }
        setTimeout(function () {
          var c = g(p.org === 'cierre' ? 'cjCounted' : 'cjOpenFondo');
          if (c) { c.scrollIntoView({ block: 'center' }); c.focus(); c.select(); }
        }, 150);
        toast(msg);
      };

      var cargar = function () {
        window.CFCajaLeer('resumen', function (ok, er, json, cache) {
          cargado = true;
          if (!ok) { err(er); render(); return; }
          var o = null;
          try { o = JSON.parse(json); } catch (e) { o = null; }
          if (!o) { err('Respuesta inesperada del servidor.'); return; }
          S = { abierta: o.abierta || null, ultima: o.ultima || null, sug: num(o.fondo_sugerido), pend: o.pendientes || null };
          if (cache) { g('cjNet').textContent = 'Datos guardados'; g('cjNet').classList.add('off'); }
          aplicarConteo();
          render();
          if (sub === 'cerrar') { updDiff(); }
          var pn2 = S.pend ? num(S.pend.n_ventas) + num(S.pend.n_cobros) : 0;
          if (S.abierta && pn2 > 0 && !adoptado) {
            adoptado = true;
            ejecutar('adoptar_pendientes', {}, function (ok2) { if (ok2) { cargar(); } });
          }
          // por si caja_resumen no trae los pendientes, se piden aparte
          if (!S.abierta && !o.pendientes) {
            window.CFCajaLeer('pendientes', function (ok3, er3, j3) {
              if (!ok3) { return; }
              try { S.pend = JSON.parse(j3); } catch (e) { return; }
              renderCerrada();
            });
          }
        });
      };
      var cargarHist = function () {
        window.CFCajaLeer('historial:30', function (ok, er, json) {
          if (!ok) { return; }
          try { HIST = JSON.parse(json) || []; } catch (e) { HIST = []; }
          renderHist();
        });
      };

      // ---------- acciones ----------
      var abrir = function () {
        if (busy) { return; }
        var prm = { p_fondo: Number(g('cjOpenFondo').value) || 0, p_nota: g('cjOpenNota').value.trim() || null };
        var op = opDe('abrir', prm);
        prm.p_op_id = op.id;
        prm.p_hora = op.hora;
        err('');
        setBusy(true);
        ejecutar('abrir_caja', prm, function (ok, er, o, pend) {
          setBusy(false);
          if (!ok) { err(er); return; }
          opLimpia('abrir');
          fondoTocado = false;
          g('cjOpenNota').value = '';
          var ad = o ? num(o.adoptadas) : 0;
          toast(pend ? 'Caja abierta sin conexi\u00f3n \u00b7 se enviar\u00e1 sola'
            : (o && o.ya_abierta ? 'La caja ya estaba abierta'
              : 'Caja abierta con ' + f(prm.p_fondo) + ' CUP' + (ad ? ' \u00b7 ' + ad + (ad === 1 ? ' pendiente agregada' : ' pendientes agregadas') : '')));
          cargar();
        });
      };

      var cerrar = function () {
        if (busy || !S.abierta) { return; }
        var exp = num(S.abierta.totales.esperado), cnt = Number(g('cjCounted').value) || 0;
        var nota = g('cjCloseNota').value.trim();
        if (r2(cnt - exp) !== 0 && !nota) { updDiff(); return; }
        var prm = { p_caja_id: S.abierta.id, p_contado: cnt, p_nota: nota || null };
        var op = opDe('cerrar', prm);
        prm.p_op_id = op.id;
        prm.p_hora = op.hora;
        err('');
        setBusy(true);
        ejecutar('cerrar_caja', prm, function (ok, er, o, pend) {
          setBusy(false);
          if (!ok) { err(er); updDiff(); return; }
          opLimpia('cerrar');
          sub = 'abierta';
          g('cjCloseNota').value = '';
          fondoTocado = false;
          toast(pend ? 'Caja cerrada sin conexi\u00f3n \u00b7 se enviar\u00e1 sola'
            : 'Caja cerrada \u00b7 ya puedes descargar el Excel');
          histId = null;
          cargar();
          cargarHist();
        });
      };

      var guardarMov = function () {
        if (busy || !S.abierta) { return; }
        var m = Number(g('cjMovMonto').value) || 0;
        if (m <= 0) { toast('Escribe el monto'); return; }
        var prm = { p_caja_id: S.abierta.id, p_tipo: movType === 'in' ? 'ingreso' : 'retiro',
                    p_monto: m, p_motivo: g('cjMovMotivo').value.trim() || null };
        var op = opDe('mov', prm);
        prm.p_op_id = op.id;
        prm.p_hora = op.hora;
        err('');
        setBusy(true);
        ejecutar('caja_movimiento', prm, function (ok, er, o, pend) {
          setBusy(false);
          if (!ok) { err(er); return; }
          opLimpia('mov');
          g('cjMovMonto').value = '';
          g('cjMovMotivo').value = '';
          g('cjMovForm').hidden = true;
          toast(pend ? 'Guardado sin conexi\u00f3n \u00b7 se enviar\u00e1 solo'
            : (movType === 'in' ? 'Entrada registrada' : 'Salida registrada'));
          cargar();
        });
      };

      var quitarMov = function (id) {
        if (busy || !window.confirm('\u00bfEliminar este movimiento?')) { return; }
        err('');
        ejecutar('caja_quitar_movimiento', { p_id: id }, function (ok, er) {
          if (!ok) { err(er); return; }
          toast('Movimiento eliminado');
          cargar();
        });
      };

      var irConteo = function (origen) {
        var esp = (origen === 'cierre' && S.abierta) ? num(S.abierta.totales.esperado) : null;
        try {
          sessionStorage.setItem('cf_conteo_ctx', JSON.stringify({ origen: origen, esperado: esp, t: Date.now() }));
          sessionStorage.setItem('cf_caja_nota_c', g('cjCloseNota').value);
          sessionStorage.setItem('cf_caja_nota_a', g('cjOpenNota').value);
        } catch (e) { }
        window.location.hash = '/conteo';
      };

      // ---------- eventos ----------
      var marcar = function (cont, b) {
        var bs = g(cont).querySelectorAll('button');
        for (var i = 0; i < bs.length; i++) { bs[i].classList.toggle('on', bs[i] === b); }
      };

      root.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) { return; }
        var dl = t.closest('[data-del]');
        if (dl) { quitarMov(Number(dl.getAttribute('data-del'))); return; }
        var hi = t.closest('[data-hid]');
        if (hi) { histId = Number(hi.getAttribute('data-hid')); renderHist(); return; }
        var b = t.closest('button');
        if (!b) { return; }
        var id = b.id, pid = b.parentNode ? b.parentNode.id : '';
        if (pid === 'cjTabs') { tab = b.getAttribute('data-t'); marcar('cjTabs', b); render(); }
        else if (pid === 'cjIpveTabs') { ipveF = b.getAttribute('data-f'); marcar('cjIpveTabs', b); renderAbierta(); }
        else if (id === 'cjAddIn' || id === 'cjAddOut') {
          movType = id === 'cjAddIn' ? 'in' : 'out';
          g('cjMovMotivo').placeholder = movType === 'in' ? 'Motivo de la entrada' : 'Motivo de la salida';
          g('cjMovForm').hidden = false;
        }
        else if (id === 'cjMovCancel') { g('cjMovForm').hidden = true; }
        else if (id === 'cjMovSave') { guardarMov(); }
        else if (id === 'cjGoClose') {
          g('cjCounted').value = num(S.abierta.totales.esperado);
          sub = 'cerrar';
          render();
        }
        else if (id === 'cjBackOpen') { sub = 'abierta'; render(); }
        else if (id === 'cjConfirm') { cerrar(); }
        else if (id === 'cjCountBtn') { irConteo('cierre'); }
        else if (id === 'cjOpenCount') { irConteo('apertura'); }
        else if (id === 'cjOpen') { abrir(); }
        else if (id === 'cjLastCsv') { if (S.ultima) { descargar(S.ultima); } }
        else if (id === 'cjHistCsv') { if (histId !== null) { csvDeId(histId); } }
        else if (id === 'cjRepAct') { reporteMes(0); }
        else if (id === 'cjRepPas') { reporteMes(-1); }
      });

      root.addEventListener('input', function (e) {
        var id = e.target ? e.target.id : '';
        if (id === 'cjCounted' || id === 'cjCloseNota') { updDiff(); }
        else if (id === 'cjOpenFondo') { fondoTocado = true; }
      });

      var red = function () {
        if (!root.isConnected) {
          window.removeEventListener('online', red);
          window.removeEventListener('offline', red);
          return;
        }
        var on = navigator.onLine;
        g('cjNet').textContent = on ? 'En l\u00ednea' : 'Sin conexi\u00f3n';
        g('cjNet').classList.toggle('off', !on);
        if (on && cargado) { cargar(); cargarHist(); }
      };
      window.addEventListener('online', red);
      window.addEventListener('offline', red);

      var alSync = function () {
        if (!root.isConnected) { window.removeEventListener('cf-sync', alSync); return; }
        if (cargado && !busy) { cargar(); cargarHist(); }
      };
      window.addEventListener('cf-sync', alSync);

      // Vuelve del conteo de billetes: se aplica el total y las notas escritas
      try {
        var org = sessionStorage.getItem('cf_conteo_origen'), tot = sessionStorage.getItem('cf_conteo_total');
        if (org && tot !== null) {
          pendConteo = { org: org, val: num(tot),
            notaC: sessionStorage.getItem('cf_caja_nota_c'), notaA: sessionStorage.getItem('cf_caja_nota_a') };
        }
        sessionStorage.removeItem('cf_conteo_origen');
        sessionStorage.removeItem('cf_conteo_total');
        sessionStorage.removeItem('cf_caja_nota_c');
        sessionStorage.removeItem('cf_caja_nota_a');
        sessionStorage.removeItem('cf_conteo_ctx');
      } catch (e) { }

      red();
      cargar();
      cargarHist();
    })();
  end;
end;

procedure TForm13.WebFormCreate(Sender: TObject);
begin
  TNavegacion.Registrar(Self);
  TShell.Actual := Self;
  TShell.Activar('caja');         // marca "Caja" en el menú inferior
  PonerPuentes;
  InstalarCaja;
end;

end.
