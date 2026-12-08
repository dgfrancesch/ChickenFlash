unit uAuthService;

interface

uses
  System.SysUtils, JS, Web,uHttp;

type
  TAuthResult = class
  public
    Ok: Boolean;
    Mensaje: string;
    Rol: string;   // 'admin' | 'cliente'
  end;

  TAuthService = class
  public
   [async]
    class function IntentarLogin(const Usuario, Clave, Dominio: string): TApiResponse;
    [async]
    class function Login(const Usuario, Clave: string): TAuthResult;
    [async]
    class function Logout: Boolean;
    class function HaySesion: Boolean;
  end;

implementation

uses
  WEBLib.JSON, uConfig, uSession;

[async]
class function TAuthService.IntentarLogin(const Usuario, Clave, Dominio: string): TApiResponse;
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  try
    J.AddPair('email', Usuario + Dominio);
    J.AddPair('password', Clave);
    Result := await(TApiResponse, THttp.Send('POST',
      '/auth/v1/token?grant_type=password', J.ToString, ''));
  finally
    J.Free;
  end;
end;

[async]
class function TAuthService.Login(const Usuario, Clave: string): TAuthResult;
var
  R: TApiResponse;
  U, Rol: string;
begin
  Result := TAuthResult.Create;
  U := LowerCase(Trim(Usuario));

  if (U = '') or (Clave = '') then
  begin
    Result.Mensaje := 'Escribe tu usuario y contraseña';
    Exit;
  end;

  Rol := 'admin';
  R := await(TApiResponse, IntentarLogin(U, Clave, DOMINIO));
  if (not R.Ok) and (R.Status = 400) then
  begin
    Rol := 'cliente';
    R := await(TApiResponse, IntentarLogin(U, Clave, DOMINIO_CLIENTE));
  end;

  if R.Ok then
  begin
    Result.Ok := True;
    Result.Rol := Rol;
    // Los clientes no guardan sesión hasta que exista fDashboardCliente;
    // si no, HaySesion los mandaría al panel de admin al recargar.
    if Rol = 'admin' then
      TSession.Save(R.Body);
  end
  else if R.Status = 400 then
    Result.Mensaje := 'Usuario o contraseña incorrectos'
  else if R.Status = 429 then
    Result.Mensaje := 'Demasiados intentos. Espera un momento.'
  else
    Result.Mensaje := 'No se pudo conectar. Revisa el internet.';
end;

[async]
class function TAuthService.Logout: Boolean;
var
  Token: string;
  R: TApiResponse;
begin
  Token := TSession.Token;
  try
    if Token <> '' then
      R := await(TApiResponse, THttp.Send('POST', '/auth/v1/logout?scope=local', '', Token));
  finally
    TSession.Clear;   // siempre se borra lo local, aunque falle el servidor
  end;
  Result := True;
end;

// Basta con tener una sesión guardada: si el token ya venció, uHttp lo renueva solo
// cuando hay conexión. Así la app abre sin internet aunque hayan pasado días.
class function TAuthService.HaySesion: Boolean;
begin
  Result := TSession.Existe;
end;

end.
