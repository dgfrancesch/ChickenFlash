unit uAdminPedidosService;

// Pedidos web y remesas pendientes (vista del admin). SQL: 09_admin_pedidos.sql
//  - Cargar: POST. Cada lectura buena se guarda en la copia local (uOffline); sin conexion se muestra
//    la ultima copia, ajustada con lo pendiente (cobrados, cancelados, completados sin enviar).
//    Conteo: POST sin copia (si no hay red, el punto se queda como estaba).
//  - Entregar (cobrar un pedido): pasa por la cola ordenada (uSync) igual que un abono,
//    porque entregar_pedido es seguro de reenviar y cuenta en la caja.
//  - Cancelar pedido/remesa y completar remesa: tambien pasan por la cola (uSync). Sin conexion
//    quedan pendientes y se envian solas, en orden (el retiro de caja de una remesa va antes).

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoAdmin = class
  public
    Ok: Boolean;
    Error: string;
    Json: string;        // lista de pendientes tal como la devuelve admin_pendientes
    Total: Integer;      // pedidos + remesas pendientes (Conteo)
    Pendiente: Boolean;  // True = el cobro quedo en la cola y se envia solo
  end;

  TAdminService = class
  public
    [async]
    class function Cargar: TResultadoAdmin;
    [async]
    class function Conteo: TResultadoAdmin;
    // PagosJson: [{"metodo":"efectivo","moneda":"CUP","monto":500,"tasa_cup":1}, ...] (ya sin el vuelto)
    [async]
    class function Entregar(const IdPedido, PagosJson: string): TResultadoAdmin;
    // Que: 'cancelar_pedido' | 'cancelar_remesa'
    [async]
    class function Accion(const Que, Id, Motivo: string): TResultadoAdmin;
    // Completa una remesa. RetiroCup > 0 (solo remesas en moneda nacional): antes registra el
    // retiro en la caja abierta. El op_id del retiro es el id de la remesa: reintentar no lo duplica.
    [async]
    class function CompletarRemesa(const Id, Codigo: string; RetiroCup: Double): TResultadoAdmin;
  end;

implementation

uses
  uSession, uSync, uCajaService, uOffline;

function AhoraIso: string;
begin
  asm
    Result = new Date().toISOString();
  end;
end;

// Cuantas operaciones de pedidos/remesas siguen en la cola sin enviar
function PedPendientes(Items: TJSArray): Integer;
begin
  asm
    var n = 0;
    (Items || []).forEach(function (x) {
      if (x.estado === 'pendiente' && x.info && x.info.kind === 'ped') { n++; }
    });
    Result = n;
  end;
end;

function MensajeDe(R: TApiResponse; const Defecto: string): string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if Pos('no autorizado', R.Body) > 0 then
    Result := 'Tu usuario no es admin.'
  else if Pos('no está pendiente', R.Body) > 0 then
    Result := 'Ya no está pendiente. Actualiza la lista.'
  else if Pos('solo se cancelan', R.Body) > 0 then
    Result := 'Ya no está pendiente. Actualiza la lista.'
  else if Pos('no existe', R.Body) > 0 then
    Result := 'No existe. Actualiza la lista.'
  else if Pos('no cubre el total', R.Body) > 0 then
    Result := 'El pago no cubre el total del pedido.'
  else
    case R.Status of
      0:   Result := 'Sin conexión. Necesitas internet para esto.';
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'No tienes permiso para hacer esto.';
    else
      Result := Defecto + ' (' + IntToStr(R.Status) + ').';
    end;
end;

class function TAdminService.Cargar: TResultadoAdmin;
const
  RUTA = '/rest/v1/rpc/admin_pendientes';
var
  R: TApiResponse;
  Res, Rec: TJSObject;
  P: TJSPromise;
begin
  Result := TResultadoAdmin.Create;
  Result.Json := '[]';
  R := await(TApiResponse, THttp.Send('POST', RUTA, '{}', TSession.Token));
  if R.Ok then
    P := TOffline.GuardarCopia(RUTA, R.Body)               // lectura buena: se guarda la copia
  else if R.Status = 0 then
  begin
    Res := await(TJSObject, TOffline.LeerCopia(RUTA));     // sin conexion: la ultima copia
    if not isNull(Res['v']) then
    begin
      Rec := TJSObject(Res['v']);
      R.Body := string(Rec['v']);
      R.Status := 200;
      R.Ok := True;
    end;
  end;
  if R.Ok then
  begin
    // a lo guardado se le aplica lo que todavia no se ha enviado
    Res := await(TJSObject, TOffline.Aplicar(RUTA, R.Body));
    if not isNull(Res['v']) then
      R.Body := string(Res['v']);
  end;
  if not R.Ok then
  begin
    Result.Error := MensajeDe(R, 'No se pudieron cargar los pedidos');
    Exit;
  end;
  Result.Json := R.Body;
  Result.Ok := True;
