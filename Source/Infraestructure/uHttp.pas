unit uHttp;

// Acceso a Supabase.
//  - Usa fetch con tiempo límite de 5 s: así se sabe rápido si hay internet de verdad.
//  - El estado de la red es GLOBAL (admin y cliente): en cuanto una petición o la prueba periódica
//    (Sondear) detecta que no hay internet, la app lo marca en toda la pantalla (barra naranja,
//    "En línea / Sin conexión" de cada pantalla, navigator.onLine) sin recargar ni cambiar de pestaña.
//    Se hace lanzando los eventos "offline" / "online" que las pantallas ya escuchan.
//  - Tras un fallo de red, durante 30 s no se vuelve a esperar: las peticiones fallan al instante
//    (admin: las lecturas salen de la copia y las escrituras pasan a la cola).
//  - La prueba (Sondear) solo se hace si hace falta: con sospecha de que no hay red, o con la
//    app a la vista y sin ninguna otra petición en los últimos 15 s (pesa ~1 KB).
//  - Si el token venció (401) lo renueva solo con el refresh_token y repite la petición.
//    Si el servidor rechaza el refresh_token:
//      * admin: sigue trabajando sin conexión y se le pide iniciar sesión (uReLogin).
//      * cliente: se borra la sesión y vuelve al login.
//  - MODO SIN CONEXIÓN SOLO PARA EL ADMIN: las lecturas (GET) se guardan en IndexedDB y sin
//    conexión se sirve la última copia, ajustada con lo que sigue pendiente de enviar.
//    El cliente (cf:rol = 'cliente') nunca usa copia: si no hay conexión, la petición falla.

interface

uses
  System.SysUtils, JS, Web;

type
  TApiResponse = class
  public
    Ok: Boolean;
    Status: Integer;
    Body: string;
    DeCache: Boolean;       // True = sin conexión: son los datos de la última copia guardada
    CacheHora: string;      // hora de esa copia
    Pendiente: Boolean;     // True = la operación quedó en la cola y se enviará sola (uSync)
  end;

  THttp = class
  private
    [async]
    class function Enviar(const Method, Path, Body, Token: string): TApiResponse;
    // 1 = renovado, 0 = sin red o servidor caído (se reintenta), -1 = rechazado (sesión perdida)
    [async]
    class function Renovar: Integer;
  public
    [async]
    class function Send(const Method, Path, Body, Token: string): TApiResponse;
    class procedure LimpiarCache;
    // True = la sesión es de un cliente: sin modo sin conexión
    class function EsCliente: Boolean;
    // True = se supone que no hay internet: no se espera otra vez
    class function SinRedSospechada: Boolean;
    // True = conviene comprobar la red ahora (sospecha de que no hay, o mucho rato sin contacto)
    class function NecesitaSonda: Boolean;
    // Prueba rápida (máx. 5 s) de si hay internet de verdad. Actualiza el estado de toda la app.
    [async]
    class function Sondear: Boolean;
    // Para cuando el navegador avisa que volvió la conexión
    class procedure RedRecuperada;
    // Después de iniciar sesión otra vez: se vuelve a trabajar con el servidor y se envía lo pendiente
    class procedure SesionRestablecida;
     // Sube una foto al almacenamiento (Storage). Renueva el token si hace falta.
    [async]
    class function SubirFoto(const Ruta: string; Archivo: TJSObject; const Token: string): TApiResponse;
  end;

implementation

uses
  uConfig, uSession, uOffline;

const
  MS_LECTURA = 5000;
  MS_ESCRITURA = 5000;        // funciones RPC (ventas, caja, stock...): son idempotentes y van a la cola
  MS_ESCRITURA_LARGA = 20000; // crear/editar productos, secciones, jabas...: no se repiten solas, se les da más tiempo
  MS_SONDA = 4000;
  PAUSA_SIN_RED = 30000;      // tras un fallo de red, cuánto se supone que sigue caída
  INTERVALO_SONDA = 5000;     // con internet y sin actividad: cada cuánto se comprueba que sigue (pesa < 1 KB)

var
  FSinRedHasta: Double;       // momento (ms) hasta el que se supone que no hay internet
  FUltimoContacto: Double;    // momento (ms) de la última respuesta del servidor

{ ---------- utilidades ---------- }

function Ahora: Double;
begin
  asm
    Result = Date.now();
  end;
end;

function NavEnLinea: Boolean;
begin
  asm
    Result = navigator.onLine !== false;
  end;
