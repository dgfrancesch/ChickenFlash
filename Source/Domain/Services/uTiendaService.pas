unit uTiendaService;

// Lecturas de la tienda del cliente. Usa la VISTA secciones_tienda, la función
// obtener_productos_tienda (sin costos), la tabla carteles y la función mis_ordenes;
// reutiliza los tipos de uInventarioService.

interface

uses
  System.SysUtils, JS, Web, uHttp, uInventarioService;

type
  TCartel = class
  public
    Id: Integer;
    Tipo: string;              // 'promo' | 'remesas'
    Etiqueta: string;
    Titulo: string;
    Texto: string;
    ImagenUrl: string;
    BotonTexto: string;        // '' = sin botón
    Destino: string;           // ruta de la app, ej. 'remesas'
    Fondo1: string;            // colores del banner ('' = los de la app)
    Fondo2: string;
    Borde: string;
  end;

  TResultadoCarteles = class
  public
    Ok: Boolean;
    Error: string;
    Items: array of TCartel;
    Segundos: Integer;         // tiempo entre carteles (tienda_ajustes.carrusel_segundos)
    Ajustes: TJSObject;        // todas las claves de tienda_ajustes (contacto, sobre nosotros...)
  end;

  TResultadoTop = class
  public
    Ok: Boolean;
    Ids: TEnteros;             // ids de producto, del más vendido al menos
  end;

  TOrdenItem = class
  public
    Nombre: string;
    Unidad: string;            // 'lb' | 'paq' | 'u'
    Cantidad: Double;
    Precio: Double;
    Subtotal: Double;
  end;

  TOrden = class
  public
    Id: string;                // uuid de la venta o de la remesa
    Codigo: string;            // 'CF-1001' | 'REM-1001'
    Tipo: string;              // 'compra' | 'remesa'
    Moneda: string;            // 'CUP' (compras) | 'USD' (remesas)
    Estado: string;            // 'pendiente' | 'entregada' | 'cancelada'
    Fecha: string;             // ISO
    Entrega: string;           // 'domicilio' | 'recoger'
    Beneficiario: string;      // "Elena Gómez (Mamá)"
    BenNombre: string;         // "Elena Gómez" (sin parentesco, para los mensajes)
    Telefono: string;
    Municipio: string;
    Direccion: string;
    Total: Double;             // en Moneda
    Motivo: string;            // motivo de la cancelación
    Items: array of TOrdenItem;
    // solo remesas
    Modo: string;              // 'usd' | 'mn'
    MontoUsd: Double;
    Recibe: Double;            // USD o CUP según Modo
    Tasa: Double;
    Pct: Double;
  end;

  TResultadoOrdenes = class
  public
    Ok: Boolean;
    Error: string;
    DeCache: Boolean;          // True = sin conexión: última copia guardada
    CacheHora: string;
    Items: array of TOrden;
  end;

  TTiendaService = class
  public
    [async]
    class function CargarCarteles: TResultadoCarteles;
    [async]
    class function CargarSecciones: TResultadoSecciones;
    [async]
    class function CargarProductos: TResultadoProductos;
    [async]
    class function CargarTop: TResultadoTop;
        [async]
    class function CargarJabas: TResultadoJabas;
    [async]
    class function CargarOrdenes: TResultadoOrdenes;
  end;

implementation

uses
  uSession;

function TextoJS(V: JSValue): string;
begin
  if isNull(V) or isUndefined(V) then Result := '' else Result := string(V);
end;

function NumeroJS(V: JSValue): Double;
begin
  if isNull(V) or isUndefined(V) then Result := 0 else Result := Double(V);
end;

function MsgError(R: TApiResponse): string;
begin
  case R.Status of
    0:   Result := 'Sin conexión. Revisa tu internet e intenta de nuevo.';
    401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
    403: Result := 'No tienes permiso para ver esto.';
  else
    Result := 'No se pudo cargar (' + IntToStr(R.Status) + ').';
  end;
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
end;

