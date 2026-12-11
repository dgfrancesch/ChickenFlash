unit uHistorialService;

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoAnular = class
  public
    Ok: Boolean;
    Error: string;
    Pendiente: Boolean;   // True = quedó en la cola y se enviará sola
  end;

  THistorialService = class
  public
    // Nombres de los administradores (id, nombre)
    [async]
    class function Perfiles: TApiResponse;
    // Ventas con sus items y pagos. Filtro: 'hoy', 'ayer' u otro = todas (límite 500)
    [async]
    class function Ventas(const Filtro: string): TApiResponse;
    // Anula una venta (anular_venta). Sin conexión queda en la cola, en orden.
    [async]
    class function Anular(const VentaId, Motivo: string): TResultadoAnular;
  end;

implementation

uses
  uSession, uSync;

function RutaVentas(const Filtro: string): string;
begin
  asm
  var q = '/rest/v1/ventas?select=id,codigo,fecha,total_cup,estado,nota,usuario_id,' +
            'venta_items(nombre,cantidad,subtotal_cup),' +
            'pagos(metodo,moneda,monto,monto_cup)' +
            '&order=fecha.desc&limit=500';
    var hoy = new Date(); hoy.setHours(0, 0, 0, 0);
    if (Filtro === 'hoy') {
      q += '&fecha=gte.' + hoy.toISOString();
    } else if (Filtro === 'ayer') {
      var ayer = new Date(hoy); ayer.setDate(ayer.getDate() - 1);
      q += '&fecha=gte.' + ayer.toISOString() + '&fecha=lt.' + hoy.toISOString();
    }
    Result = q;
  end;
end;

function CuerpoAnular(const Id, Motivo: string): string;
begin
  asm
    Result = JSON.stringify({ p_id: Id, p_motivo: Motivo ? Motivo : null, p_hora: new Date().toISOString() });
  end;
end;

class function THistorialService.Perfiles: TApiResponse;
begin
  Result := await(TApiResponse,
    THttp.Send('GET', '/rest/v1/perfiles?select=id,nombre', '', TSession.Token));
end;

class function THistorialService.Ventas(const Filtro: string): TApiResponse;
begin
  Result := await(TApiResponse,
    THttp.Send('GET', RutaVentas(Filtro), '', TSession.Token));
end;

class function THistorialService.Anular(const VentaId, Motivo: string): TResultadoAnular;
var
  R: TApiResponse;
begin
  Result := TResultadoAnular.Create;
  // anular_venta es idempotente: si ya estaba anulada devuelve "repetida" y no hace nada
  R := await(TApiResponse, TSync.Escribir('anular', '/rest/v1/rpc/anular_venta',
    CuerpoAnular(VentaId, Motivo)));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Pendiente := R.Pendiente;
    Exit;
  end;

  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if Pos('no autorizado', R.Body) > 0 then
    Result.Error := 'Tu usuario no es admin, no puede eliminar ventas.'
  else if Pos('caja cerrada', R.Body) > 0 then
    Result.Error := 'La venta pertenece a una caja cerrada: ya no se puede eliminar.'
  else if Pos('no existe', R.Body) > 0 then
    Result.Error := 'La venta no existe. Actualiza el historial.'
  else
    case R.Status of
      0:   Result.Error := 'No se pudo guardar en este equipo. Intenta de nuevo.';
      403: Result.Error := 'No tienes permiso para eliminar ventas.';
    else
      Result.Error := 'No se pudo eliminar la venta (' + IntToStr(R.Status) + ').';
    end;
end;

end.
