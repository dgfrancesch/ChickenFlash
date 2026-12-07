unit uDeudasService;

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoDeudas = class
  public
    Ok: Boolean;
    Error: string;
    Json: string;      // arreglo de deudores tal como lo devuelve deudores_con_saldo
  end;

    TResultadoPago = class
  public
    Ok: Boolean;
    Error: string;
    Restante: Double;  // saldo que queda en CUP (0 = deuda saldada)
    Pendiente: Boolean; // True = quedó en la cola y se enviará sola
  end;

    TResultadoDeudor = class
  public
    Ok: Boolean;
    Error: string;
    Id: Integer;
  end;

    TDeudasService = class
  public
    // Deudores con sus deudas, productos y abonos (función deudores_con_saldo)
    [async]
    class function Cargar: TResultadoDeudas;
    // Abono o pago completo. DeudaId > 0: deuda que ya está en el servidor (pagar_deuda).
    // DeudaId <= 0: deuda hecha sin conexión; se cobra por el UUID de su venta (pagar_deuda_venta).
    // PagosJson: [{"metodo":"efectivo","moneda":"CUP","monto":500,"tasa_cup":1}, ...]
    [async]
    class function Pagar(DeudaId: Integer; const VentaId, PagosJson: string): TResultadoPago;
    [async]
    class function Crear(const Nombre, Telefono, Nota: string): TResultadoDeudor;
  end;

implementation

uses
  uSession, uSync;

  function NuevoUuid: string;
begin
  asm
    if (window.crypto && crypto.randomUUID) { Result = crypto.randomUUID(); }
    else {
      var b = new Uint8Array(16);
      crypto.getRandomValues(b);
      b[6] = (b[6] & 15) | 64;
      b[8] = (b[8] & 63) | 128;
      var h = Array.prototype.map.call(b, function (x) { return ('0' + x.toString(16)).slice(-2); }).join('');
      Result = h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
    }
  end;
end;

function AhoraIso: string;
begin
  asm
    Result = new Date().toISOString();
  end;
end;

class function TDeudasService.Cargar: TResultadoDeudas;
var
  R: TApiResponse;
begin
  Result := TResultadoDeudas.Create;
  Result.Json := '[]';
  // GET (la función es STABLE) para que uHttp pueda servirla desde su copia local sin conexión
  R := await(TApiResponse, THttp.Send('GET', '/rest/v1/rpc/deudores_con_saldo',
    '', TSession.Token));
  if not R.Ok then
  begin
    console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);   // detalle técnico
    case R.Status of
      0:   Result.Error := 'Sin conexión y sin copia guardada de las deudas.';
      401: Result.Error := 'Tu sesión venció. Vuelve a iniciar sesión.';
    else
      Result.Error := 'No se pudieron cargar las deudas.';
    end;
    Exit;
  end;
  Result.Json := R.Body;
  Result.Ok := True;
end;

class function TDeudasService.Pagar(DeudaId: Integer; const VentaId, PagosJson: string): TResultadoPago;
var
  R: TApiResponse;
  Ruta, Cab: string;
begin
  Result := TResultadoPago.Create;
  if DeudaId > 0 then
  begin
    Ruta := '/rest/v1/rpc/pagar_deuda';
    Cab := '{"p_deuda_id":' + IntToStr(DeudaId) + ',';
  end
  else
  begin
    // deuda hecha sin conexión: se cobra por el UUID de su venta
    if VentaId = '' then
    begin
      Result.Error := 'Esta deuda aún no se puede cobrar. Espera a que se envíe la venta.';
      Exit;
    end;
    Ruta := '/rest/v1/rpc/pagar_deuda_venta';
    Cab := '{"p_venta_id":"' + VentaId + '",';
  end;

  // p_op_id: el mismo abono reenviado nunca se aplica dos veces. p_hora: la hora real del cobro.
  R := await(TApiResponse, TSync.Escribir('abono', Ruta,
    Cab + '"p_pagos":' + PagosJson +
    ',"p_op_id":"' + NuevoUuid + '","p_hora":"' + AhoraIso + '"}'));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Pendiente := R.Pendiente;
    if (not R.Pendiente) and (Trim(R.Body) <> '') then
      Result.Restante := Double(TJSJSON.parse(R.Body));   // numeric devuelto tal cual: 1200.00
    Exit;
  end;

  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if Pos('no autorizado', R.Body) > 0 then
    Result.Error := 'Tu usuario no es admin, no puede cobrar deudas.'
  else if Pos('excede el saldo', R.Body) > 0 then
    Result.Error := 'El abono es mayor que el saldo de la deuda.'
  else if Pos('no está pendiente', R.Body) > 0 then
    Result.Error := 'Esa deuda ya no está pendiente. Actualiza la lista.'
  else if Pos('no existe', R.Body) > 0 then
    Result.Error := 'La deuda no existe. Actualiza la lista.'
  else
    case R.Status of
      0:   Result.Error := 'No se pudo guardar el pago en este equipo. Intenta de nuevo.';
      403: Result.Error := 'No tienes permiso para cobrar deudas.';
    else
      Result.Error := 'No se pudo registrar el pago (' + IntToStr(R.Status) + ').';
    end;
end;

class function TDeudasService.Crear(const Nombre, Telefono, Nota: string): TResultadoDeudor;
var
  R: TApiResponse;
  O: TJSObject;
begin
  Result := TResultadoDeudor.Create;
  O := TJSObject.new;
  O['p_nombre'] := Nombre;
  O['p_telefono'] := Telefono;
  O['p_nota'] := Nota;
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/crear_deudor',
    TJSJSON.stringify(O), TSession.Token));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Id := Trunc(Double(TJSJSON.parse(R.Body)));
    Exit;
  end;

  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if Pos('no autorizado', R.Body) > 0 then
    Result.Error := 'Tu usuario no es admin, no puede crear deudores.'
  else
    case R.Status of
      0:   Result.Error := 'Sin conexión. El deudor NO se creó; intenta de nuevo.';
      401: Result.Error := 'Tu sesión venció. Vuelve a iniciar sesión.';
    else
      Result.Error := 'No se pudo crear el deudor (' + IntToStr(R.Status) + ').';
    end;
end;

end.
