unit uHistorialService;

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  THistorialService = class
  public
    // Nombres de los administradores (id, nombre)
    [async]
    class function Perfiles: TApiResponse;
    // Ventas con sus items y pagos. Filtro: 'hoy', 'ayer' u otro = todas (límite 500)
    [async]
    class function Ventas(const Filtro: string): TApiResponse;
  end;

implementation

uses
  uSession;

function RutaVentas(const Filtro: string): string;
begin
  asm
    var q = '/rest/v1/ventas?select=id,fecha,total_cup,estado,nota,usuario_id,' +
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

end.
