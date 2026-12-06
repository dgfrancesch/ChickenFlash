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
    Pendiente: Boolean;   // True = quedó guardado en este equipo y se envía solo
  end;

  TCajaService = class
  public
    // Lecturas: reciben un nombre corto ('resumen', 'historial:30', ...), no una URL
    [async]
    class function Leer(const Nombre: string): TResultadoCaja;
    // Escrituras. abrir_caja, cerrar_caja, caja_movimiento y caja_quitar_movimiento pasan
    // por la cola ordenada (uSync): funcionan sin conexión y siempre en el orden en que se hicieron.
    [async]
    class function Ejecutar(const Funcion, Body: string): TResultadoCaja;
    [async]
    class function Estado: TResultadoCaja;
  end;

implementation

uses
  uSession, uSync;

// Convierte el nombre corto en la ruta real de la BD
function RutaDe(const Nombre: string): string;
begin
  if Nombre = 'estado' then
    Result := '/rest/v1/rpc/caja_estado'
  else if Nombre = 'resumen' then
    Result := '/rest/v1/rpc/caja_resumen'
  else if Nombre = 'pendientes' then
    Result := '/rest/v1/rpc/caja_pendientes'
  else if Copy(Nombre, 1, 10) = 'historial:' then
    Result := '/rest/v1/rpc/caja_historial?p_limite=' + IntToStr(StrToIntDef(Copy(Nombre, 11, 10), 30))
  else if Copy(Nombre, 1, 8) = 'detalle:' then
    Result := '/rest/v1/rpc/caja_detalle?p_id=' + IntToStr(StrToIntDef(Copy(Nombre, 9, 10), 0))
  else if Copy(Nombre, 1, 8) = 'reporte:' then
    Result := '/rest/v1/rpc/caja_reporte_mes?p_anio=' + IntToStr(StrToIntDef(Copy(Nombre, 9, 4), 0)) +
      '&p_mes=' + IntToStr(StrToIntDef(Copy(Nombre, 14, 2), 0))
  else
    Result := '';
end;
// Tipo en la cola de las funciones que se pueden hacer sin conexión ('' = solo con conexión)
function TipoDe(const Funcion: string): string;
begin
  if Funcion = 'abrir_caja' then
    Result := 'caja_abrir'
  else if Funcion = 'cerrar_caja' then
    Result := 'caja_cerrar'
  else if Funcion = 'caja_movimiento' then
    Result := 'caja_mov'
  else if Funcion = 'caja_quitar_movimiento' then
    Result := 'caja_quitar'
  else
    Result := '';
end;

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

class function TCajaService.Leer(const Nombre: string): TResultadoCaja;
var
  R: TApiResponse;
  Url: string;
begin
  Result := TResultadoCaja.Create;
  Result.Json := 'null';
  Url := RutaDe(Nombre);
  if Url = '' then
  begin
    Result.Error := 'Consulta no válida.';
    Exit;
  end;
  R := await(TApiResponse, THttp.Send('GET', Url, '', TSession.Token));
  Result.DeCache := R.DeCache;
  if not R.Ok then
  begin
    if R.Status = 0 then
      Result.Error := 'Sin conexión y sin copia guardada. Abre esta pantalla una vez con internet.'
    else
      Result.Error := MensajeDe(R);
    Exit;
  end;
  Result.Json := R.Body;
  Result.Ok := True;
end;

class function TCajaService.Ejecutar(const Funcion, Body: string): TResultadoCaja;
var
  R: TApiResponse;
  Tipo: string;
begin
  Result := TResultadoCaja.Create;
  Result.Json := 'null';
  Tipo := TipoDe(Funcion);
  if Tipo <> '' then
    R := await(TApiResponse, TSync.Escribir(Tipo, '/rest/v1/rpc/' + Funcion, Body))
  else
    R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/' + Funcion, Body, TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MensajeDe(R);
    Exit;
  end;
  Result.Json := R.Body;
  Result.Pendiente := R.Pendiente;
  Result.Ok := True;
end;

class function TCajaService.Estado: TResultadoCaja;
begin
  Result := await(TResultadoCaja, Leer('estado'));
end;

end.
