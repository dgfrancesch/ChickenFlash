unit uReLogin;

// Cuando el servidor ya no acepta la sesión (por ejemplo pasaron las 12 h), la app NO se cierra
// ni pierde nada: sigue trabajando como sin conexión (copia local y cola de pendientes) y esta
// ventana pide iniciar sesión otra vez. Al lograrlo, lo pendiente se envía solo.
//
// Se abre sola cuando la sesión vence, y también desde "Iniciar sesión" de la tarjeta o del
// punto flotante de pendientes (uSync). "Más tarde" la cierra sin perder nada.
//
// Solo es para el admin: en la tienda del cliente (cf:rol = 'cliente') nunca se muestra.

interface

uses
  System.SysUtils, JS, Web;

type
  TReLogin = class
  public
    class procedure Iniciar;
  end;

implementation

uses
  uAuthService, uSession, uHttp, uSync;

type
  TLoginFn = procedure(const Usuario, Clave: string; Cb: TJSFunction);
  TUserFn = function: string;

function UsuarioActual: string;
begin
  Result := LowerCase(TSession.UserName);
end;

[async]
procedure LoginInterno(const Usuario, Clave: string; Cb: TJSFunction);
var
  R: TAuthResult;
  Ok: Boolean;
  Msg: string;
begin
  try
    R := await(TAuthResult, TAuthService.Login(Usuario, Clave));
    Ok := R.Ok;
    Msg := R.Mensaje;
  except
    Ok := False;
    Msg := 'No se pudo iniciar sesión. Intenta de nuevo.';
  end;
  if Ok then
  begin
    THttp.SesionRestablecida;            // vuelve a trabajar con el servidor
    TSync.Procesar;                      // y envía lo pendiente
  end;
  asm
    Cb(Ok, Msg);
  end;
end;

procedure LoginPuente(const Usuario, Clave: string; Cb: TJSFunction);
begin
  LoginInterno(Usuario, Clave, Cb);
end;

class procedure TReLogin.Iniciar;
var
  FnL: TLoginFn;
  FnU: TUserFn;
begin
  FnL := @LoginPuente;
  FnU := @UsuarioActual;
  asm
    window.CFReLogin = FnL;
    window.CFReLoginUser = FnU;

    var campo = 'display:block;width:100%;box-sizing:border-box;margin-bottom:8px;padding:12px;' +
      'background:#0b1426;color:#fff;-webkit-text-fill-color:#fff;border:1px solid #33425e;' +
      'border-radius:12px;font-size:16px';

    var mostrar = function () {
      // la tienda del cliente no usa esta ventana
      if (localStorage.getItem('cf:rol') === 'cliente') { return; }
      if (document.getElementById('cfLogin')) { return; }
      var n = (window.CFPendientes && window.CFPendientes.pendientes) || 0;
      var o = document.createElement('div');
      o.id = 'cfLogin';
      o.style.cssText = 'position:fixed;top:0;left:0;right:0;bottom:0;z-index:4000;background:rgba(4,9,20,.82);' +
        'display:flex;align-items:center;justify-content:center;padding:16px;' +
        'font:14px/1.4 system-ui,-apple-system,Segoe UI,Roboto,sans-serif';
      o.innerHTML =
        '<div style="width:100%;max-width:380px;background:#1b2840;border:1px solid #33425e;' +
          'border-top:3px solid #b91c1c;border-radius:22px;padding:20px;color:#f1f5fb">' +
          '<b style="font-size:18px;display:block">Tu sesi\u00f3n venci\u00f3</b>' +
          '<p style="margin:8px 0 14px;color:#93a0b6">Sigues trabajando normal. ' +
            (n > 0 ? 'Tus ' + n + (n === 1 ? ' pendiente se enviar\u00e1' : ' pendientes se enviar\u00e1n') + ' apenas inicies sesi\u00f3n.'
                   : 'Inicia sesi\u00f3n para volver a conectarte con el servidor.') + '</p>' +
          '<input id="cfLoginU" type="text" autocomplete="username" autocapitalize="none" placeholder="Usuario" style="' + campo + '">' +
          '<input id="cfLoginP" type="password" autocomplete="current-password" placeholder="Contrase\u00f1a" style="' + campo + '">' +
          '<div id="cfLoginMsg" style="min-height:18px;margin:4px 0 10px;color:#fb923c;text-align:center"></div>' +
          '<button id="cfLoginOk" type="button" style="width:100%;padding:14px;border:0;border-radius:999px;' +
            'background:#eab308;color:#1a1300;font:800 16px system-ui,sans-serif;cursor:pointer">Iniciar sesi\u00f3n</button>' +
          '<button id="cfLoginLater" type="button" style="width:100%;margin-top:8px;padding:10px;border:0;' +
            'background:none;color:#93a0b6;font:600 14px system-ui,sans-serif;cursor:pointer">M\u00e1s tarde</button>' +
        '</div>';
      document.body.appendChild(o);

      var U = o.querySelector('#cfLoginU'), P = o.querySelector('#cfLoginP');
      var M = o.querySelector('#cfLoginMsg'), ok = o.querySelector('#cfLoginOk');
      var enviar = function () {
        var u = U.value.trim(), p = P.value;
        if (!u || !p) { M.textContent = 'Escribe tu usuario y contrase\u00f1a.'; return; }
        ok.disabled = true;
        M.textContent = 'Entrando...';
        window.CFReLogin(u, p, function (bien, msg) {
          ok.disabled = false;
          if (bien) { o.remove(); }
          else { M.textContent = msg || 'No se pudo iniciar sesi\u00f3n.'; }
        });
      };
      ok.onclick = enviar;
      P.onkeydown = function (e) { if (e.key === 'Enter') { enviar(); } };
      o.querySelector('#cfLoginLater').onclick = function () { o.remove(); };
      U.value = (window.CFReLoginUser && window.CFReLoginUser()) || '';
      (U.value ? P : U).focus();
    };

    window.addEventListener('cf-sesion-vencida', mostrar);
    window.addEventListener('cf-pedir-login', mostrar);
  end;
end;

initialization
  TReLogin.Iniciar;

end.