end;

// navigator.onLine solo cambia cuando se desconecta la tarjeta de red; un firewall o un Wi-Fi sin
// internet no lo cambian. Aquí se hace que también tenga en cuenta lo que detecta la app.
procedure InstalarRed;
begin
  asm
    if (window.CFRedOverride) { return; }
    window.CFRedOverride = true;
    window.CFSinRed = false;
    try {
      var d = Object.getOwnPropertyDescriptor(Navigator.prototype, 'onLine');
      var orig = d && d.get;
      Object.defineProperty(navigator, 'onLine', {
        configurable: true,
        get: function () { return (orig ? orig.call(navigator) : true) && !window.CFSinRed; }
      });
    } catch (e) { }
  end;
end;

// Fija el estado de la red para TODA la app (admin y cliente). Si cambia, lanza "offline" u
// "online" para que las pantallas (que ya los escuchan) actualicen su aviso al instante.
procedure MarcarRed(EnLinea: Boolean);
begin
  asm
    var antes = !window.CFSinRed;
    window.CFSinRed = !EnLinea;
    document.body.classList.toggle('sin-red', !EnLinea);
    if (antes !== EnLinea) {
      window.dispatchEvent(new Event(EnLinea ? 'online' : 'offline'));
    }
  end;
end;

// Nunca falla: devuelve {status, body}. Sin red o tiempo agotado => status 0.
function FetchJS(const Method, Url, ApiKey, Token, Body: string; Ms: Integer): TJSPromise;
begin
  asm
    var h = { 'apikey': ApiKey, 'Content-Type': 'application/json' };
    if (Token) { h['Authorization'] = 'Bearer ' + Token; }
    if (Method === 'PATCH' || Method === 'DELETE') { h['Prefer'] = 'return=representation'; }
    var ctrl = new AbortController();
    var timer = setTimeout(function () { ctrl.abort(); }, Ms);
    var o = { method: Method, headers: h, signal: ctrl.signal, cache: 'no-store' };
    if (Method !== 'GET' && Method !== 'DELETE') { o.body = Body; }
    Result = fetch(Url, o).then(function (r) {
      return r.text().then(function (t) { clearTimeout(timer); return { status: r.status, body: t }; });
    }).catch(function () { clearTimeout(timer); return { status: 0, body: '' }; });
  end;
end;

// Prueba de red barata: GET simple sin cabeceras especiales (no hay "preflight") y en modo no-cors.
// Si el servidor contesta lo que sea (aunque sea un 401), la promesa se cumple: hay internet.
// Si la red está caída o se agota el tiempo, falla.
function SondaFetch(const Url: string; Ms: Integer): TJSPromise;
begin
  asm
    var ctrl = new AbortController();
    var timer = setTimeout(function () { ctrl.abort(); }, Ms);
    Result = fetch(Url, { method: 'GET', mode: 'no-cors', signal: ctrl.signal, cache: 'no-store' })
      .then(function () { clearTimeout(timer); return { ok: true }; })
      .catch(function () { clearTimeout(timer); return { ok: false }; });
  end;
end;

// Nunca falla: devuelve {status, body}. Sin red o tiempo agotado => status 0.
function SubirFetchJS(const Base, Ruta, ApiKey, Token: string; Archivo: TJSObject; Ms: Integer): TJSPromise;
begin
  asm
    var ctrl = new AbortController();
    var timer = setTimeout(function () { ctrl.abort(); }, Ms);
    Result = fetch(Base + '/storage/v1/object/productos/' + Ruta, {
      method: 'POST',
      headers: { 'apikey': ApiKey, 'Authorization': 'Bearer ' + Token, 'Content-Type': 'image/jpeg' },
      body: Archivo,
      signal: ctrl.signal
    }).then(function (r) {
      return r.text().then(function (t) { clearTimeout(timer); return { status: r.status, body: t }; });
    }).catch(function () { clearTimeout(timer); return { status: 0, body: '' }; });
  end;
end;

