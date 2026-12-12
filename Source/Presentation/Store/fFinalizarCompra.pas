unit fFinalizarCompra;

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, uBeneficiariosService;

type
  TLineaPedido = record
    Id: Integer;
    Nombre: string;
    Unidad: string;
    Cantidad: Double;
    Precio: Double;
       Jabas: TJSArray;
  end;

  TForm17 = class(TWebForm)
    procedure WebFormCreate(Sender: TObject);
  private
    FLineas: array of TLineaPedido;
    FBens: array of TBeneficiario;
    FBenId: Integer;
    FEntrega: string;              // 'domicilio' | 'recoger'
        FDom: Boolean;                 // envío a domicilio habilitado (Ajustes)
    FRec: Boolean;                 // recoger en mercado habilitado (Ajustes)

    FIdPedido: string;             // uuid del intento actual (reenviar no duplica)
    FEnviando: Boolean;
    FWaUrl: string;
    FWaTexto: string;
     [async]
    procedure CargarAjustes;
    [async]
    procedure CargarBeneficiarios;
    [async]
    procedure Enviar;
    procedure LeerCarrito;
    procedure GuardarCarrito;
    function IndiceLinea(Id: Integer): Integer;
    function BeneficiarioActual: TBeneficiario;
    procedure PintarBeneficiarios;
    procedure PintarItems;
    procedure PintarEntrega;
    procedure PintarTotales;
    procedure Repintar;
    procedure ElegirBeneficiario(Id: Integer);
    procedure ElegirEntrega(const Tipo: string);
    procedure CambiarCantidad(Id, Signo: Integer);
    procedure QuitarLinea(Id: Integer);
    procedure Vaciar;
    procedure ArmarMensaje(const Codigo: string; Total: Double);
    procedure CerrarModal;
  public
  end;

var
  Form17: TForm17;

implementation

uses
  uShell, uSession, uDom, uNavegacion, uPedidosService, uPie, uAjustes, uAjustesService;

{$R *.dfm}

{ ---------- utilidades ---------- }

function Fc(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function R2(V: Double): Double;
begin
  Result := Round(V * 100) / 100;
end;

// Dirección del mercado y WhatsApp viven en el HTML (data-* de #finalizar)
function Dato(const Nombre: string): string;
var
  El: TJSElement;
begin
  Result := '';
  El := Fc('finalizar');
  if El <> nil then
    Result := string(El.getAttribute(Nombre));
end;

function NuevoUuid: string;
begin
  asm
    Result = (window.crypto && crypto.randomUUID) ? crypto.randomUUID() :
      'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function (c) {
        var r = Math.random() * 16 | 0;
        return (c === 'x' ? r : (r & 0x3 | 0x8)).toString(16);
      });
  end;
end;

procedure Aviso(const Texto: string);
begin
  asm
    var t = document.getElementById('fcToast');
    if (t) {
      t.textContent = Texto;
      t.removeAttribute('hidden');
      clearTimeout(window.__fcT);
      window.__fcT = setTimeout(function () { t.setAttribute('hidden', ''); }, 2600);
    }
  end;
end;

procedure CopiarTexto(const Texto: string);
begin
  asm
    var t = document.getElementById('fcToast');
    var msg = function (s) {
      if (!t) { return; }
      t.textContent = s;
      t.removeAttribute('hidden');
      clearTimeout(window.__fcT);
      window.__fcT = setTimeout(function () { t.setAttribute('hidden', ''); }, 2600);
    };
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(Texto).then(
        function () { msg('Mensaje copiado'); },
        function () { msg('No se pudo copiar'); });
    } else {
      msg('No se pudo copiar');
    }
  end;
end;

function UnidadCorta(const U: string): string;
begin
  if U = '' then Result := 'u' else Result := U;
end;

{ ---------- eventos del HTML ---------- }

function AlClicFin(Event: TJSEvent): Boolean;
var
  El: TJSElement;
  F: TForm17;
  Id: Integer;
