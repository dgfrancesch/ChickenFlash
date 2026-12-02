unit uSync;

// Cola de operaciones que se envían al servidor SIEMPRE EN ORDEN.
//
//  - Escribir: lo que se guarda en la BD (venta, abrir/cerrar caja, movimientos...).
//    Si no hay nada pendiente y hay conexión, se envía directo y se devuelve la respuesta
//    del servidor. Si no hay conexión, o hay algo pendiente delante, pasa a la cola:
//    así un cierre de caja nunca se adelanta a las ventas que aún no se han enviado.
//  - Latido: cada 5 s comprueba la red cuando hace falta (ver THttp.NecesitaSonda) y envía la cola.
//    Así el estado "Sin conexión" aparece en toda la app en pocos segundos, sin recargar.
//  - Procesar: envía la cola en orden.
//      * Sin red, servidor ocupado o sesión por renovar: queda pendiente y se reintenta.
//      * El servidor la rechaza (ej. "la jaba ya fue vendida"): pasa a "conflicto" y se
//        sigue con las demás. No se reintenta sola.
//  - Refrescar: actualiza el aviso de pendientes al instante.
//  - El aviso de pendientes es una tarjeta con el mismo estilo que el aviso de "Caja cerrada"
//    de Vender (.db-caja), colocada bajo el encabezado de la pantalla actual.
//  - Avisa a las pantallas con el evento "cf-sync" cuando se envió algo.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TSync = class
  private
    class var FEnCurso: Boolean;
    class var FLatiendo: Boolean;
  public
    // Devuelve la respuesta del servidor; si quedó en la cola: Ok = True y Pendiente = True
    [async]
    class function Escribir(const Tipo, Ruta, Cuerpo: string): TApiResponse;
    [async]
    class procedure Procesar;
    // Solo cuenta lo pendiente y actualiza el aviso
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

