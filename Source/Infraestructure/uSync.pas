unit uSync;

// Cola de operaciones que se envían al servidor SIEMPRE EN ORDEN.
//
//  - Escribir: lo que se guarda en la BD (venta, abrir/cerrar caja, movimientos, stock...).
//    Si no hay nada pendiente y hay conexión, se envía directo y se devuelve la respuesta
//    del servidor. Si no hay conexión, o hay algo pendiente delante, pasa a la cola:
//    así un cierre de caja nunca se adelanta a las ventas que aún no se han enviado.
//  - Latido: cada 3 s comprueba la red cuando hace falta (ver THttp.NecesitaSonda) y envía la cola.
//  - Procesar: envía la cola en orden.
//      * Sin red, servidor ocupado o sesión vencida: queda pendiente y se reintenta.
//      * El servidor la rechaza (ej. "la jaba ya fue vendida"): pasa a "conflicto" y se
//        sigue con las demás. No se reintenta sola.
//  - Avisos en pantalla:
//      * Tarjeta con el estilo del aviso de "Caja cerrada" de Vender (.db-caja), colocada bajo el
//        primer encabezado visible de la pantalla actual.
//      * Punto flotante (arrastrable) cuando hay muchos pendientes (5 o más): muestra el progreso
//        "Enviando 7 de 40" y, al tocarlo, el detalle de lo pendiente.
//  - Sesión vencida (pasaron las 12 h, etc.): la app sigue trabajando como sin conexión; las
//    tarjetas piden iniciar sesión y, al hacerlo (uReLogin), lo pendiente se envía solo.
//  - Avisa a las pantallas con el evento "cf-sync" cuando se envió algo.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TSync = class
  private
    class var FEnCurso: Boolean;
    class var FLatiendo: Boolean;
    class var FHechas: Integer;      // enviadas desde que la cola estaba vacía (para el progreso)
  public
    // Devuelve la respuesta del servidor; si quedó en la cola: Ok = True y Pendiente = True
    [async]
    class function Escribir(const Tipo, Ruta, Cuerpo: string): TApiResponse;
    [async]
    class procedure Procesar;
    // Solo cuenta lo pendiente y actualiza los avisos
    [async]
    class procedure Refrescar;
    // Comprueba la red si hace falta y luego envía la cola
    [async]
    class procedure Latido;
    class procedure Arrancar;
  end;

implementation

uses
  uSession, uOffline;

type
  TTick = procedure;

function PaginaOculta: Boolean;
begin
  asm
    Result = document.hidden === true;
  end;
end;