begin
  Result := True;
  if not (TShell.Actual is TForm17) then Exit;
  F := TForm17(TShell.Actual);

  El := Ancestro(TJSElement(Event.target), '[data-pick-ben]');
  if El <> nil then
  begin
    F.ElegirBeneficiario(StrToIntDef(string(El.getAttribute('data-pick-ben')), 0));
    Exit;
  end;

  El := Ancestro(TJSElement(Event.target), '[data-op]');
  if El <> nil then
  begin
    Id := StrToIntDef(string(El.getAttribute('data-id')), 0);
    F.CambiarCantidad(Id, StrToIntDef(string(El.getAttribute('data-op')), 0));
    Exit;
  end;

  El := Ancestro(TJSElement(Event.target), '[data-del]');
  if El <> nil then
  begin
    F.QuitarLinea(StrToIntDef(string(El.getAttribute('data-del')), 0));
    Exit;
  end;

  El := Ancestro(TJSElement(Event.target), '[data-deliv]');
  if El <> nil then
  begin
    F.ElegirEntrega(string(El.getAttribute('data-deliv')));
    Exit;
  end;

  if Ancestro(TJSElement(Event.target), '#fcVaciar') <> nil then
    F.Vaciar
  else if Ancestro(TJSElement(Event.target), '#fcEnviar') <> nil then
    F.Enviar
  else if Ancestro(TJSElement(Event.target), '#fcCopiar') <> nil then
    CopiarTexto(F.FWaTexto)
  else if Ancestro(TJSElement(Event.target), '#fcCerrar') <> nil then
    F.CerrarModal;
end;

{ ---------- pantalla ---------- }

procedure TForm17.WebFormCreate(Sender: TObject);
begin
  TShell.Actual := Self;
  FEntrega := 'domicilio';
  FDom := TAjustes.EntregaDomicilio;     // copia local; luego se actualiza desde la BD
  FRec := TAjustes.EntregaRecoger;
  FBenId := 0;
  FIdPedido := '';
  FEnviando := False;
  asm
    document.body.classList.add('tc-body');   // fondo oscuro en toda la página
  end;
  Fc('fcCli').textContent := 'Chicken Flash · ' + TSession.UserName;
  Fc('finalizar').addEventListener('click', @AlClicFin);
  PonerPie('fcPie');                // id propio: 'ccPie' ya existe en la tienda y getElementById devolvería ese
  LeerCarrito;
  PintarItems;
  PintarEntrega;
  PintarTotales;
  CargarBeneficiarios;
  CargarAjustes;
end;

procedure TForm17.CargarAjustes;
var
  Ok: Boolean;
begin
  Ok := await(Boolean, TAjustesService.Cargar);
  if TShell.Actual <> Self then Exit;
  FDom := TAjustes.EntregaDomicilio;
  FRec := TAjustes.EntregaRecoger;
  PintarEntrega;
  PintarTotales;
end;

procedure TForm17.LeerCarrito;
var
  Txt: string;
  Obj, It: TJSObject;
  Items: TJSArray;
  i: Integer;
begin
  SetLength(FLineas, 0);
  asm
    Txt = sessionStorage.getItem('carrito') || '';
  end;
  if Txt = '' then Exit;
  try
    Obj := TJSObject(TJSJSON.parse(Txt));
    Items := TJSArray(Obj['items']);
    SetLength(FLineas, Items.length);
    for i := 0 to Items.length - 1 do
    begin
      It := TJSObject(Items[i]);
      FLineas[i].Id := Integer(It['id']);
      FLineas[i].Nombre := string(It['nombre']);
      FLineas[i].Unidad := string(It['unidad']);
      FLineas[i].Cantidad := Double(It['cantidad']);
      FLineas[i].Precio := Double(It['precio']);
           FLineas[i].Jabas := nil;
      if not (isNull(It['jabas']) or isUndefined(It['jabas'])) then
        FLineas[i].Jabas := TJSArray(It['jabas']);
    end;
  except
    SetLength(FLineas, 0);
  end;
end;

procedure TForm17.GuardarCarrito;
var
  Items, A: TJSArray;
  It, Obj, O: TJSObject;
  i, j: Integer;
begin
  Items := TJSArray.new;
  for i := 0 to High(FLineas) do
  begin
    It := TJSObject.new;
    It['id'] := FLineas[i].Id;
    It['nombre'] := FLineas[i].Nombre;
    It['unidad'] := FLineas[i].Unidad;
    It['cantidad'] := FLineas[i].Cantidad;
    It['precio'] := FLineas[i].Precio;
    if FLineas[i].Jabas <> nil then It['jabas'] := FLineas[i].Jabas;
    Items.push(It);
  end;
  Obj := TJSObject.new;
  Obj['items'] := Items;
  window.sessionStorage.setItem('carrito', TJSJSON.stringify(Obj));

  // mantener sincronizado el carrito de la tienda (cantidades y jabas)
  O := TJSObject.new;
  A := TJSArray.new;
  for i := 0 to High(FLineas) do
    if FLineas[i].Jabas <> nil then
    begin
      for j := 0 to FLineas[i].Jabas.length - 1 do
        A.push(FLineas[i].Jabas[j]);
    end
    else
      O[IntToStr(FLineas[i].Id)] := FLineas[i].Cantidad;
  window.localStorage.setItem('cf:tienda_cart', TJSJSON.stringify(O));
  window.localStorage.setItem('cf:tienda_jabas', TJSJSON.stringify(A));