// Varias peticiones que vencen a la vez comparten una sola renovación
function RefrescarFetch(const Base, ApiKey, Refresh: string): TJSPromise;
begin
  asm
    if (!window.CFRefreshP) {
      var ctrl = new AbortController();
      var timer = setTimeout(function () { ctrl.abort(); }, 20000);
      window.CFRefreshP = fetch(Base + '/auth/v1/token?grant_type=refresh_token', {
        method: 'POST',
        headers: { 'apikey': ApiKey, 'Content-Type': 'application/json' },
        body: JSON.stringify({ refresh_token: Refresh }),
        signal: ctrl.signal
      }).then(function (r) {
        return r.text().then(function (t) { clearTimeout(timer); return { status: r.status, body: t }; });
      }).catch(function () {
        clearTimeout(timer);
        return { status: 0, body: '' };
      }).then(function (x) {
        setTimeout(function () { window.CFRefreshP = null; }, 0);
        return x;
      });
    }
    Result = window.CFRefreshP;
  end;
end;

function HoraDe(Ms: Double): string;
begin
  asm
    Result = Ms ? new Date(Ms).toLocaleTimeString([], {hour: '2-digit', minute: '2-digit'}) : '';
  end;
end;

// True = el servidor ya no acepta la sesión guardada: hay que iniciar sesión otra vez (solo admin)
function SesionVencida: Boolean;
begin
  asm
    Result = window.CFSesionVencida === true;
  end;
end;

// El servidor ya no acepta la sesión (por ejemplo pasaron las 12 h).
//  - Admin: NO se cierra la app ni se pierde nada: sigue trabajando como si no hubiera conexión
//    (copia local y cola de pendientes) y se le pide iniciar sesión (uReLogin); al hacerlo,
//    lo pendiente se envía solo.
//  - Cliente: se borra la sesión y se recarga la página, así el .dpr abre el login.
procedure SesionPerdida;
begin
  if THttp.EsCliente then
  begin
    TSession.Clear;   // borra la sesión y cf:rol
    asm
      window.location.replace(window.location.pathname + window.location.search);
    end;
    Exit;
  end;

  asm
    if (!window.CFSesionVencida) {
      window.CFSesionVencida = true;
      window.dispatchEvent(new Event('cf-sesion-vencida'));
    }
  end;
end;

{ ---------- THttp ---------- }

class function THttp.EsCliente: Boolean;
begin
  asm
    Result = localStorage.getItem('cf:rol') === 'cliente';
  end;
end;

class procedure THttp.LimpiarCache;
var
  P: TJSPromise;
begin
  P := TOffline.LimpiarCopia;
  asm
    // copias antiguas en localStorage (versiones anteriores)
    Object.keys(localStorage)
      .filter(function (k) { return k.indexOf('cf:') === 0; })
      .forEach(function (k) { localStorage.removeItem(k); });
  end;
end;

class function THttp.SinRedSospechada: Boolean;
begin
  // admin con la sesión vencida: se trabaja igual que sin conexión hasta que inicie sesión
  // (al cliente nunca se le marca vencida: va directo al login)
  Result := SesionVencida or (not NavEnLinea) or (Ahora < FSinRedHasta);
end;

class function THttp.NecesitaSonda: Boolean;
begin
  if SesionVencida then
    Result := False                       // admin vencido: primero hay que iniciar sesión
  else
    Result := SinRedSospechada or ((Ahora - FUltimoContacto) > INTERVALO_SONDA);
end;

class procedure THttp.SesionRestablecida;
begin
  asm
    window.CFSesionVencida = false;
  end;
  FSinRedHasta := 0;
  MarcarRed(True);
end;

class procedure THttp.RedRecuperada;
begin
  FSinRedHasta := 0;
  MarcarRed(True);
end;

class function THttp.Sondear: Boolean;
var
  Res: TJSObject;
begin
  Res := await(TJSObject, SondaFetch(SB_URL + '/auth/v1/health', MS_SONDA));
  Result := Boolean(Res['ok']);
  if Result then
  begin
    FSinRedHasta := 0;
    FUltimoContacto := Ahora;
    MarcarRed(True);
  end
  else
  begin
    FSinRedHasta := Ahora + PAUSA_SIN_RED;
    MarcarRed(False);
  end;
end;

class function THttp.Enviar(const Method, Path, Body, Token: string): TApiResponse;
var
  Res: TJSObject;
  Ms: Integer;
