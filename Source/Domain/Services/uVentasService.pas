unit uVentasService;

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoMonto = class
  public
    Ok: Boolean;
    Error: string;
    Valor: Double;
  end;

  TResultadoVenta = class
  public
    Ok: Boolean;
    Error: string;
    Pendiente: Boolean;   // True = quedó guardada en este equipo y se envía sola (sin conexión o con otras pendientes delante)
  end;

  TVentasService = class
  public
    // Suma de las ventas completadas desde las 00:00 de hoy (hora del dispositivo).
    // Sin conexión incluye también las ventas que siguen pendientes de enviar.
    [async]
    class function VentasDeHoy: TResultadoMonto;
    // Guarda la venta completa (venta + items + pagos + stock + deuda).
    // Si el JSON trae "deudor_nuevo" usa registrar_venta_deudor_nuevo, que crea el
    // deudor y la venta en una sola transacción; si no, usa registrar_venta.
    // Pasa por la cola ordenada (uSync): reenviarla es seguro porque el servidor
    // ignora un id de venta que ya existe.
    [async]
    class function RegistrarVenta(const Json: string): TResultadoVenta;
  end;

implementation

uses
  uSession, uInventarioService, uSync;

function InicioDelDia: string;
begin
  asm
    var d = new Date();
    d.setHours(0, 0, 0, 0);
    Result = d.toISOString();
  end;
end;

class function TVentasService.VentasDeHoy: TResultadoMonto;
var
  R: TApiResponse;
  Arr: TJSArray;
  i: Integer;
  Suma: Double;
begin
  Result := TResultadoMonto.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/ventas?select=total_cup&estado=eq.completada&fecha=gte.' + InicioDelDia,
    '', TSession.Token));
  if not R.Ok then
  begin
    console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);   // detalle técnico
    Result.Error := 'No se pudieron cargar las ventas de hoy.';
    Exit;
  end;

  Arr := TJSArray(TJSJSON.parse(R.Body));
  Suma := 0;
  for i := 0 to Arr.length - 1 do
    Suma := Suma + Double(TJSObject(Arr[i])['total_cup']);
  Result.Valor := Suma;
  Result.Ok := True;
end;

class function TVentasService.RegistrarVenta(const Json: string): TResultadoVenta;
var
  R: TApiResponse;
  Rpc: string;
  RO: TResultado;
begin
  Result := TResultadoVenta.Create;
  if Pos('"deudor_nuevo"', Json) > 0 then
    Rpc := 'registrar_venta_deudor_nuevo'
  else
    Rpc := 'registrar_venta';

  R := await(TApiResponse, TSync.Escribir('venta', '/rest/v1/rpc/' + Rpc, '{"p_venta":' + Json + '}'));
  Result.Ok := R.Ok;
  Result.Pendiente := R.Pendiente;
  if R.Ok then
  begin
    // la venta ya bajó el stock: se ocultan los que quedaron en 0 (si quedó pendiente, se hará al enviarla)
    if not R.Pendiente then
      RO := await(TResultado, TInventarioService.OcultarAgotados);
    Exit;
  end;

  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if R.Status = 0 then
    Result.Error := 'Sin conexión y no se pudo guardar la venta en este equipo.'
  else if Pos('no autorizado', R.Body) > 0 then
    Result.Error := 'Tu usuario no es admin, no puede registrar ventas.'
  else if Pos('el deudor no tiene deudas', R.Body) > 0 then
    Result.Error := 'No se pudo crear el deudor sin deuda. Revisa el abono.'
  else if Pos('ya fue vendida', R.Body) > 0 then
    Result.Error := 'Una de las jabas ya fue vendida. Actualiza la lista y arma la venta de nuevo.'
  else
    case R.Status of
      401: Result.Error := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result.Error := 'No tienes permiso para registrar ventas.';
    else
      Result.Error := 'No se pudo guardar la venta (' + IntToStr(R.Status) + ').';
    end;
end;

end.
