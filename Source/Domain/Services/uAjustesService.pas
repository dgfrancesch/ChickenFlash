unit uAjustesService;

// Ajustes compartidos de la app (tabla tienda_ajustes).
// Cargar baja todas las claves y las deja en la copia local de uAjustes (cfaj_*),
// así Cobrar, Remesas e Inventario leen lo mismo en cualquier equipo o navegador.
// Guardar cambia una clave (solo admin, por RLS) y actualiza la copia local.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoAjuste = class
  public
    Ok: Boolean;
    Error: string;
  end;

  TAjustesService = class
  public
    [async]
    class function Cargar: Boolean;
    [async]
    class function Guardar(const Clave, Valor: string): TResultadoAjuste;
  end;

implementation

uses
  uSession, uAjustes;

class function TAjustesService.Cargar: Boolean;
var
  R: TApiResponse;
  Arr: TJSArray;
  O, Mapa: TJSObject;
  i: Integer;
begin
  Result := False;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/tienda_ajustes?select=clave,valor', '', TSession.Token));
  if not R.Ok then Exit;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  Mapa := TJSObject.new;
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    Mapa[string(O['clave'])] := string(O['valor']);
  end;
  TAjustes.DesdeBD(Mapa);
  Result := True;
end;

class function TAjustesService.Guardar(const Clave, Valor: string): TResultadoAjuste;
var
  Body, Mapa: TJSObject;
  R: TApiResponse;
  Ahora: string;
begin
  Result := TResultadoAjuste.Create;
  asm
    Ahora = new Date().toISOString();
  end;
  Body := TJSObject.new;
  Body['valor'] := Valor;
  Body['actualizado_en'] := Ahora;

  R := await(TApiResponse, THttp.Send('PATCH', '/rest/v1/tienda_ajustes?clave=eq.' + Clave,
    TJSJSON.stringify(Body), TSession.Token));

  if R.Ok and (Trim(R.Body) <> '[]') then
  begin
    Mapa := TJSObject.new;
    Mapa[Clave] := Valor;
    TAjustes.DesdeBD(Mapa);
    Result.Ok := True;
    Exit;
  end;

  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if R.Ok then
    Result.Error := 'No se pudo guardar (¿tu usuario es admin?).'
  else
    case R.Status of
      0:   Result.Error := 'Sin conexión: el cambio no se guardó.';
      400: Result.Error := 'Valor no válido.';
      401: Result.Error := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result.Error := 'Solo un admin puede cambiar los ajustes.';
    else
      Result.Error := 'No se pudo guardar (' + IntToStr(R.Status) + ').';
    end;
end;

end.