// Dibuja la tarjeta y el punto flotante a partir de la cola.
// Hechas = enviadas en esta tanda; Fin = acaba de terminar de enviar una tanda grande.
procedure Pintar(Items: TJSArray; const Usuario: string; Hechas: Integer; Fin: Boolean);
begin
  asm
    var lista = Items || [];
    var pend = 0, conf = 0, otros = 0, porTipo = {};
    lista.forEach(function (x) {
      if (x.estado === 'conflicto') { conf++; return; }
      if (x.estado !== 'pendiente') { return; }
      pend++;
      if (x.usuario && Usuario && x.usuario !== Usuario) { otros++; }
      porTipo[x.tipo] = (porTipo[x.tipo] || 0) + 1;
    });
    window.CFPendientes = { pendientes: pend, conflictos: conf, otros: otros };

    var vencida = window.CFSesionVencida === true;
    var off = navigator.onLine === false;
    var pedirLogin = function () { window.dispatchEvent(new Event('cf-pedir-login')); };

    // ================= tarjeta (mismo estilo que "Caja cerrada" de Vender) =================
    var b = document.getElementById('cfPend');
    if (pend === 0 && conf === 0 && !vencida) {
      if (b) { b.remove(); }
    } else {
      var tit, txt;
      if (vencida) {
        tit = 'Sesi\u00f3n vencida \u00b7 Inicia sesi\u00f3n';
        txt = pend > 0
          ? 'Sigues trabajando normal: tus pendientes se enviar\u00e1n apenas inicies sesi\u00f3n.'
          : 'Inicia sesi\u00f3n para volver a trabajar con el servidor.';
      } else if (pend > 0 && off) {
        tit = 'Sin conexi\u00f3n \u00b7 Modo pendientes';
        txt = 'Lo que hagas se guarda en este equipo y se enviar\u00e1 solo cuando vuelva el internet.';
      } else if (pend > 0) {
        tit = 'Enviando pendientes';
        txt = 'Se est\u00e1n enviando al servidor. Puedes seguir trabajando.';
      } else {
        tit = 'Hay operaciones con conflicto';
        txt = 'El servidor rechaz\u00f3 algo de lo hecho sin conexi\u00f3n. Revisa la cola con CFCola.lista().';
      }
      var partes = [];
      if (pend > 0) { partes.push(pend + (pend === 1 ? ' pendiente' : ' pendientes') + ' por enviar'); }
      if (conf > 0) { partes.push(conf + ' con conflicto'); }
      if (otros > 0) { partes.push(otros + (otros === 1 ? ' es de otro usuario' : ' son de otro usuario')); }

      var html = '<div class="db-caja-top"><div class="db-caja-ic"><svg class="db-i" viewBox="0 0 24 24">' +
        '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg></div>' +
        '<div class="db-caja-tx"><b>' + tit + '</b><small>' + txt + '</small></div></div>' +
        (partes.length || vencida
          ? '<div class="db-caja-pend"><span>' + (partes.join(' \u00b7 ') || 'Sin pendientes') + '</span>' +
            (vencida ? '<a id="cfPendLogin">Iniciar sesi\u00f3n</a>' : '') + '</div>'
          : '');

      if (!b) {
        b = document.createElement('section');
        b.id = 'cfPend';
        b.className = 'db-caja';
      }
      if (b._h !== html) {
        b._h = html;
        b.innerHTML = html;
        var lg = b.querySelector('#cfPendLogin');
        if (lg) { lg.style.cursor = 'pointer'; lg.onclick = function (e) { e.preventDefault(); pedirLogin(); }; }
      }

      // bajo el primer encabezado visible de la pantalla actual (cualquier pantalla)
      var h = null, hs = document.querySelectorAll('header');
      for (var i = 0; i < hs.length; i++) {
        if (hs[i].getClientRects().length > 0 && !b.contains(hs[i])) { h = hs[i]; break; }
      }
      if (h && h.parentNode) {
        if (b.parentNode !== h.parentNode || b.previousSibling !== h) {
          h.parentNode.insertBefore(b, h.nextSibling);
        }
        b.style.cssText = '';
      } else if (!b.parentNode) {
        b.style.cssText = 'position:fixed;left:12px;right:12px;bottom:84px;z-index:50;margin:0';
        document.body.appendChild(b);
      }
    }

    // ================= punto flotante (cuando son muchos) =================
    var total = pend + Hechas;
    var mostrar = pend >= 5 || (Hechas > 0 && pend > 0 && total >= 5);
    var f = document.getElementById('cfBurb');
    if (!mostrar && !Fin) {
      if (f && !(f._finHasta > Date.now())) { f.remove(); }
      return;
    }

    if (!f) {
      f = document.createElement('div');
      f.id = 'cfBurb';
      var pos = { r: 12, b: null };
      try { pos = JSON.parse(localStorage.getItem('cfaj_burbuja') || 'null') || pos; } catch (e) { }
      f.style.cssText = 'position:fixed;z-index:3500;touch-action:none;font:700 12px system-ui,sans-serif;' +
        'right:' + Math.min(Math.max(4, pos.r), window.innerWidth - 60) + 'px;' +
        'bottom:' + (pos.b == null ? 'calc(var(--sh-nav-h,60px) + var(--sh-pie-h,26px) + 150px)'
                                    : Math.min(Math.max(4, pos.b), window.innerHeight - 60) + 'px');
      f.innerHTML =
        '<div id="cfBurbPanel" hidden style="position:absolute;right:0;bottom:calc(100% + 8px);width:250px;' +
          'padding:12px;border-radius:16px;background:#1b2840;border:1px solid #33425e;color:#f1f5fb;' +
          'box-shadow:0 10px 28px rgba(0,0,0,.5);font-weight:600"></div>' +
        '<div id="cfBurbPill" style="display:flex;align-items:center;gap:8px;padding:6px 14px 6px 6px;' +
          'border-radius:999px;background:#1b2840;border:1px solid rgba(251,146,60,.65);color:#f1f5fb;' +
          'box-shadow:0 6px 18px rgba(0,0,0,.45);cursor:grab;user-select:none">' +
          '<span id="cfBurbNum" style="width:30px;height:30px;border-radius:50%;display:grid;place-items:center;' +
            'background:rgba(251,146,60,.2);color:#fb923c"></span>' +
          '<span style="display:flex;flex-direction:column;gap:3px"><span id="cfBurbTxt"></span>' +
          '<i id="cfBurbBar" hidden style="display:block;width:96px;height:4px;border-radius:4px;background:#33425e;overflow:hidden">' +
            '<b id="cfBurbFill" style="display:block;height:100%;width:0;background:#eab308"></b></i></span></div>';
      document.body.appendChild(f);

      var pill = f.querySelector('#cfBurbPill');
      var panel = f.querySelector('#cfBurbPanel');
      pill.addEventListener('pointerdown', function (e) {
        var r = f.getBoundingClientRect();
        f._d = { sx: e.clientX, sy: e.clientY, rr: window.innerWidth - r.right, bb: window.innerHeight - r.bottom, mov: false };
        try { pill.setPointerCapture(e.pointerId); } catch (x) { }
      });
      pill.addEventListener('pointermove', function (e) {
        var d = f._d;
        if (!d) { return; }
        var dx = e.clientX - d.sx, dy = e.clientY - d.sy;
        if (Math.abs(dx) + Math.abs(dy) > 6) { d.mov = true; }
        if (d.mov) {
          f.style.right = Math.max(4, Math.min(window.innerWidth - 60, d.rr - dx)) + 'px';
          f.style.bottom = Math.max(4, Math.min(window.innerHeight - 60, d.bb - dy)) + 'px';
        }
      });
      pill.addEventListener('pointerup', function () {
        var d = f._d;
        f._d = null;
        if (!d) { return; }
        if (d.mov) {
          try {
            localStorage.setItem('cfaj_burbuja', JSON.stringify({ r: parseFloat(f.style.right), b: parseFloat(f.style.bottom) }));
          } catch (x) { }
        } else {
          panel.hidden = !panel.hidden;
          // si el punto esta arriba, el detalle se abre hacia abajo
          var rc = f.getBoundingClientRect();
          if (rc.top < 260) { panel.style.bottom = 'auto'; panel.style.top = 'calc(100% + 8px)'; }
          else { panel.style.top = 'auto'; panel.style.bottom = 'calc(100% + 8px)'; }
        }
      });
    }

    var NOM = { venta: ['venta', 'ventas'], caja_abrir: ['apertura de caja', 'aperturas de caja'],
                caja_cerrar: ['cierre de caja', 'cierres de caja'], caja_mov: ['movimiento de caja', 'movimientos de caja'],
                caja_quitar: ['movimiento quitado', 'movimientos quitados'], stock: ['ajuste de stock', 'ajustes de stock'],
                abono: ['abono de deuda', 'abonos de deuda'] };
    var num = f.querySelector('#cfBurbNum'), txtP = f.querySelector('#cfBurbTxt');
    var bar = f.querySelector('#cfBurbBar'), fill = f.querySelector('#cfBurbFill');
    var panelEl = f.querySelector('#cfBurbPanel');

    if (Fin) {
      f._finHasta = Date.now() + 4000;
      num.textContent = '\u2713';
      num.style.background = 'rgba(74,222,128,.2)';
      num.style.color = '#4ade80';
      txtP.textContent = 'Todo enviado';
      bar.hidden = true;
      panelEl.hidden = true;
    } else {
      f._finHasta = 0;
      num.textContent = String(pend);
      num.style.background = 'rgba(251,146,60,.2)';
      num.style.color = '#fb923c';
      if (vencida) { txtP.textContent = 'Inicia sesi\u00f3n para enviar'; }
      else if (Hechas > 0 && !off) { txtP.textContent = 'Enviando ' + Hechas + ' de ' + total; }
      else { txtP.textContent = pend + ' pendientes'; }
      bar.hidden = !(Hechas > 0);
      fill.style.width = (total > 0 ? Math.round(Hechas / total * 100) : 0) + '%';

      var det = '<div style="margin-bottom:6px;color:#fb923c">' + pend + ' por enviar</div>';
      Object.keys(porTipo).forEach(function (k) {
        var n = porTipo[k], nm = NOM[k] || [k, k];
        det += '<div style="color:#93a0b6;font-weight:500">' + n + ' ' + (n === 1 ? nm[0] : nm[1]) + '</div>';
      });
      det += '<div style="margin-top:8px;font-weight:500">' +
        (vencida ? 'Tu sesi\u00f3n venci\u00f3. Inicia sesi\u00f3n para enviarlos.'
          : (off ? 'Sin conexi\u00f3n: se enviar\u00e1n solos al volver el internet.' : 'Enviando al servidor...')) + '</div>';
      if (otros > 0) { det += '<div style="margin-top:6px;font-weight:500;color:#eab308">' + otros + ' son de otro usuario: entra con esa cuenta para enviarlos.</div>'; }
      if (vencida) { det += '<div id="cfBurbLogin" style="margin-top:10px;text-align:center;padding:8px;border-radius:999px;background:#eab308;color:#1a1300;cursor:pointer">Iniciar sesi\u00f3n</div>'; }
      if (panelEl._h !== det) {
        panelEl._h = det;
        panelEl.innerHTML = det;
        var bl = panelEl.querySelector('#cfBurbLogin');
        if (bl) { bl.onclick = pedirLogin; }
      }
    }
  end;
