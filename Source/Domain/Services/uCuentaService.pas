unit uCuentaService;

// Mi cuenta del cliente (07_cuenta.sql: mi_cuenta / guardar_mi_cuenta) y cambio de contraseña.
// Solo con conexión: valida en el servidor.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TCuenta = class
  public
    Nombre: string;
    Usuario: string;
    Email: string;
    Telefono: string;
    Direccion: string;
    Municipio: string;
    Pais: string;
  end;

  TResultadoCuenta = class
  public
    Ok: Boolean;
    Error: string;
    Cuenta: TCuenta;
  end;

  TResultadoClave = class
  public
    Ok: Boolean;
    Error: string;
  end;

  TCuentaService = class
  public
    [async]
    class function Cargar: TResultadoCuenta;
    [async]
    class function Guardar(C: TCuenta): TResultadoCuenta;
    // Comprueba la contraseña actual iniciando sesión con ella y luego fija la nueva
    [async]
    class function CambiarClave(const Usuario, Actual, Nueva: string): TResultadoClave;
  end;

implementation

uses
  uSession, uConfig, uAuthService;

function TextoJS(V: JSValue): string;
begin
  if isNull(V) or isUndefined(V) then Result := '' else Result := string(V);
end;

function LeerCuenta(const Body: string): TCuenta;
var
  O: TJSObject;
begin
  Result := nil;
  if Trim(Body) = 'null' then Exit;
  try
    O := TJSObject(TJSJSON.parse(Body));
    if not Assigned(O) then Exit;
    Result := TCuenta.Create;
    Result.Nombre := TextoJS(O['nombre']);
    Result.Usuario := TextoJS(O['usuario']);
    Result.Email := TextoJS(O['email']);
    Result.Telefono := TextoJS(O['telefono']);
    Result.Direccion := TextoJS(O['direccion']);
    Result.Municipio := TextoJS(O['municipio']);
    Result.Pais := TextoJS(O['pais']);
  except
    Result := nil;
  end;
end;

function MsgError(R: TApiResponse): string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if R.Status = 0 then
    Result := 'Sin conexión. Conéctate a internet para continuar.'
  else if Pos('clientes_email_check', R.Body) > 0 then
    Result := 'El correo no es válido.'
  else if Pos('falta el tel', R.Body) > 0 then
    Result := 'Escribe tu teléfono.'
  else if Pos('no autorizado', R.Body) > 0 then
    Result := 'Esta cuenta no es de cliente.'
  else
    case R.Status of
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'No tienes permiso para hacer esto.';
    else
      Result := 'No se pudo completar la operación (' + IntToStr(R.Status) + ').';
    end;
end;

class function TCuentaService.Cargar: TResultadoCuenta;
var
  R: TApiResponse;
begin
  Result := TResultadoCuenta.Create;
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/mi_cuenta', '{}', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Result.Cuenta := LeerCuenta(R.Body);
  Result.Ok := Result.Cuenta <> nil;
  if not Result.Ok then
    Result.Error := 'No se encontró tu cuenta de cliente.';
end;

class function TCuentaService.Guardar(C: TCuenta): TResultadoCuenta;
var
  O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoCuenta.Create;
  O := TJSObject.new;
  O['p_email'] := C.Email;
  O['p_telefono'] := C.Telefono;
  O['p_direccion'] := C.Direccion;
  O['p_municipio'] := C.Municipio;
  O['p_pais'] := C.Pais;
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/guardar_mi_cuenta',
    TJSJSON.stringify(O), TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Result.Cuenta := LeerCuenta(R.Body);
  Result.Ok := Result.Cuenta <> nil;
  if not Result.Ok then
    Result.Error := 'No se pudo leer tu cuenta.';
end;

class function TCuentaService.CambiarClave(const Usuario, Actual, Nueva: string): TResultadoClave;
var
  R: TApiResponse;
  O: TJSObject;
begin
  Result := TResultadoClave.Create;

  // 1) la contraseña actual se comprueba iniciando sesión con ella
  R := await(TApiResponse, TAuthService.IntentarLogin(LowerCase(Usuario), Actual, DOMINIO_CLIENTE));
  if not R.Ok then
  begin
    if R.Status = 400 then
      Result.Error := 'La contraseña actual no es correcta.'
    else if R.Status = 429 then
      Result.Error := 'Demasiados intentos. Espera un momento.'
    else if R.Status = 0 then
      Result.Error := 'Sin conexión. Conéctate a internet para cambiarla.'
    else
      Result.Error := 'No se pudo verificar la contraseña actual (' + IntToStr(R.Status) + ').';
    Exit;
  end;
  TSession.Save(R.Body);          // sesión recién verificada

  // 2) nueva contraseña
  O := TJSObject.new;
  O['password'] := Nueva;
  R := await(TApiResponse, THttp.Send('PUT', '/auth/v1/user', TJSJSON.stringify(O), TSession.Token));
  if R.Ok then
  begin
    Result.Ok := True;
    Exit;
  end;
  console.log('Error auth ' + IntToStr(R.Status) + ': ' + R.Body);
  if Pos('same_password', R.Body) > 0 then
    Result.Error := 'La nueva contraseña debe ser distinta a la actual.'
  else if Pos('weak_password', R.Body) > 0 then
    Result.Error := 'La nueva contraseña es demasiado débil.'
  else if R.Status = 0 then
    Result.Error := 'Sin conexión. Conéctate a internet para cambiarla.'
  else
    Result.Error := 'No se pudo cambiar la contraseña (' + IntToStr(R.Status) + ').';
end;

end.