class function TTiendaService.CargarCarteles: TResultadoCarteles;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  C: TCartel;
  i: Integer;
begin
  Result := TResultadoCarteles.Create;
  Result.Segundos := 5;

  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/carteles?select=id,tipo,etiqueta,titulo,texto,imagen_url,boton_texto,destino,'
    + 'color_fondo1,color_fondo2,color_borde&activo=eq.true&order=orden.asc,id.asc', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    C := TCartel.Create;
    C.Id := Integer(O['id']);
    C.Tipo := TextoJS(O['tipo']);
    C.Etiqueta := TextoJS(O['etiqueta']);
    C.Titulo := TextoJS(O['titulo']);
    C.Texto := TextoJS(O['texto']);
    C.ImagenUrl := TextoJS(O['imagen_url']);
    C.BotonTexto := TextoJS(O['boton_texto']);
    C.Destino := TextoJS(O['destino']);
    C.Fondo1 := TextoJS(O['color_fondo1']);
    C.Fondo2 := TextoJS(O['color_fondo2']);
    C.Borde := TextoJS(O['color_borde']);
    Result.Items[i] := C;
  end;
  Result.Ok := True;

  // ajustes de la tienda: si falla se queda en 5 s y sin textos
  Result.Ajustes := TJSObject.new;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/tienda_ajustes?select=clave,valor', '', TSession.Token));
  if R.Ok then
  begin
    Arr := TJSArray(TJSJSON.parse(R.Body));
    for i := 0 to Arr.length - 1 do
    begin
      O := TJSObject(Arr[i]);
      Result.Ajustes[TextoJS(O['clave'])] := TextoJS(O['valor']);
    end;
    if not isUndefined(Result.Ajustes['carrusel_segundos']) then
    begin
      Result.Segundos := StrToIntDef(string(Result.Ajustes['carrusel_segundos']), 5);
      if Result.Segundos < 2 then Result.Segundos := 2;
      if Result.Segundos > 30 then Result.Segundos := 30;
    end;
  end;
end;

class function TTiendaService.CargarSecciones: TResultadoSecciones;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  S: TSeccion;
  i: Integer;
begin
  Result := TResultadoSecciones.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/secciones_tienda?select=id,nombre,orden&order=orden.asc,id.asc', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    S := TSeccion.Create;
    S.Id := Integer(O['id']);
    S.Nombre := TextoJS(O['nombre']);
    S.Orden := Round(NumeroJS(O['orden']));
    S.Activa := True;
    Result.Items[i] := S;
  end;
  Result.Ok := True;
end;

class function TTiendaService.CargarProductos: TResultadoProductos;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  P: TProducto;
  i: Integer;
begin
  Result := TResultadoProductos.Create;
   R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/rpc/obtener_productos_tienda?select=id,seccion_id,nombre,tipo_venta,libras_por_paquete,'
    + 'precio_cup,stock,foto_url', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    P := TProducto.Create;
    P.Id := Integer(O['id']);
    P.SeccionId := Integer(O['seccion_id']);
    P.Nombre := TextoJS(O['nombre']);
    P.TipoVenta := TextoJS(O['tipo_venta']);
    P.LibrasPorPaquete := NumeroJS(O['libras_por_paquete']);
    P.Precio := NumeroJS(O['precio_cup']);
    P.Stock := NumeroJS(O['stock']);
    P.FotoUrl := TextoJS(O['foto_url']);
    P.Visible := True;
    Result.Items[i] := P;
  end;
  Result.Ok := True;
end;

class function TTiendaService.CargarTop: TResultadoTop;
var
  R: TApiResponse;
  Arr: TJSArray;
  i: Integer;
begin
  Result := TResultadoTop.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/top_tienda?select=producto_id&order=puesto.asc', '', TSession.Token));
  if not R.Ok then Exit;                       // sin datos: la fila "Más vendidos" no se muestra
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Ids, Arr.length);
  for i := 0 to Arr.length - 1 do
    Result.Ids[i] := Integer(TJSObject(Arr[i])['producto_id']);
  Result.Ok := True;
