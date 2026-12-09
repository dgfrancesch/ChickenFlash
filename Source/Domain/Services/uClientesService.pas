unit uClientesService;

interface

uses
  System.SysUtils, JS, Web;

type
  TRegistroResult = class
  public
    Ok: Boolean;
    Mensaje: string;
  end;

  TClientesService = class
  public
    [async]
    class function Registrar(const Nombre, Usuario, Pais, Telefono, Clave: string): TRegistroResult;
  end;

implementation

uses
  WEBLib.JSON, uConfig, uHttp;

[async]
class function TClientesService.Registrar(const Nombre, Usuario, Pais,
  Telefono, Clave: string): TRegistroResult;
var
  J, D: TJSONObject;
  R: TApiResponse;
  U: string;
begin
  Result := TRegistroResult.Create;
  U := LowerCase(Trim(Usuario));

  if (Trim(Nombre) = '') or (U = '') or (Trim(Telefono) = '') then
    Result.Mensaje := 'Completa todos los campos'
  else if Length(Clave) < 6 then
    Result.Mensaje := 'La contraseña debe tener al menos 6 caracteres'
  else
  begin
    J := TJSONObject.Create;
    try
      D := TJSONObject.Create;
      D.AddPair('nombre', Trim(Nombre));
      D.AddPair('pais', Pais);
      D.AddPair('telefono', Trim(Telefono));
      J.AddPair('email', U + DOMINIO_CLIENTE);
      J.AddPair('password', Clave);
      J.AddPair('data', D);      // J es dueño de D
      R := await(TApiResponse, THttp.Send('POST', '/auth/v1/signup', J.ToString, ''));
    finally
      J.Free;
    end;

    // OJO: no se llama a TSession.Save; si no, HaySesion mandaría al cliente al panel de admin
        if R.Ok then
      Result.Ok := True
    else if Pos('user_already_exists', R.Body) > 0 then
      Result.Mensaje := 'Ese usuario ya existe, prueba con otro'
    else if Pos('weak_password', R.Body) > 0 then
      Result.Mensaje := 'Contraseña demasiado débil, usa otra'
    else if R.Status = 429 then
      Result.Mensaje := 'Demasiados intentos. Espera un momento.'
    else if R.Status = 0 then
      Result.Mensaje := 'No se pudo conectar. Revisa el internet.'
    else
      Result.Mensaje := 'Error ' + IntToStr(R.Status) + ': ' + Copy(R.Body, 1, 220); // TEMPORAL
  end;
end;

end.
