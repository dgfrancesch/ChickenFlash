unit fMisOrdenes;

// Mis órdenes del cliente (ruta #/ordenes). HTML: fMisOrdenes.html. Estilos: tienda.css (prefijo mo-).
// Lee pedidos web y remesas con la función mis_ordenes (uTiendaService.CargarOrdenes).
// El cliente NO cancela: en una orden pendiente se le ofrece escribir al WhatsApp del mercado
// (número en data-wa de #moRoot) con el mensaje ya escrito.
// No usa componentes del diseñador: todo se toma del HTML por su id.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, uTiendaService;

type
  TForm19 = class(TWebForm)
    procedure WebFormCreate(Sender: TObject);
  private
    FOrdenes: array of TOrden;
    FFiltro: string;                    // 'all' | 'compra' | 'remesa'
    FDetId: string;                     // orden abierta en el detalle
    [async]
    procedure Cargar;
    procedure PedirCancelacion;
    procedure Pintar;
    procedure Filtrar(const F: string);
    function OrdenPorId(const Id: string): TOrden;
    procedure VerDetalle(const Id: string);
    procedure CerrarDetalle;
  end;

var
  Form19: TForm19;

implementation

uses
  uShell, uSession, uDom, uNavegacion, uPie;

{$R *.dfm}

{ ---------- utilidades ---------- }