end;

function TForm17.IndiceLinea(Id: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FLineas) do
    if FLineas[i].Id = Id then
    begin
      Result := i;
      Exit;
    end;
end;

function TForm17.BeneficiarioActual: TBeneficiario;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to High(FBens) do
    if FBens[i].Id = FBenId then
    begin
      Result := FBens[i];
      Exit;
    end;
end;

procedure TForm17.CargarBeneficiarios;
var
  R: TResultadoBeneficiarios;
  i, Previo, Guardado: Integer;
  Txt: string;
begin
  R := await(TResultadoBeneficiarios, TBeneficiariosService.Cargar);
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    Fc('fcBens').innerHTML := '<div class="fc-vacio">' + Esc(R.Error) + '</div>';
    Exit;
  end;
  FBens := R.Items;

  // selección anterior; si se agregó uno nuevo (la lista es más nueva primero) se elige ese
  asm
    Txt = sessionStorage.getItem('cf:ben') || '0';
    Previo = parseInt(sessionStorage.getItem('cf:ben_n') || '-1', 10);
  end;
  Guardado := StrToIntDef(Txt, 0);
  FBenId := 0;
  if Length(FBens) > 0 then
  begin
    if (Previo >= 0) and (Length(FBens) > Previo) then
      FBenId := FBens[0].Id
    else
    begin
      FBenId := FBens[0].Id;
      for i := 0 to High(FBens) do
        if FBens[i].Id = Guardado then FBenId := Guardado;
    end;
  end;
  Txt := IntToStr(Length(FBens));
  asm
    sessionStorage.setItem('cf:ben_n', Txt);
  end;
  Txt := IntToStr(FBenId);
  asm
    sessionStorage.setItem('cf:ben', Txt);
  end;

  PintarBeneficiarios;
  PintarEntrega;
  PintarTotales;
end;

{ ---------- pintado ---------- }

procedure TForm17.PintarBeneficiarios;
var
  i: Integer;
  B: TBeneficiario;
  Html, Nom, Det: string;
begin
  if Length(FBens) = 0 then
  begin
    Fc('fcBens').innerHTML :=
      '<div class="fc-vacio">No tienes beneficiarios. <a href="#/beneficiarios">Agrega uno</a></div>';
    Fc('fcBenHint').setAttribute('hidden', '');
    Exit;
  end;

  Html := '';
  for i := 0 to High(FBens) do
  begin
    B := FBens[i];
    Nom := Esc(B.Nombre);
    if B.Parentesco <> '' then Nom := Nom + ' (' + Esc(B.Parentesco) + ')';
    Det := Esc(B.Telefono) + ' · ' + Esc(B.Municipio) + '<br>' + Esc(B.Direccion);
    if B.Id = FBenId then
      Html := Html + '<div class="fc-ben on">'
    else
      Html := Html + '<div class="fc-ben">';
    Html := Html + '<button type="button" class="fc-bpick" data-pick-ben="' + IntToStr(B.Id) + '">'
      + '<span class="fc-radio"></span>'
      + '<span class="fc-binfo"><b>' + Nom + '</b><small>' + Det + '</small></span></button></div>';
  end;
  Fc('fcBens').innerHTML := Html;

  if Length(FBens) > 2 then
    Fc('fcBenHint').removeAttribute('hidden')
  else
    Fc('fcBenHint').setAttribute('hidden', '');
end;

procedure TForm17.PintarItems;
var
  i: Integer;
  L: TLineaPedido;
  Html, Id: string;
