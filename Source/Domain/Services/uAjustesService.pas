unit uAjustesService;

// Ajustes compartidos de la app, en la BD.
//  - tienda_ajustes: Cargar baja todas las claves a la copia local de uAjustes; Guardar cambia una
//    (por la cola: sin conexion queda pendiente y se envia sola).
//  - carteles (banners) y faq: listar, crear, cambiar y borrar desde la pantalla de Ajustes.
// Escribir solo lo puede hacer un admin (RLS).

interface

uses
  System.SysUtils, JS, Web, uHttp;

type
  TResultadoAjuste = class
  public
    Ok: Boolean;
    Error: string;
  end;

  TCartelAdm = class
  public
    Id: Integer;
    Tipo: string;          // 'promo' | 'remesas'
    Etiqueta: string;
    Titulo: string;
    Texto: string;
    ImagenUrl: string;     // '' = sin foto
    BotonTexto: string;
    Destino: string;
    Fondo1: string;        // colores #rrggbb ('' = los de la app)
    Fondo2: string;
    Borde: string;
    Orden: Integer;
    Activo: Boolean;
  end;

  TResultadoImagen = class
  public
    Ok: Boolean;
    Error: string;
    Url: string;
  end;

  TResultadoCartelesAdm = class
  public
    Ok: Boolean;
    Error: string;
    Items: array of TCartelAdm;
  end;

  TFaqAdm = class
  public
    Id: Integer;
    Categoria: string;
    Pregunta: string;
    Respuesta: string;
    Orden: Integer;
    Activo: Boolean;
  end;

  TResultadoFaqAdm = class
  public
    Ok: Boolean;
    Error: string;
    Items: array of TFaqAdm;
  end;

  TAjustesService = class
  public
    [async]
    class function Cargar: Boolean;
    [async]
    class function Guardar(const Clave, Valor: string): TResultadoAjuste;
    // banners (tabla carteles)
    [async]
    class function CargarCarteles: TResultadoCartelesAdm;
    [async]
    class function CrearCartel(C: TCartelAdm): TResultadoAjuste;
    [async]
    class function CambiarCartel(Id: Integer; Campos: TJSObject): TResultadoAjuste;
    [async]
    class function BorrarCartel(Id: Integer): TResultadoAjuste;
        [async]
    class function SubirImagenBanner(Archivo: TJSObject): TResultadoImagen;
    // preguntas frecuentes (tabla faq)
    [async]
    class function CargarFaq: TResultadoFaqAdm;
    [async]
    class function CrearFaq(F: TFaqAdm): TResultadoAjuste;
    [async]
    class function CambiarFaq(Id: Integer; Campos: TJSObject): TResultadoAjuste;
    [async]
    class function BorrarFaq(Id: Integer): TResultadoAjuste;
  end;

implementation

uses
  uSession, uAjustes,uSync, uConfig;

function TextoJS(V: JSValue): string;
begin
  if isNull(V) or isUndefined(V) then Result := '' else Result := string(V);
end;

function EnteroJS(V: JSValue): Integer;
begin
  if isNull(V) or isUndefined(V) then Result := 0 else Result := Round(Double(V));
end;

function MsgError(R: TApiResponse): string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  if R.Ok then
    Result := 'No se pudo guardar (¿tu usuario es admin?).'
  else
    case R.Status of
      0:   Result := 'Sin conexión: el cambio no se guardó.';
      400: Result := 'Valor no válido.';
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'Solo un admin puede cambiar los ajustes.';
    else
      Result := 'No se pudo guardar (' + IntToStr(R.Status) + ').';
    end;
end;

// POST / PATCH / DELETE. PATCH y DELETE devuelven las filas tocadas: '[]' = nada (RLS o no existe).
[async]
function EscribirBD(const Metodo, Path: string; Obj: TJSObject): TResultadoAjuste;
var
  R: TApiResponse;
  Body: string;
begin
  Result := TResultadoAjuste.Create;
  if Obj <> nil then Body := TJSJSON.stringify(Obj) else Body := '';
  R := await(TApiResponse, THttp.Send(Metodo, Path, Body, TSession.Token));
  if R.Ok and ((Metodo = 'POST') or (Trim(R.Body) <> '[]')) then
  begin
    Result.Ok := True;
    Exit;
  end;
  Result.Error := MsgError(R);
