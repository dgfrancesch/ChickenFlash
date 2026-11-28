unit uCajaService;

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoCaja = class
  public
    Ok: Boolean;
    Error: string;
    Json: string;
    DeCache: Boolean;     // True = sin conexión, son los datos de la última copia
  end;

  TCajaService = class
  public
    // Lecturas (GET a una función STABLE): sirven de la copia local sin conexión
    [async]
    class function Leer(const Ruta: string): TResultadoCaja;
    // Escrituras (POST a una función): nunca salen de la copia
    [async]
    class function Ejecutar(const Funcion, Body: string): TResultadoCaja;
  end;

implementation

uses
  uSession;

function MensajeDe(R: TApiResponse): string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);   // detalle técnico
  if Pos('no autorizado', R.Body) > 0 then
    Result := 'Tu usuario no es admin, no puede usar la caja.'
  else if Pos('no hay caja abierta', R.Body) > 0 then
    Result := 'No hay caja abierta.'
  else if Pos('ya está cerrada', R.Body) > 0 then
    Result := 'Esa caja ya fue cerrada. Actualiza la pantalla.'
  else if Pos('la caja no existe', R.Body) > 0 then
    Result := 'La caja no existe. Actualiza la pantalla.'
  else if Pos('falta el motivo', R.Body) > 0 then
    Result := 'Escribe el motivo de la diferencia.'
  else if Pos('monto inválido', R.Body) > 0 then
    Result := 'El monto no es válido.'
  else if Pos('fondo inválido', R.Body) > 0 then
    Result := 'El fondo inicial no es válido.'
  else
    case R.Status of
      0:   Result := 'Sin conexión. No se guardó nada; intenta de nuevo cuando vuelva internet.';
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'No tienes permiso para usar la caja.';
    else
      Result := 'No se pudo completar la operación (' + IntToStr(R.Status) + ').';
    end;
end;

class function TCajaService.Leer(const Ruta: string): TResultadoCaja;
var
  R: TApiResponse;
begin
  Result := TResultadoCaja.Create;
  Result.Json := 'null';
  R := await(TApiResponse, THttp.Send('GET', Ruta, '', TSession.Token));
  Result.DeCache := R.DeCache;
  if not R.Ok then
  begin
    Result.Error := MensajeDe(R);
    Exit;
  end;
  Result.Json := R.Body;
  Result.Ok := True;
end;

class function TCajaService.Ejecutar(const Funcion, Body: string): TResultadoCaja;
var
  R: TApiResponse;
begin
  Result := TResultadoCaja.Create;
  Result.Json := 'null';
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/' + Funcion, Body, TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MensajeDe(R);
    Exit;
  end;
  Result.Json := R.Body;
  Result.Ok := True;
end;

end.