begin
  if Length(FLineas) = 0 then
  begin
    Fc('fcItems').innerHTML :=
      '<div class="fc-vacio">Tu carrito está vacío. <a href="#/tienda">Ir a la tienda</a></div>';
    Exit;
  end;

  Html := '';
  for i := 0 to High(FLineas) do
  begin
    L := FLineas[i];
    Id := IntToStr(L.Id);
    Html := Html
      + '<div class="fc-it"><div class="fc-ii"><b>' + Esc(L.Nombre) + '</b>'
      + '<small>' + Miles(L.Precio) + ' CUP / ' + UnidadCorta(L.Unidad) + '</small></div>'
      + '<div class="fc-ir">';
    if L.Jabas <> nil then
      Html := Html + '<div class="fc-step"><span>' + Numero(L.Cantidad, 2) + '</span></div>'
    else
      Html := Html + '<div class="fc-step">'
        + '<button type="button" data-op="-1" data-id="' + Id + '" aria-label="Restar">&minus;</button>'
        + '<span>' + Numero(L.Cantidad, 2) + '</span>'
        + '<button type="button" class="g" data-op="1" data-id="' + Id + '" aria-label="Sumar">+</button></div>';
    Html := Html
      + '<div class="fc-imp"><b>' + Miles(L.Cantidad * L.Precio) + '</b></div>'
      + '<button type="button" class="fc-del" data-del="' + Id + '" aria-label="Quitar">'
      + '<svg class="fc-i"><use href="#fc-i-trash"/></svg></button></div></div>';
  end;
  Fc('fcItems').innerHTML := Html;
end;

procedure TForm17.PintarEntrega;
var
  Botones: TJSNodeList;
  i: Integer;
  B: TJSElement;
  Ben: TBeneficiario;
  Tipo: string;
  Hab: Boolean;
begin
  // si la opción elegida se deshabilitó en Ajustes, se pasa a la otra
  if not (((FEntrega = 'domicilio') and FDom) or ((FEntrega = 'recoger') and FRec)) then
  begin
    if FDom then FEntrega := 'domicilio'
    else if FRec then FEntrega := 'recoger'
    else FEntrega := '';
    FIdPedido := '';
  end;

  Botones := Fc('fcDeliv').querySelectorAll('button');
  for i := 0 to Botones.length - 1 do
  begin
    B := TJSElement(Botones.item(i));
    Tipo := string(B.getAttribute('data-deliv'));
    Hab := ((Tipo = 'domicilio') and FDom) or ((Tipo = 'recoger') and FRec);
    if Hab then B.removeAttribute('hidden') else B.setAttribute('hidden', '');
    PonerClase(B, 'on', Tipo = FEntrega);
  end;

  if FEntrega = '' then
    Fc('fcNota').innerHTML := 'Por ahora no hay tipos de entrega disponibles. Escríbenos por WhatsApp.'
  else if FEntrega = 'domicilio' then
  begin
    Ben := BeneficiarioActual;
    if Ben <> nil then
      Fc('fcNota').innerHTML := '<b>Entrega en:</b> ' + Esc(Ben.Direccion)
    else
      Fc('fcNota').innerHTML := '<b>Entrega en:</b> la dirección del beneficiario';
  end
  else
    Fc('fcNota').innerHTML := '<b>Recoger en:</b> ' + Esc(Dato('data-mercado'));
end;

procedure TForm17.PintarTotales;
var
  i: Integer;
  Total: Double;
begin
  Total := 0;
  for i := 0 to High(FLineas) do
    Total := Total + FLineas[i].Cantidad * FLineas[i].Precio;

  if Length(FLineas) = 1 then
    Fc('fcCuenta').textContent := '1 producto'
  else
    Fc('fcCuenta').textContent := IntToStr(Length(FLineas)) + ' productos';
  Fc('fcTotal').textContent := Miles(Total) + ' CUP';

  if (Length(FLineas) = 0) or (FBenId = 0) or (FEntrega = '') or FEnviando then
    Fc('fcEnviar').setAttribute('disabled', '')
  else
    Fc('fcEnviar').removeAttribute('disabled');
end;

procedure TForm17.Repintar;
begin
  PintarItems;
  PintarTotales;
end;

{ ---------- acciones ---------- }

procedure TForm17.ElegirBeneficiario(Id: Integer);
var
  Txt: string;
begin
  FBenId := Id;
  FIdPedido := '';
  Txt := IntToStr(Id);
  asm
    sessionStorage.setItem('cf:ben', Txt);
  end;
  PintarBeneficiarios;
  PintarEntrega;
  PintarTotales;
end;

procedure TForm17.ElegirEntrega(const Tipo: string);
begin
  FEntrega := Tipo;
  FIdPedido := '';
  PintarEntrega;
end;

procedure TForm17.CambiarCantidad(Id, Signo: Integer);
var
  k: Integer;
  V, Paso: Double;