end;

procedure Contar(Items: TJSArray; out Pend, Conf: Integer);
var
  i: Integer;
  E: string;
begin
  Pend := 0;
  Conf := 0;
  for i := 0 to Items.length - 1 do
  begin
    E := string(TJSObject(Items[i])['estado']);
    if E = 'pendiente' then
      Inc(Pend)
    else if E = 'conflicto' then
      Inc(Conf);
  end;
end;

procedure AvisarCambio;
begin
  asm
    window.dispatchEvent(new CustomEvent('cf-sync'));
  end;
end;

procedure Tick;
begin
  TSync.Latido;
end;

// El navegador (o la propia app) avisó que volvió la conexión: se reintenta enseguida
procedure TickOnline;
begin
  THttp.RedRecuperada;
  TSync.Procesar;
end;

procedure TickRefrescar;
begin
  TSync.Refrescar;
end;

class procedure TSync.Refrescar;
var
  Res: TJSObject;
begin
  Res := await(TJSObject, TOffline.Cola);
  if isNull(Res['v']) then Exit;
  Pintar(TJSArray(Res['v']), TSession.UserId, FHechas, False);
end;

class procedure TSync.Latido;
var
  B: Boolean;
begin
  if FLatiendo then Exit;
  FLatiendo := True;
  try
    // solo se comprueba la red con la app a la vista; si hubo actividad reciente ya se sabe que hay internet
    if (not PaginaOculta) and THttp.NecesitaSonda then
      B := await(Boolean, THttp.Sondear);
  finally
    FLatiendo := False;
  end;
  Procesar;