end;

// Jabas disponibles para la tienda (función obtener_jabas_tienda, sin vender)
class function TTiendaService.CargarJabas: TResultadoJabas;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  J: TJaba;
  i: Integer;
begin
  Result := TResultadoJabas.Create;
  R := await(TApiResponse, THttp.Send('GET', '/rest/v1/rpc/obtener_jabas_tienda', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    J := TJaba.Create;
    J.Id := Integer(O['id']);
    J.ProductoId := Integer(O['producto_id']);
    J.Peso := NumeroJS(O['peso']);
    Result.Items[i] := J;
  end;
  Result.Ok := True;
end;

// Pedidos web y remesas del cliente (función mis_ordenes), del más nuevo al más viejo.
// Va por GET para que quede la copia y se vean sin conexión.
class function TTiendaService.CargarOrdenes: TResultadoOrdenes;
var
  R: TApiResponse;
  Arr, ArrIt: TJSArray;
  O, D, X: TJSObject;
  Od: TOrden;
  It: TOrdenItem;
  i, k: Integer;
  Nom, Par: string;
begin
  Result := TResultadoOrdenes.Create;
  R := await(TApiResponse, THttp.Send('GET', '/rest/v1/rpc/mis_ordenes', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := MsgError(R);
    Exit;
  end;
  Result.DeCache := R.DeCache;
  Result.CacheHora := R.CacheHora;

  Arr := TJSArray(TJSJSON.parse(R.Body));
  if Arr = nil then Arr := TJSArray.new;
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    Od := TOrden.Create;
    Od.Id := TextoJS(O['id']);
    Od.Codigo := TextoJS(O['codigo']);
    Od.Tipo := TextoJS(O['tipo']);
    if Od.Tipo = '' then Od.Tipo := 'compra';          // copia guardada de la versión anterior
    Od.Moneda := TextoJS(O['moneda']);
    if Od.Moneda = '' then Od.Moneda := 'CUP';
    Od.Estado := TextoJS(O['estado']);
    Od.Fecha := TextoJS(O['fecha']);
    Od.Entrega := TextoJS(O['tipo_entrega']);
    Od.Total := NumeroJS(O['total']);
    Od.Motivo := TextoJS(O['motivo']);
    Od.Modo := TextoJS(O['modo']);
    Od.MontoUsd := NumeroJS(O['monto_usd']);
    Od.Recibe := NumeroJS(O['recibe']);
    Od.Tasa := NumeroJS(O['tasa']);
    Od.Pct := NumeroJS(O['pct']);

    // copia del beneficiario guardada en el pedido o la remesa
    if not (isNull(O['destinatario']) or isUndefined(O['destinatario'])) then
    begin
      D := TJSObject(O['destinatario']);
      Nom := TextoJS(D['nombre']);
      Od.BenNombre := Nom;
      Par := TextoJS(D['parentesco']);
      if Par <> '' then Nom := Nom + ' (' + Par + ')';
      Od.Beneficiario := Nom;
      Od.Telefono := TextoJS(D['telefono']);
      Od.Municipio := TextoJS(D['municipio']);
      Od.Direccion := TextoJS(D['direccion']);
    end;

    ArrIt := TJSArray(O['items']);
    if ArrIt = nil then ArrIt := TJSArray.new;
    SetLength(Od.Items, ArrIt.length);
    for k := 0 to ArrIt.length - 1 do
    begin
      X := TJSObject(ArrIt[k]);
      It := TOrdenItem.Create;
      It.Nombre := TextoJS(X['nombre']);
      It.Unidad := TextoJS(X['unidad']);
      It.Cantidad := NumeroJS(X['cantidad']);
      It.Precio := NumeroJS(X['precio']);
      It.Subtotal := NumeroJS(X['subtotal']);
      Od.Items[k] := It;
    end;

    Result.Items[i] := Od;
  end;
  Result.Ok := True;
end;

end.
