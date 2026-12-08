unit uIds;

// Numeros (ids) reservados en el servidor para crear productos, jabas y secciones SIN conexion.
// Con internet el equipo pide un lote y lo guarda en localStorage (una clave por tipo).
// Sin conexion cada elemento nuevo usa un id real ya reservado: las ventas pueden usarlo
// de inmediato, y al volver el internet se envia todo en orden con ese mismo id.
//   Tipos: p = productos, j = jabas, s = secciones

interface

uses
  System.SysUtils, JS, Web;

type
  TIds = class
  public
    // Saca un id reservado (0 = no queda ninguno)
    class function Tomar(const Tipo: string): Integer;
    class function Quedan(const Tipo: string): Integer;
    // Pide mas si quedan pocos. Solo con internet. True = hay o se obtuvieron
    [async]
    class function Rellenar: Boolean;
    // Tomar; si no queda ninguno y hay internet, pide un lote y vuelve a intentar
    [async]
    class function Obtener(const Tipo: string): Integer;
  end;

implementation

uses
  uHttp, uSession;

var
  FOcupado: Boolean;

function Leer(const Tipo: string): string;
var
  V: JSValue;
begin
  V := window.localStorage.getItem('cf_ids_' + Tipo);
  if isString(V) then
    Result := string(V)
  else
    Result := '';
end;

procedure Guardar(const Tipo, Lista: string);
begin
  window.localStorage.setItem('cf_ids_' + Tipo, Lista);
end;

procedure AgregarLista(const Tipo: string; Arr: TJSArray);
var
  L: string;
  I: Integer;
begin
  if Arr = nil then Exit;
  L := Leer(Tipo);
  for I := 0 to Arr.Length - 1 do
  begin
    if L <> '' then L := L + ',';
    L := L + IntToStr(Integer(Arr[I]));
  end;
  Guardar(Tipo, L);
end;

procedure Agregar(const Json: string);
var
  O: TJSObject;
begin
  try
    O := TJSJSON.parseObject(Json);
    if isArray(O['productos']) then AgregarLista('p', TJSArray(O['productos']));
    if isArray(O['jabas']) then AgregarLista('j', TJSArray(O['jabas']));
    if isArray(O['secciones']) then AgregarLista('s', TJSArray(O['secciones']));
  except
    console.log('Respuesta de ids no valida');
  end;
end;

class function TIds.Tomar(const Tipo: string): Integer;
var
  L: string;
  P: Integer;
begin
  Result := 0;
  L := Leer(Tipo);
  if L = '' then Exit;
  P := Pos(',', L);
  if P = 0 then
  begin
    Result := StrToIntDef(L, 0);
    Guardar(Tipo, '');
  end
  else
  begin
    Result := StrToIntDef(Copy(L, 1, P - 1), 0);
    Guardar(Tipo, Copy(L, P + 1, Length(L)));
  end;
end;

class function TIds.Quedan(const Tipo: string): Integer;
var
  L: string;
  I: Integer;
begin
  Result := 0;
  L := Leer(Tipo);
  if L = '' then Exit;
  Result := 1;
  for I := 1 to Length(L) do
    if L[I] = ',' then Inc(Result);
end;

class function TIds.Rellenar: Boolean;
var
  R: TApiResponse;
  P, J, S: Integer;
  Cuerpo: string;
begin
  Result := False;
  if FOcupado or (not TSession.Existe) or THttp.SinRedSospechada then Exit;

  P := 0;
  J := 0;
  S := 0;
  if Quedan('p') < 10 then P := 30;
  if Quedan('j') < 60 then J := 150;
  if Quedan('s') < 5 then S := 15;
  if (P + J + S) = 0 then
  begin
    Result := True;
    Exit;
  end;

  Cuerpo := '{"p_productos":' + IntToStr(P) +
            ',"p_jabas":' + IntToStr(J) +
            ',"p_secciones":' + IntToStr(S) + '}';

  FOcupado := True;
  try
    R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/reservar_ids', Cuerpo, TSession.Token));
  finally
    FOcupado := False;
  end;

  if not R.Ok then
  begin
    console.log(R.Status);
    console.log(R.Body);
    Exit;
  end;

  Agregar(R.Body);
  Result := True;
end;

class function TIds.Obtener(const Tipo: string): Integer;
begin
  Result := Tomar(Tipo);
  if Result > 0 then Exit;
  await(Boolean, Rellenar);
  Result := Tomar(Tipo);
end;

end.