end;

class function TSync.Escribir(const Tipo, Ruta, Cuerpo: string): TApiResponse;
var
  Res, Enc: TJSObject;
  Items: TJSArray;
  Hay: Boolean;
  i: Integer;
begin
  // ¿hay algo pendiente delante? Entonces esto también va a la cola, para que todo se
  // aplique en el mismo orden en que se hizo.
  Hay := False;
  Res := await(TJSObject, TOffline.Cola);
  if not isNull(Res['v']) then
  begin
    Items := TJSArray(Res['v']);
    for i := 0 to Items.length - 1 do
      if string(TJSObject(Items[i])['estado']) = 'pendiente' then
        Hay := True;
  end;

  if (not Hay) and (not THttp.SinRedSospechada) then
  begin
    Result := await(TApiResponse, THttp.Send('POST', Ruta, Cuerpo, TSession.Token));
    if Result.Status <> 0 then Exit;        // respuesta del servidor (bien o rechazo): la atiende quien llamó
  end
  else
    Result := TApiResponse.Create;

  // sin conexión (o con pendientes delante, o con la sesión vencida): a la cola
  Enc := await(TJSObject, TOffline.Encolar(Tipo, Ruta, Cuerpo, TSession.UserId));
  if Boolean(Enc['ok']) then
  begin
    Result.Ok := True;
    Result.Status := 202;
    Result.Pendiente := True;
    Result.Body := 'null';
    Refrescar;                              // los avisos aparecen ya, sin esperar a Procesar
    Procesar;                               // si hay conexión, sale enseguida
  end
  else
  begin
    Result.Ok := False;
    Result.Status := 0;
    Result.Body := '';
  end;
end;

class procedure TSync.Procesar;
var
  Res, Tmp, It: TJSObject;
  Items: TJSArray;
  R: TApiResponse;
  i, Pend, Conf: Integer;
  Parar, Hizo, Cambio, EsFoto: Boolean;