end;

// Igual que EscribirBD pero por la cola ordenada (uSync): sin conexion el cambio queda pendiente
// y se envia solo. Se usa para los ajustes de tienda_ajustes (Guardar).
[async]
function EscribirCola(const Metodo, Tipo, Path: string; Obj: TJSObject): TResultadoAjuste;
var
  R: TApiResponse;
  Body: string;
begin
  Result := TResultadoAjuste.Create;
  if Obj <> nil then Body := TJSJSON.stringify(Obj) else Body := '';
  R := await(TApiResponse, TSync.EscribirM(Metodo, Tipo, Path, Body));
  if R.Ok and (R.Pendiente or (Metodo = 'POST') or (Trim(R.Body) <> '[]')) then
  begin
    Result.Ok := True;
    Exit;
  end;
  Result.Error := MsgError(R);
end;

{ ---------- tienda_ajustes ---------- }

class function TAjustesService.Cargar: Boolean;
var
  R: TApiResponse;
  Arr: TJSArray;
  O, Mapa: TJSObject;
  i: Integer;
begin
  Result := False;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/tienda_ajustes?select=clave,valor', '', TSession.Token));
  if not R.Ok then Exit;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  Mapa := TJSObject.new;
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    Mapa[string(O['clave'])] := string(O['valor']);
  end;
  TAjustes.DesdeBD(Mapa);
  Result := True;
end;

class function TAjustesService.Guardar(const Clave, Valor: string): TResultadoAjuste;
var
  Body, Mapa: TJSObject;
  Ahora: string;
begin
  asm
    Ahora = new Date().toISOString();
  end;
  Body := TJSObject.new;
  Body['valor'] := Valor;
  Body['actualizado_en'] := Ahora;
  Result := await(TResultadoAjuste, EscribirCola('PATCH', 'ajuste', '/rest/v1/tienda_ajustes?clave=eq.' + Clave, Body));
  if Result.Ok then
  begin
    Mapa := TJSObject.new;
    Mapa[Clave] := Valor;
    TAjustes.DesdeBD(Mapa);
  end;
end;

{ ---------- banners (carteles) ---------- }

class function TAjustesService.CargarCarteles: TResultadoCartelesAdm;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  C: TCartelAdm;
  i: Integer;
begin
  Result := TResultadoCartelesAdm.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/carteles?select=id,tipo,etiqueta,titulo,texto,imagen_url,boton_texto,destino,'
    + 'color_fondo1,color_fondo2,color_borde,orden,activo&order=orden.asc,id.asc', '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := 'No se pudieron cargar los banners.';
    console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    C := TCartelAdm.Create;
    C.Id := EnteroJS(O['id']);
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
    C.Orden := EnteroJS(O['orden']);
    C.Activo := Boolean(O['activo']);
    Result.Items[i] := C;
  end;
  Result.Ok := True;
end;

class function TAjustesService.CrearCartel(C: TCartelAdm): TResultadoAjuste;
var
  O: TJSObject;
begin
  O := TJSObject.new;
  O['tipo'] := C.Tipo;
  if C.Etiqueta <> '' then O['etiqueta'] := C.Etiqueta else O['etiqueta'] := null;
  O['titulo'] := C.Titulo;
  if C.Texto <> '' then O['texto'] := C.Texto else O['texto'] := null;
  if C.ImagenUrl <> '' then O['imagen_url'] := C.ImagenUrl else O['imagen_url'] := null;
  if C.BotonTexto <> '' then O['boton_texto'] := C.BotonTexto else O['boton_texto'] := null;
  if C.Destino <> '' then O['destino'] := C.Destino else O['destino'] := null;
  if C.Fondo1 <> '' then O['color_fondo1'] := C.Fondo1 else O['color_fondo1'] := null;
  if C.Fondo2 <> '' then O['color_fondo2'] := C.Fondo2 else O['color_fondo2'] := null;
  if C.Borde <> '' then O['color_borde'] := C.Borde else O['color_borde'] := null;
  O['orden'] := C.Orden;
  O['activo'] := C.Activo;
  Result := await(TResultadoAjuste, EscribirBD('POST', '/rest/v1/carteles', O));