function Por(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

procedure PonerTexto(Raiz: TJSElement; const Selector, Texto: string);
var
  El: TJSElement;
begin
  El := Raiz.querySelector(Selector);
  if El <> nil then El.textContent := Texto;
end;

procedure Aviso(const Msg: string);
begin
  asm
    var t = document.getElementById('moToast');
    if (t) {
      t.textContent = Msg; t.hidden = false;
      clearTimeout(window.CFMoToast);
      window.CFMoToast = setTimeout(function () { t.hidden = true; }, 2600);
    }
  end;
end;

function EtiquetaEstado(const E: string): string;
begin
  if E = 'pendiente' then Result := 'Pendiente'
  else if E = 'entregada' then Result := 'Entregada'
  else if E = 'cancelada' then Result := 'Cancelada'
  else Result := E;
end;

function ClaseEstado(const E: string): string;
begin
  if E = 'entregada' then Result := 'ok'
  else if E = 'cancelada' then Result := 'bad'
  else Result := 'warn';
end;

function NombreTipo(const T: string): string;
begin
  if T = 'remesa' then Result := 'Envío de remesa' else Result := 'Compra en tienda';
end;

function NombreEntrega(const E: string): string;
begin
  if E = 'recoger' then Result := 'Recoger en mercado' else Result := 'Envío a domicilio';
end;

// Total en su moneda: compras en CUP, remesas en USD
function Importe(O: TOrden): string;
begin
  if O.Moneda = 'USD' then
    Result := Numero(O.Total, 2) + ' USD'
  else
    Result := Miles(O.Total) + ' CUP';
end;

// Lo que recibe el beneficiario de una remesa
function RecibeTexto(O: TOrden): string;
begin
  if O.Modo = 'mn' then
    Result := Miles(O.Recibe) + ' CUP'
  else
    Result := Numero(O.Recibe, 2) + ' USD';
end;

// Compra: "2 lb Muslos de pollo, 1 u Aceite vegetal +2 más · Envío a domicilio"
// Remesa: "Recibe 100 USD · Entrega en USD"
function Resumen(O: TOrden): string;
var
  i: Integer;
begin
  if O.Tipo = 'remesa' then
  begin
    Result := 'Recibe ' + RecibeTexto(O);
    if O.Modo = 'mn' then
      Result := Result + ' · Entrega en MN'
    else
      Result := Result + ' · Entrega en USD';
    Exit;
  end;

  Result := '';
  for i := 0 to High(O.Items) do
  begin
    if i = 3 then
    begin
      Result := Result + ' +' + IntToStr(Length(O.Items) - 3) + ' más';
      Break;
    end;
    if i > 0 then Result := Result + ', ';
    Result := Result + Numero(O.Items[i].Cantidad, 2) + ' ' + O.Items[i].Unidad + ' ' + O.Items[i].Nombre;
  end;
  if Result <> '' then Result := Result + ' · ';
  Result := Result + NombreEntrega(O.Entrega);
end;

// "Hoy · 11:20 am" / "Ayer · 4:15 pm" / "05 Dic · 2:40 pm"
function FechaCorta(const Iso: string): string;
begin
  asm
    var d = new Date(Iso);
    if (!Iso || isNaN(d.getTime())) { Result = ''; }
    else {
      var hoy = new Date(); hoy.setHours(0, 0, 0, 0);
      var dia = new Date(d.getTime()); dia.setHours(0, 0, 0, 0);
      var dif = Math.round((hoy - dia) / 86400000);
      var h = d.getHours(), m = d.getMinutes(), ap = h >= 12 ? 'pm' : 'am';
      h = h % 12 || 12;
      var hora = h + ':' + String(m).padStart(2, '0') + ' ' + ap;
      var meses = ['Ene','Feb','Mar','Abr','May','Jun','Jul','Ago','Sep','Oct','Nov','Dic'];
      var pre = dif === 0 ? 'Hoy' : (dif === 1 ? 'Ayer'
        : String(d.getDate()).padStart(2, '0') + ' ' + meses[d.getMonth()]);
      if (dif > 300) { pre += ' ' + d.getFullYear(); }
      Result = pre + ' \u00b7 ' + hora;
    }
  end;
end;

function Fila(const Etiqueta, Valor: string): string;
begin
  Result := '<div class="mo-it"><span>' + Esc(Etiqueta) + '</span><b>' + Esc(Valor) + '</b></div>';
end;

{ ---------- eventos del HTML ---------- }

function AlClicOrdenes(Event: TJSEvent): Boolean;
var
  El, Card: TJSElement;
  F: TForm19;
  Ac: string;
begin
  Result := True;
  if not (TShell.Actual is TForm19) then Exit;
  F := TForm19(TShell.Actual);

  El := Ancestro(TJSElement(Event.target), '[data-ac]');
  if El = nil then Exit;
  Ac := string(El.getAttribute('data-ac'));

  if Ac = 'volver' then
    TNavegacion.IrARuta('tienda')
  else if Ac = 'filtro' then
    F.Filtrar(string(El.getAttribute('data-f')))
  else if Ac = 'detalle' then
  begin
    Card := Ancestro(El, '[data-id]');
    if Card <> nil then
      F.VerDetalle(string(Card.getAttribute('data-id')));
  end
  else if Ac = 'reintentar' then
    F.Cargar
  else if Ac = 'pedircancelar' then
    F.PedirCancelacion
  else if Ac = 'cerrardet' then
    F.CerrarDetalle
  else if (Ac = 'fondodet') and (El = TJSElement(Event.target)) then
    F.CerrarDetalle;
end;

{ ---------- pantalla ---------- }

procedure TForm19.WebFormCreate(Sender: TObject);
begin
  asm
    document.body.classList.add('tc-body');
    // fondo oscuro en toda la ventana (sin esto el resto de la página queda blanco)
    document.documentElement.classList.add('mo-fondo');
    document.body.classList.add('mo-fondo');
    document.body.style.overflow = '';
  end;
  TShell.Actual := Self;
  FFiltro := 'all';
  PonerPie('moPie');
  Por('moRoot').addEventListener('click', @AlClicOrdenes);
  if TNavegacion.RutaActual <> 'ordenes' then
    TNavegacion.IrARuta('ordenes', True);
  Cargar;
end;

procedure TForm19.Cargar;
var
  R: TResultadoOrdenes;
begin
  Por('moLista').innerHTML := '<div class="mo-empty">Cargando tus &oacute;rdenes...</div>';
  R := await(TResultadoOrdenes, TTiendaService.CargarOrdenes);
  if TShell.Actual <> Self then Exit;

  if not R.Ok then
  begin
    Por('moCuenta').textContent := '0 órdenes';
    Por('moLista').innerHTML := '<div class="mo-empty">' + Esc(R.Error)
      + '<br><button class="mo-det-btn" type="button" data-ac="reintentar" style="margin-top:12px">Reintentar</button></div>';
    Exit;
  end;

  FOrdenes := R.Items;
  if R.DeCache then
    Por('moCache').textContent := 'Sin conexión · órdenes guardadas a las ' + R.CacheHora;
  Mostrar(Por('moCache'), R.DeCache);
  Pintar;
end;

procedure TForm19.Pintar;
var
  i, N: Integer;
  O: TOrden;
  Card, El: TJSElement;
begin
  Por('moLista').innerHTML := '';
  N := 0;
  for i := 0 to High(FOrdenes) do
  begin
    O := FOrdenes[i];
    if (FFiltro <> 'all') and (O.Tipo <> FFiltro) then Continue;

    Card := Clonar('tplOrdenT');
    Card.setAttribute('data-id', O.Id);
    PonerTexto(Card, '.mo-cod', '#' + O.Codigo);

    El := Card.querySelector('.mo-tipo');
    if O.Tipo = 'remesa' then
    begin
      El.textContent := 'Remesa';
      El.classList.add('rem');
    end
    else
      El.textContent := 'Compra';

    El := Card.querySelector('.mo-st');
    El.textContent := EtiquetaEstado(O.Estado);
    El.classList.add(ClaseEstado(O.Estado));

    PonerTexto(Card, '.mo-benef', O.Beneficiario);
    PonerTexto(Card, '.mo-detalle', Resumen(O));
    PonerTexto(Card, '.mo-fecha', FechaCorta(O.Fecha));
    PonerTexto(Card, '.mo-tot', Importe(O));
    Por('moLista').appendChild(Card);
    Inc(N);
  end;

  if N = 1 then
    Por('moCuenta').textContent := '1 orden'
  else
    Por('moCuenta').textContent := IntToStr(N) + ' órdenes';

  if N = 0 then
  begin
    if FFiltro = 'remesa' then
      Por('moLista').innerHTML := '<div class="mo-empty">A&uacute;n no has enviado remesas.</div>'
    else if Length(FOrdenes) = 0 then
      Por('moLista').innerHTML := '<div class="mo-empty">A&uacute;n no tienes &oacute;rdenes. '
        + 'Cuando hagas un pedido aparecer&aacute; aqu&iacute;.'
        + '<br><button class="mo-det-btn" type="button" data-ac="volver" style="margin-top:12px">Ir a la tienda</button></div>'
    else
      Por('moLista').innerHTML := '<div class="mo-empty">No tienes &oacute;rdenes en esta categor&iacute;a.</div>';
  end;
end;

procedure TForm19.Filtrar(const F: string);
var
  Lista: TJSNodeList;
  k: Integer;
  B: TJSElement;
begin
  FFiltro := F;
  Lista := document.querySelectorAll('#moChips [data-f]');
  for k := 0 to Lista.length - 1 do
  begin
    B := TJSElement(Lista.item(k));
    PonerClase(B, 'on', string(B.getAttribute('data-f')) = F);
  end;
  Pintar;
end;

function TForm19.OrdenPorId(const Id: string): TOrden;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to High(FOrdenes) do
    if FOrdenes[i].Id = Id then
    begin
      Result := FOrdenes[i];
      Exit;
    end;
end;

procedure TForm19.VerDetalle(const Id: string);
var
  O: TOrden;
  Html, Entrega: string;
  i: Integer;
begin
  O := OrdenPorId(Id);
  if O = nil then Exit;
  FDetId := O.Id;

  Por('moDetTitulo').textContent := 'Orden #' + O.Codigo;
  Por('moDetTipo').textContent := NombreTipo(O.Tipo);
  Por('moDetEstado').textContent := EtiquetaEstado(O.Estado);
  Por('moDetFecha').textContent := FechaCorta(O.Fecha);
  Por('moDetBenef').textContent := O.Beneficiario;
  Por('moDetTel').textContent := O.Telefono;
  Mostrar(Por('moDetTelFila'), O.Telefono <> '');

  if O.Tipo = 'remesa' then
    Entrega := 'Entrega a domicilio'
  else
    Entrega := NombreEntrega(O.Entrega);
  if (O.Entrega = 'domicilio') and (O.Direccion <> '') then
  begin
    Entrega := Entrega + ': ' + O.Direccion;
    if O.Municipio <> '' then Entrega := Entrega + ', ' + O.Municipio;
  end;
  Por('moDetEntrega').textContent := Entrega;

  Html := '';
  if O.Tipo = 'remesa' then
  begin
    Html := Fila('Monto enviado', Numero(O.MontoUsd, 2) + ' USD');
    if O.Modo = 'mn' then
      Html := Html + Fila('Tasa aplicada', '1 USD = ' + Miles(O.Tasa) + ' CUP')
    else
      Html := Html + Fila('Tarifa', Numero(100 + O.Pct, 2) + ' por 100 (+' + Numero(O.Pct, 2) + '%)');
    Html := Html + Fila('Beneficiario recibe', RecibeTexto(O));
  end
  else
    for i := 0 to High(O.Items) do
      Html := Html + '<div class="mo-it"><span>' + Numero(O.Items[i].Cantidad, 2) + ' '
        + Esc(O.Items[i].Unidad) + ' ' + Esc(O.Items[i].Nombre) + '</span><b>'
        + Miles(O.Items[i].Subtotal) + ' CUP</b></div>';
  Por('moDetItems').innerHTML := Html;
  Por('moDetTotal').textContent := Importe(O);

  Mostrar(Por('moPedirCancelar'), O.Estado = 'pendiente');
  Mostrar(Por('moNotaCancelar'), O.Estado = 'pendiente');
  Por('moDet').removeAttribute('hidden');
  asm
    document.body.style.overflow = 'hidden';
  end;
end;

// Abre WhatsApp con la orden ya escrita para que el mercado la cancele
procedure TForm19.PedirCancelacion;
var
  O: TOrden;
  Tel, T, Que: string;
begin
  O := OrdenPorId(FDetId);
  if O = nil then Exit;
  if O.Tipo = 'remesa' then Que := 'mi remesa' else Que := 'mi pedido';
  Tel := string(Por('moRoot').getAttribute('data-wa'));
  T := 'Hola, quiero cancelar ' + Que + ' *' + O.Codigo + '*.' + #10#10
    + 'Cliente: ' + TSession.UserName + #10
    + 'Beneficiario: ' + O.BenNombre + #10
    + 'Fecha: ' + FechaCorta(O.Fecha) + #10
    + 'Total: ' + Importe(O);
  asm
    Tel = String(Tel).replace(/\D/g, '');
    window.open('https://wa.me/' + Tel + '?text=' + encodeURIComponent(T), '_blank', 'noopener');
  end;
end;

procedure TForm19.CerrarDetalle;
begin
  FDetId := '';
  Por('moDet').setAttribute('hidden', '');
  asm
    document.body.style.overflow = '';
  end;
end;

end.
