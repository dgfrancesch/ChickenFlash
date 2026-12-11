unit uBeneficiariosService;

// Beneficiarios de la cuenta del cliente (tabla beneficiarios, 05_beneficiarios.sql).
// El cliente solo ve los suyos (RLS). "Eliminar" lo desactiva para no romper pedidos anteriores.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TBeneficiario = class
  public
    Id: Integer;
    Nombre: string;
    Parentesco: string;
    Telefono: string;
    Municipio: string;
    Carnet: string;            // '' = sin carnet
    Direccion: string;
  end;

  TResultadoBeneficiarios = class
  public
    Ok: Boolean;
    Error: string;
    Items: array of TBeneficiario;
  end;

  TResultadoBen = class
  public
    Ok: Boolean;
    Error: string;
  end;

  TBeneficiariosService = class
  public
    [async]
    class function Cargar: TResultadoBeneficiarios;
    [async]
    class function Crear(B: TBeneficiario): TResultadoBen;
    [async]
    class function Eliminar(Id: Integer): TResultadoBen;
    [async]
class function Actualizar(B: TBeneficiario): TResultadoBen;
  end;

implementation

uses
  uSession;

function TextoJS(V: JSValue): string;
begin
  if isNull(V) or isUndefined(V) then Result := '' else Result := string(V);
end;

function MsgError(R: TApiResponse): string;
begin
  case R.Status of
    0:   Result := 'Sin conexión. Conéctate a internet para guardar.';
    400: Result := 'Revisa los datos (el carnet debe tener 11 dígitos).';
    401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
    403: Result := 'No tienes permiso para hacer esto.';
  else
    Result := 'No se pudo completar la operación (' + IntToStr(R.Status) + ').';
  end;
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
end;

class function TBeneficiariosService.Cargar: TResultadoBeneficiarios;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  B: TBeneficiario;
  i: Integer;
begin
  Result := TResultadoBeneficiarios.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/beneficiarios?select=id,nombre,parentesco,telefono,municipio,carnet,direccion'
    + '&activo=eq.true&order=creado_en.desc,id.desc', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    B := TBeneficiario.Create;
    B.Id := Integer(O['id']);
    B.Nombre := TextoJS(O['nombre']);
    B.Parentesco := TextoJS(O['parentesco']);
    B.Telefono := TextoJS(O['telefono']);
    B.Municipio := TextoJS(O['municipio']);
    B.Carnet := TextoJS(O['carnet']);
    B.Direccion := TextoJS(O['direccion']);
    Result.Items[i] := B;
  end;
  Result.Ok := True;
end;

class function TBeneficiariosService.Crear(B: TBeneficiario): TResultadoBen;
var
  O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoBen.Create;
  O := TJSObject.new;                          // cliente_id lo pone la BD (auth.uid())
  O['nombre'] := Trim(B.Nombre);
  if Trim(B.Parentesco) <> '' then O['parentesco'] := Trim(B.Parentesco) else O['parentesco'] := null;
  O['telefono'] := Trim(B.Telefono);
  O['municipio'] := Trim(B.Municipio);
  if Trim(B.Carnet) <> '' then O['carnet'] := Trim(B.Carnet) else O['carnet'] := null;
  O['direccion'] := Trim(B.Direccion);
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/beneficiarios',
    TJSJSON.stringify(O), TSession.Token));
  Result.Ok := R.Ok;
  if not R.Ok then
    Result.Error := MsgError(R);
end;

class function TBeneficiariosService.Eliminar(Id: Integer): TResultadoBen;
var
  O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoBen.Create;
  O := TJSObject.new;
  O['activo'] := False;
  R := await(TApiResponse, THttp.Send('PATCH', '/rest/v1/beneficiarios?id=eq.' + IntToStr(Id),
    TJSJSON.stringify(O), TSession.Token));
  Result.Ok := R.Ok;
  if not R.Ok then
    Result.Error := MsgError(R)
  else if Trim(R.Body) = '[]' then
  begin
    Result.Ok := False;
    Result.Error := 'No se pudo eliminar este beneficiario.';
  end;
end;

class function TBeneficiariosService.Actualizar(B: TBeneficiario): TResultadoBen;
var
  O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoBen.Create;
  O := TJSObject.new;
  O['nombre'] := Trim(B.Nombre);
  if Trim(B.Parentesco) <> '' then O['parentesco'] := Trim(B.Parentesco) else O['parentesco'] := null;
  O['telefono'] := Trim(B.Telefono);
  O['municipio'] := Trim(B.Municipio);
  if Trim(B.Carnet) <> '' then O['carnet'] := Trim(B.Carnet) else O['carnet'] := null;
  O['direccion'] := Trim(B.Direccion);
  R := await(TApiResponse, THttp.Send('PATCH', '/rest/v1/beneficiarios?id=eq.' + IntToStr(B.Id),
    TJSJSON.stringify(O), TSession.Token));
  Result.Ok := R.Ok;
  if not R.Ok then
    Result.Error := MsgError(R)
  else if Trim(R.Body) = '[]' then
  begin
    Result.Ok := False;
    Result.Error := 'No se pudo actualizar este beneficiario.';
  end;
end;

end.