begin
  if FEnCurso then Exit;
  FEnCurso := True;
  Cambio := False;
  try
    repeat
      Hizo := False;
      Parar := False;
      Res := await(TJSObject, TOffline.Cola);
      if isNull(Res['v']) then Break;
      Items := TJSArray(Res['v']);
      Contar(Items, Pend, Conf);
      Pintar(Items, TSession.UserId, FHechas, False);

      // sin internet o con la sesión vencida no se intenta enviar nada
      if (Pend = 0) or (not TSession.Existe) or THttp.SinRedSospechada then Break;

      for i := 0 to Items.length - 1 do
      begin
        if Parar then Break;
        It := TJSObject(Items[i]);
        if string(It['estado']) <> 'pendiente' then Continue;
        // lo hecho por otro usuario espera a que ese usuario entre (si no, quedaría a nombre de otro)
        if (string(It['usuario']) <> '') and (string(It['usuario']) <> TSession.UserId) then Continue;

        EsFoto := string(It['tipo']) = 'foto';
        if EsFoto then
        begin
          // foto guardada en este equipo: se sube al almacenamiento
          Tmp := await(TJSObject, TOffline.FotoLeer(string(It['ruta'])));
          if isNull(Tmp['v']) then
          begin
            // la foto ya no está en este equipo: no hay nada que subir
            Tmp := await(TJSObject, TOffline.Quitar(Integer(It['seq'])));
            Hizo := True;
            Cambio := True;
            Continue;
          end;
          R := await(TApiResponse, THttp.SubirFoto(string(It['ruta']), TJSObject(Tmp['v']),
            TSession.Token));
          // si ya estaba subida de un intento anterior, cuenta como hecha
          if (not R.Ok) and ((R.Status = 409) or (Pos('Duplicate', R.Body) > 0)) then
            R.Ok := True;
        end
        else
          R := await(TApiResponse, THttp.Send(string(It['metodo']), string(It['ruta']),
            string(It['cuerpo']), TSession.Token));

        if R.Ok then
        begin
          if EsFoto then
            Tmp := await(TJSObject, TOffline.FotoQuitar(string(It['ruta'])));
          Tmp := await(TJSObject, TOffline.Quitar(Integer(It['seq'])));
          Inc(FHechas);
          Hizo := True;
          Cambio := True;
          // el progreso se ve mientras se envía
          Tmp := await(TJSObject, TOffline.Cola);
          if not isNull(Tmp['v']) then
            Pintar(TJSArray(Tmp['v']), TSession.UserId, FHechas, False);
        end
        else if (R.Status = 0) or (R.Status = 401) or (R.Status = 408) or (R.Status = 429)
          or (R.Status >= 500) then
          Parar := True                     // sin red, sesión vencida o servidor ocupado: se reintenta luego
        else
        begin
          console.log('Pendiente rechazada ' + IntToStr(R.Status) + ': ' + R.Body);
          Tmp := await(TJSObject, TOffline.Marcar(Integer(It['seq']), 'conflicto', Copy(R.Body, 1, 500)));
          Hizo := True;
        end;
      end;
    until Parar or (not Hizo);

    Res := await(TJSObject, TOffline.Cola);
    if not isNull(Res['v']) then
    begin
      Items := TJSArray(Res['v']);
      Contar(Items, Pend, Conf);
      if (Pend = 0) and (FHechas > 0) then
      begin
        // terminó una tanda: si fue grande, el punto flotante avisa "Todo enviado"
        Pintar(Items, TSession.UserId, FHechas, FHechas >= 5);
        FHechas := 0;
      end
      else
        Pintar(Items, TSession.UserId, FHechas, False);
    end;
  finally
    FEnCurso := False;
  end;
  if Cambio then AvisarCambio;
end;

class procedure TSync.Arrancar;
var
  Fn, FnOn, FnRef: TTick;
begin
  Fn := @Tick;
  FnOn := @TickOnline;
  FnRef := @TickRefrescar;
  asm
    window.addEventListener('online', function () { FnOn(); });
    window.addEventListener('offline', function () { FnRef(); });
    window.addEventListener('cf-sesion-vencida', function () { FnRef(); });
    // al cambiar de pantalla la tarjeta se vuelve a colocar bajo el encabezado nuevo
    window.addEventListener('hashchange', function () { setTimeout(function () { FnRef(); }, 500); });
    // al volver a la app se comprueba la red enseguida
    document.addEventListener('visibilitychange', function () { if (!document.hidden) { Fn(); } });
    setInterval(function () { Fn(); }, 3000);
    setTimeout(function () { Fn(); }, 1500);
  end;
end;

initialization
  TSync.Arrancar;

end.
