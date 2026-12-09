unit uTiendaService;

// Lecturas de la tienda del cliente. Usa las VISTAS secciones_tienda / productos_tienda
// (sin costos) y la tabla carteles; reutiliza los tipos de uInventarioService.
// Las lecturas pasan por THttp.Send, así que también quedan en la copia sin conexión.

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
    '/rest/v1/carteles?select=id,tipo,etiqueta,titulo,texto,imagen_url,boton_texto,destino'
    + '&activo=eq.true&order=orden.asc,id.asc', '', TSession.Token));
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
    '/rest/v1/productos_tienda?select=id,seccion_id,nombre,tipo_venta,libras_por_paquete,'
    + 'precio_cup,stock,foto_url&order=orden.asc,nombre.asc', '', TSession.Token));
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

end.