end;

// Sube la foto (ya reducida a JPEG) a productos/banners/ y devuelve su URL pública
class function TAjustesService.SubirImagenBanner(Archivo: TJSObject): TResultadoImagen;
var
  R: TApiResponse;
  Ruta: string;
begin
  Result := TResultadoImagen.Create;
  asm
    Ruta = 'banners/' + Date.now() + '-' + Math.random().toString(36).slice(2, 8) + '.jpg';
  end;
  R := await(TApiResponse, THttp.SubirFoto(Ruta, Archivo, TSession.Token));
  if R.Ok then
  begin
    Result.Ok := True;
    Result.Url := SB_URL + '/storage/v1/object/public/productos/' + Ruta;
    Exit;
  end;
  console.log('Error subiendo foto ' + IntToStr(R.Status) + ': ' + R.Body);
  case R.Status of
    0:   Result.Error := 'Sin conexión: la foto no se subió.';
    401: Result.Error := 'Tu sesión venció. Vuelve a iniciar sesión.';
    403: Result.Error := 'Sin permiso para subir fotos (revisa la política de storage).';
  else
    Result.Error := 'No se pudo subir la foto (' + IntToStr(R.Status) + ').';
  end;
end;

class function TAjustesService.CambiarCartel(Id: Integer; Campos: TJSObject): TResultadoAjuste;
begin
  Result := await(TResultadoAjuste, EscribirBD('PATCH', '/rest/v1/carteles?id=eq.' + IntToStr(Id), Campos));
end;

class function TAjustesService.BorrarCartel(Id: Integer): TResultadoAjuste;
begin
  Result := await(TResultadoAjuste, EscribirBD('DELETE', '/rest/v1/carteles?id=eq.' + IntToStr(Id), nil));
end;

{ ---------- preguntas frecuentes (faq) ---------- }

class function TAjustesService.CargarFaq: TResultadoFaqAdm;
var
  R: TApiResponse;
  Arr: TJSArray;
  O: TJSObject;
  F: TFaqAdm;
  i: Integer;
begin
  Result := TResultadoFaqAdm.Create;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/faq?select=id,categoria,pregunta,respuesta,orden,activo&order=orden.asc,id.asc',
    '', TSession.Token));
  if not R.Ok then
  begin
    Result.Error := 'No se pudieron cargar las preguntas.';
    console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
    Exit;
  end;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  SetLength(Result.Items, Arr.length);
  for i := 0 to Arr.length - 1 do
  begin
    O := TJSObject(Arr[i]);
    F := TFaqAdm.Create;
    F.Id := EnteroJS(O['id']);
    F.Categoria := TextoJS(O['categoria']);
    F.Pregunta := TextoJS(O['pregunta']);
    F.Respuesta := TextoJS(O['respuesta']);
    F.Orden := EnteroJS(O['orden']);
    F.Activo := Boolean(O['activo']);
    Result.Items[i] := F;
  end;
  Result.Ok := True;
end;

class function TAjustesService.CrearFaq(F: TFaqAdm): TResultadoAjuste;
var
  O: TJSObject;
begin
  O := TJSObject.new;
  O['categoria'] := F.Categoria;
  O['pregunta'] := F.Pregunta;
  O['respuesta'] := F.Respuesta;
  O['orden'] := F.Orden;
  O['activo'] := F.Activo;
  Result := await(TResultadoAjuste, EscribirBD('POST', '/rest/v1/faq', O));
end;

class function TAjustesService.CambiarFaq(Id: Integer; Campos: TJSObject): TResultadoAjuste;
begin
  Result := await(TResultadoAjuste, EscribirBD('PATCH', '/rest/v1/faq?id=eq.' + IntToStr(Id), Campos));
end;

class function TAjustesService.BorrarFaq(Id: Integer): TResultadoAjuste;
begin
  Result := await(TResultadoAjuste, EscribirBD('DELETE', '/rest/v1/faq?id=eq.' + IntToStr(Id), nil));
end;

end.