begin
  Result := TApiResponse.Create;

  // Si hace poco falló la red no se espera otra vez el tiempo límite (el inicio de sesión sí se intenta)
  if SinRedSospechada and (Pos('/auth/', Path) = 0) then
  begin
    Result.Status := 0;
    Exit;
  end;

  if Method = 'GET' then
    Ms := MS_LECTURA
  else if Pos('/rpc/', Path) > 0 then
    Ms := MS_ESCRITURA
  else
    Ms := MS_ESCRITURA_LARGA;
  Res := await(TJSObject, FetchJS(Method, SB_URL + Path, SB_KEY, Token, Body, Ms));
  Result.Status := Integer(Res['status']);
  Result.Body := string(Res['body']);
  Result.Ok := (Result.Status >= 200) and (Result.Status < 300);

  if Result.Status = 0 then
  begin
    FSinRedHasta := Ahora + PAUSA_SIN_RED;
    MarcarRed(False);
  end
  else
  begin
    FSinRedHasta := 0;
    FUltimoContacto := Ahora;
    MarcarRed(True);
  end;
end;

class function THttp.Renovar: Integer;
var
  Res: TJSObject;
  Estado: Integer;
begin
  Result := -1;
  if TSession.RefreshToken = '' then Exit;
  Res := await(TJSObject, RefrescarFetch(SB_URL, SB_KEY, TSession.RefreshToken));
  Estado := Integer(Res['status']);
  if (Estado >= 200) and (Estado < 300) then
  begin
    TSession.Save(string(Res['body']));
    Result := 1;
  end
  else if (Estado = 400) or (Estado = 401) or (Estado = 403) or (Estado = 422) then
    Result := -1
  else
    Result := 0;
end;

class function THttp.Send(const Method, Path, Body, Token: string): TApiResponse;
var
  Estado: Integer;
  Res, Rec: TJSObject;
  P: TJSPromise;
begin
  Result := await(TApiResponse, Enviar(Method, Path, Body, Token));

  // token vencido: se renueva en silencio y se repite una vez
  if (Result.Status = 401) and (Token <> '') then
  begin
    Estado := await(Integer, Renovar);
    if Estado = 1 then
      Result := await(TApiResponse, Enviar(Method, Path, Body, TSession.Token))
    else if Estado = -1 then
    begin
      SesionPerdida;
      // admin: la lectura sale de la copia y la escritura pasa a la cola, igual que sin conexión
      Result.Status := 0;
      Result.Ok := False;
    end;
  end;

  // la copia local es solo para el admin: al cliente le llega el fallo tal cual
  if (Method <> 'GET') or EsCliente then Exit;

  if Result.Ok then
    P := TOffline.GuardarCopia(Path, Result.Body)          // lectura buena: se guarda la copia
  else if Result.Status = 0 then
  begin
    Res := await(TJSObject, TOffline.LeerCopia(Path));     // sin conexión: la última copia
    if not isNull(Res['v']) then
    begin
      Rec := TJSObject(Res['v']);
      Result.Body := string(Rec['v']);
      Result.Status := 200;
      Result.Ok := True;
      Result.DeCache := True;
      Result.CacheHora := HoraDe(Double(Rec['t']));
    end;
  end;

  // a lo que dice el servidor se le aplica lo que todavía no se ha enviado
  if Result.Ok then
  begin
    Res := await(TJSObject, TOffline.Aplicar(Path, Result.Body));
    if not isNull(Res['v']) then
      Result.Body := string(Res['v']);
  end;
end;

class function THttp.SubirFoto(const Ruta: string; Archivo: TJSObject; const Token: string): TApiResponse;
var
  Res: TJSObject;
  Estado: Integer;
begin
  Result := TApiResponse.Create;
  if SinRedSospechada then
  begin
    Result.Status := 0;
    Exit;
  end;

  Res := await(TJSObject, SubirFetchJS(SB_URL, Ruta, SB_KEY, Token, Archivo, 60000));
  Result.Status := Integer(Res['status']);

  // token vencido: se renueva en silencio y se repite una vez
  if (Result.Status = 401) and (Token <> '') then
  begin
    Estado := await(Integer, Renovar);
    if Estado = 1 then
    begin
      Res := await(TJSObject, SubirFetchJS(SB_URL, Ruta, SB_KEY, TSession.Token, Archivo, 60000));
      Result.Status := Integer(Res['status']);
    end
    else if Estado = -1 then
    begin
      SesionPerdida;
      Result.Status := 0;
      Exit;
    end;
  end;

  Result.Body := string(Res['body']);
  Result.Ok := (Result.Status >= 200) and (Result.Status < 300);

  if Result.Status = 0 then
  begin
    FSinRedHasta := Ahora + PAUSA_SIN_RED;
    MarcarRed(False);
  end
  else
  begin
    FSinRedHasta := 0;
    FUltimoContacto := Ahora;
    MarcarRed(True);
  end;
end;

initialization
  InstalarRed;

end.
