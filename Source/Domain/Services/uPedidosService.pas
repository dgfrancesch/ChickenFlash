unit uPedidosService;

// Pedidos de la tienda (crear_pedido_web / cancelar_pedido, 06_pedidos.sql).
// Crear NO pasa por la cola offline: necesita validar el stock en el servidor.

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoPedido = class
  public
    Ok: Boolean;
    Error: string;
    Id: string;
    Codigo: string;     // CF-1001
    Total: Double;      // el que calculó el servidor
  end;

  TPedidosService = class
  public
    // Items: [{producto_id, cantidad}]. IdPedido es un uuid del cliente: reenviarlo es seguro.
    [async]
    class function Crear(const IdPedido: string; BeneficiarioId: Integer;
      const TipoEntrega: string; Items: TJSArray): TResultadoPedido;
    [async]
    class function Cancelar(const IdPedido: string): TResultadoPedido;
  end;

implementation

uses
  uSession;

function MensajeBD(const Body: string): string;
var
  O: TJSObject;
begin
  Result := '';
  try
    O := TJSObject(TJSJSON.parse(Body));
    if O.hasOwnProperty('message') then
      Result := string(O['message']);
  except
    Result := '';
  end;
end;

function ErrorPedido(R: TApiResponse): string;
var
  M: string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  M := MensajeBD(R.Body);
  if R.Status = 0 then
    Result := 'Sin conexión. Necesitas internet para enviar el pedido.'
  else if Pos('Stock insuficiente', M) > 0 then
    Result := M + '. Baja la cantidad o quítalo del pedido.'
  else if Pos('ya no está disponible', M) > 0 then
    Result := M + '. Vuelve a la tienda y elígela de nuevo.'
  else if Pos('producto no disponible', M) > 0 then
    Result := 'Un producto ya no está disponible. Revisa tu carrito.'
  else if Pos('beneficiario inválido', M) > 0 then
    Result := 'Elige un beneficiario válido.'
  else if Pos('no autorizado', M) > 0 then
    Result := 'Tu cuenta no puede hacer pedidos.'
  else if Pos('tipo de entrega no disponible', M) > 0 then
    Result := 'Ese tipo de entrega no está disponible ahora. Elige otro.'
  else
    case R.Status of
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'No tienes permiso para hacer esto.';
    else
      Result := 'No se pudo enviar el pedido (' + IntToStr(R.Status) + ').';
    end;
end;

class function TPedidosService.Crear(const IdPedido: string; BeneficiarioId: Integer;
  const TipoEntrega: string; Items: TJSArray): TResultadoPedido;
var
  Body, O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoPedido.Create;
  Body := TJSObject.new;
  Body['p_id'] := IdPedido;
  Body['p_beneficiario_id'] := BeneficiarioId;
  Body['p_tipo_entrega'] := TipoEntrega;
  Body['p_items'] := Items;

  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/crear_pedido_web',
    TJSJSON.stringify(Body), TSession.Token));
  if not R.Ok then
  begin
    Result.Error := ErrorPedido(R);
    Exit;
  end;

  O := TJSObject(TJSJSON.parse(R.Body));
  Result.Id := string(O['id']);
  Result.Codigo := string(O['codigo']);
  Result.Total := Double(O['total']);
  Result.Ok := True;
end;

class function TPedidosService.Cancelar(const IdPedido: string): TResultadoPedido;
var
  Body: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoPedido.Create;
  Body := TJSObject.new;
  Body['p_id'] := IdPedido;
  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/cancelar_pedido',
    TJSJSON.stringify(Body), TSession.Token));
  Result.Ok := R.Ok;
  if not R.Ok then
    Result.Error := ErrorPedido(R);
end;

end.