end;

class function TAdminService.Conteo: TResultadoAdmin;
var
  R: TApiResponse;
  O, Res: TJSObject;
  L: TResultadoAdmin;
  Arr: TJSArray;
  Pend: Integer;
begin
  Result := TResultadoAdmin.Create;
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/admin_pendientes_conteo', '{}', TSession.Token));
  if not R.Ok then
  begin
    // sin conexion: se cuenta la ultima lista guardada, ya ajustada con lo pendiente de enviar
    L := await(TResultadoAdmin, Cargar);
    if not L.Ok then Exit;
    try
      Arr := TJSArray(TJSJSON.parse(L.Json));
      Result.Total := Arr.length;
      Result.Ok := True;
    except
      Result.Ok := False;
    end;
    Exit;
  end;
  try
    O := TJSObject(TJSJSON.parse(R.Body));
    Result.Total := Round(Double(O['pedidos'])) + Round(Double(O['remesas']));
    Result.Ok := True;
  except
    Result.Ok := False;
  end;
  if not Result.Ok then Exit;

  // con internet pero con cobros/cancelaciones aun sin enviar: el servidor todavia los cuenta
  Res := await(TJSObject, TOffline.Cola);
  if not isNull(Res['v']) then
  begin
    Pend := PedPendientes(TJSArray(Res['v']));
    Result.Total := Result.Total - Pend;
    if Result.Total < 0 then Result.Total := 0;
  end;
end;

class function TAdminService.Entregar(const IdPedido, PagosJson: string): TResultadoAdmin;
var
  R: TApiResponse;
begin
  Result := TResultadoAdmin.Create;
  R := await(TApiResponse, TSync.Escribir('pedido_cobro', '/rest/v1/rpc/entregar_pedido',
    '{"p_id":"' + IdPedido + '","p_pagos":' + PagosJson + ',"p_hora":"' + AhoraIso + '"}'));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Pendiente := R.Pendiente;
    Exit;
  end;
  if R.Status = 0 then
    Result.Error := 'No se pudo guardar el cobro en este equipo. Intenta de nuevo.'
  else
    Result.Error := MensajeDe(R, 'No se pudo cobrar el pedido');
end;

class function TAdminService.Accion(const Que, Id, Motivo: string): TResultadoAdmin;
var
  Body: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoAdmin.Create;
  Body := TJSObject.new;
  Body['p_id'] := Id;
  Body['p_motivo'] := Motivo;
  R := await(TApiResponse, TSync.Escribir('pedido_accion', '/rest/v1/rpc/' + Que, TJSJSON.stringify(Body)));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Pendiente := R.Pendiente;
    Exit;
  end;
  if R.Status = 0 then
    Result.Error := 'No se pudo guardar en este equipo. Intenta de nuevo.'
  else
    Result.Error := MensajeDe(R, 'No se pudo completar la operación');
end;

class function TAdminService.CompletarRemesa(const Id, Codigo: string; RetiroCup: Double): TResultadoAdmin;
var
  Mov, Body: TJSObject;
  RC: TResultadoCaja;
  R: TApiResponse;
begin
  Result := TResultadoAdmin.Create;

  if RetiroCup > 0 then
  begin
    Mov := TJSObject.new;
    Mov['p_op_id'] := Id;                 // idempotente: el mismo retiro reenviado no se repite
    Mov['p_caja_id'] := null;             // la caja abierta
    Mov['p_tipo'] := 'retiro';
    Mov['p_monto'] := RetiroCup;
    Mov['p_motivo'] := 'Remesa ' + Codigo;
    Mov['p_hora'] := AhoraIso;
    RC := await(TResultadoCaja, TCajaService.Ejecutar('caja_movimiento', TJSJSON.stringify(Mov)));
    if not RC.Ok then
    begin
      Result.Error := RC.Error;
      Exit;
    end;
    Result.Pendiente := RC.Pendiente;
  end;

  Body := TJSObject.new;
  Body['p_id'] := Id;
  Body['p_hora'] := AhoraIso;
  R := await(TApiResponse, TSync.Escribir('remesa_completar', '/rest/v1/rpc/completar_remesa', TJSJSON.stringify(Body)));
  Result.Ok := R.Ok;
  if R.Ok then
  begin
    Result.Pendiente := Result.Pendiente or R.Pendiente;
    Exit;
  end;
  if R.Status = 0 then
    Result.Error := 'No se pudo guardar en este equipo. Intenta de nuevo.'
  else
    Result.Error := MensajeDe(R, 'No se pudo completar la remesa');
end;

end.