// Tarjeta de pendientes: mismo aspecto que el aviso de caja cerrada de Vender
procedure Indicador(Pend, Conf: Integer);
begin
  asm
    window.CFPendientes = { pendientes: Pend, conflictos: Conf };
    var b = document.getElementById('cfPend');
    if (Pend === 0 && Conf === 0) { if (b) { b.remove(); } return; }

    var off = navigator.onLine === false;
    var tit, txt;
    if (Pend > 0 && off) {
      tit = 'Sin conexi\u00f3n \u00b7 Modo pendientes';
      txt = 'Lo que hagas se guarda en este equipo y se enviar\u00e1 solo cuando vuelva el internet.';
    } else if (Pend > 0) {
      tit = 'Enviando pendientes';
      txt = 'Se est\u00e1n enviando al servidor. Puedes seguir trabajando.';
    } else {
      tit = 'Hay operaciones con conflicto';
      txt = 'El servidor rechaz\u00f3 algo de lo hecho sin conexi\u00f3n. Revisa la cola con CFCola.lista().';
    }
    var partes = [];
    if (Pend > 0) { partes.push(Pend + (Pend === 1 ? ' pendiente' : ' pendientes') + ' por enviar'); }
    if (Conf > 0) { partes.push(Conf + ' con conflicto'); }

    var html = '<div class="db-caja-top"><div class="db-caja-ic"><svg class="db-i" viewBox="0 0 24 24">' +
      '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg></div>' +
      '<div class="db-caja-tx"><b>' + tit + '</b><small>' + txt + '</small></div></div>' +
      '<div class="db-caja-pend"><span>' + partes.join(' \u00b7 ') + '</span>' +
      '<a id="cfPendRe">Reintentar</a></div>';

    if (!b) {
      b = document.createElement('section');
      b.id = 'cfPend';
      b.className = 'db-caja';
    }
    if (b._h !== html) {
      b._h = html;
      b.innerHTML = html;
      var re = b.querySelector('#cfPendRe');
      if (re) {
        re.style.cursor = 'pointer';
        re.onclick = function (e) { e.preventDefault(); window.dispatchEvent(new Event('cf-reintentar')); };
      }
    }

    // se coloca bajo el encabezado de la pantalla que est\u00e9 abierta
    var sels = ['.db-main', '.cj-box', '.rp-box', '.inv', '#hvRoot', '#ajRoot', '#ddMain', '#cvRoot'];
    var cont = null;
    for (var i = 0; i < sels.length && !cont; i++) { cont = document.querySelector(sels[i]); }
    if (cont) {
      var h = null;
      for (var k = 0; k < cont.children.length; k++) {
        var c = cont.children[k];
        if (c.tagName === 'HEADER' || (c.classList && (c.classList.contains('top') || c.classList.contains('db-top')))) {
          h = c;
          break;
        }
      }
      if (b.parentNode !== cont || b.previousSibling !== h) {
        cont.insertBefore(b, h ? h.nextSibling : cont.firstChild);
      }
      b.style.cssText = '';
    } else if (!b.parentNode) {
      b.style.cssText = 'position:fixed;left:12px;right:12px;bottom:84px;z-index:50;margin:0';
      document.body.appendChild(b);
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

// Botón "Reintentar" de la tarjeta de pendientes
procedure TickReintentar;
begin
  THttp.RedRecuperada;
  TSync.Latido;
end;

class procedure TSync.Refrescar;
var
  Res: TJSObject;
  Items: TJSArray;
  Pend, Conf: Integer;
begin
  Res := await(TJSObject, TOffline.Cola);
  if isNull(Res['v']) then Exit;
  Items := TJSArray(Res['v']);
  Contar(Items, Pend, Conf);
  Indicador(Pend, Conf);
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

  // sin conexión (o con pendientes delante): a la cola
  Enc := await(TJSObject, TOffline.Encolar(Tipo, Ruta, Cuerpo, TSession.UserId));
  if Boolean(Enc['ok']) then
  begin
    Result.Ok := True;
    Result.Status := 202;
    Result.Pendiente := True;
    Result.Body := 'null';
    Refrescar;                              // el aviso aparece ya, sin esperar a Procesar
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
  Parar, Hizo, Cambio: Boolean;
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
      Indicador(Pend, Conf);

      // sin internet (lo detecta Latido) no se intenta enviar nada
      if (Pend = 0) or (not TSession.Existe) or THttp.SinRedSospechada then Break;

      for i := 0 to Items.length - 1 do
      begin
        if Parar then Break;
        It := TJSObject(Items[i]);
        if string(It['estado']) <> 'pendiente' then Continue;
        // lo hecho por otro usuario espera a que ese usuario entre (si no, quedaría a nombre de otro)
        if (string(It['usuario']) <> '') and (string(It['usuario']) <> TSession.UserId) then Continue;

        R := await(TApiResponse, THttp.Send(string(It['metodo']), string(It['ruta']),
          string(It['cuerpo']), TSession.Token));

        if R.Ok then
        begin
          Tmp := await(TJSObject, TOffline.Quitar(Integer(It['seq'])));
          Hizo := True;
          Cambio := True;
        end
        else if (R.Status = 0) or (R.Status = 401) or (R.Status = 408) or (R.Status = 429)
          or (R.Status >= 500) then
          Parar := True                     // sin red o servidor ocupado: se reintenta luego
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
      Indicador(Pend, Conf);
    end;
  finally
    FEnCurso := False;
  end;
  if Cambio then AvisarCambio;
end;

class procedure TSync.Arrancar;
var
  Fn, FnOn, FnRef, FnRe: TTick;
begin
  Fn := @Tick;
  FnOn := @TickOnline;
  FnRef := @TickRefrescar;
  FnRe := @TickReintentar;
  asm
    window.addEventListener('online', function () { FnOn(); });
    window.addEventListener('offline', function () { FnRef(); });
    window.addEventListener('cf-reintentar', function () { FnRe(); });
    // al cambiar de pantalla el aviso se vuelve a colocar bajo el encabezado nuevo
    window.addEventListener('hashchange', function () { setTimeout(function () { FnRef(); }, 500); });
    // al volver a la app se comprueba la red enseguida
    document.addEventListener('visibilitychange', function () { if (!document.hidden) { Fn(); } });
    setInterval(function () { Fn(); }, 5000);
    setTimeout(function () { Fn(); }, 1500);
  end;
end;

initialization
  TSync.Arrancar;

end.