begin
  k := IndiceLinea(Id);
  if k < 0 then Exit;
  if FLineas[k].Jabas <> nil then Exit;
  if FLineas[k].Unidad = 'lb' then Paso := 0.5 else Paso := 1;
  V := R2(FLineas[k].Cantidad + Signo * Paso);
  if V <= 0 then
  begin
    QuitarLinea(Id);
    Exit;
  end;
  FLineas[k].Cantidad := V;
  FIdPedido := '';
  GuardarCarrito;
  Repintar;
end;

procedure TForm17.QuitarLinea(Id: Integer);
var
  k, j: Integer;
begin
  k := IndiceLinea(Id);
  if k < 0 then Exit;
  for j := k to High(FLineas) - 1 do
    FLineas[j] := FLineas[j + 1];
  SetLength(FLineas, Length(FLineas) - 1);
  FIdPedido := '';
  GuardarCarrito;
  Repintar;
end;

procedure TForm17.Vaciar;
begin
  SetLength(FLineas, 0);
  FIdPedido := '';
  GuardarCarrito;
  Repintar;
end;

// Texto que el cliente envía al WhatsApp del mercado
procedure TForm17.ArmarMensaje(const Codigo: string; Total: Double);
var
  B: TBeneficiario;
  T, Enc: string;
  i: Integer;
begin
  B := BeneficiarioActual;
  T := '*Pedido ' + Codigo + '*' + #10
    + 'Cliente: ' + TSession.UserName + #10;
  if B <> nil then
  begin
          T := T + 'Beneficiario: ' + B.Nombre + #10 + 'Teléfono: ' + B.Telefono + #10;
    if B.Carnet <> '' then T := T + 'Carnet: ' + B.Carnet + #10;
    T := T + 'Municipio: ' + B.Municipio + #10;
  end;
  if FEntrega = 'domicilio' then
  begin
    T := T + 'Entrega: Envío a domicilio' + #10;
    if B <> nil then T := T + 'Dirección: ' + B.Direccion + #10;
  end
  else
    T := T + 'Entrega: Recoger en mercado' + #10 + 'Lugar: ' + Dato('data-mercado') + #10;

  T := T + #10 + 'Productos:' + #10;
  for i := 0 to High(FLineas) do
    T := T + '- ' + Numero(FLineas[i].Cantidad, 2) + ' ' + UnidadCorta(FLineas[i].Unidad) + ' '
      + FLineas[i].Nombre + ' = ' + Miles(FLineas[i].Cantidad * FLineas[i].Precio) + ' CUP' + #10;
  T := T + #10 + '*Total: ' + Miles(Total) + ' CUP*' + #10 + 'Pago: pendiente';

  FWaTexto := T;
  asm
    Enc = encodeURIComponent(T);
  end;
  FWaUrl := 'https://wa.me/' + Dato('data-wa') + '?text=' + Enc;
end;

procedure TForm17.Enviar;
var
  R: TResultadoPedido;
  Items: TJSArray;
  It: TJSObject;
  i: Integer;
begin
    if FEnviando or (Length(FLineas) = 0) or (FBenId = 0) or (FEntrega = '') then Exit;
  FEnviando := True;
  PintarTotales;

  Items := TJSArray.new;
  for i := 0 to High(FLineas) do
  begin
    It := TJSObject.new;
    It['producto_id'] := FLineas[i].Id;
    It['cantidad'] := FLineas[i].Cantidad;
    if FLineas[i].Jabas <> nil then It['jabas'] := FLineas[i].Jabas;
    Items.push(It);
  end;
  if FIdPedido = '' then FIdPedido := NuevoUuid;

  R := await(TResultadoPedido, TPedidosService.Crear(FIdPedido, FBenId, FEntrega, Items));
  if TShell.Actual <> Self then Exit;
  FEnviando := False;

  if not R.Ok then
  begin
    PintarTotales;
    Aviso(R.Error);
    Exit;
  end;

  // pedido creado y stock reservado: se muestra el mensaje y se vacía el carrito
  ArmarMensaje(R.Codigo, R.Total);
  Fc('fcModalTit').textContent := 'Pedido ' + R.Codigo + ' listo';
  Fc('fcMsg').textContent := FWaTexto;
  Fc('fcWaLink').setAttribute('href', FWaUrl);
  Fc('fcModal').removeAttribute('hidden');

  FIdPedido := '';
  SetLength(FLineas, 0);
  GuardarCarrito;
  Repintar;
end;

procedure TForm17.CerrarModal;
begin
  Fc('fcModal').setAttribute('hidden', '');
  TNavegacion.IrARuta('tienda');
end;

end.
