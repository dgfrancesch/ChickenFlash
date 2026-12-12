unit fAjustes;

// Ajustes (ruta #/ajustes). Dos pestañas:
//  - Inventario: tema y moneda predeterminada (de este equipo);
//    tasas elToque/manual y aviso de stock bajo (compartidos, en la BD).
//  - Tienda: tipos de entrega, remesas, banners (carteles) y preguntas frecuentes (faq), todo en la BD.
// Lo compartido se guarda con uAjustesService; uAjustes guarda la copia local de tienda_ajustes.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, WEBLib.WebCtrls, WEBLib.StdCtrls, Vcl.StdCtrls,
  Vcl.Controls;

type
  TForm8 = class(TWebForm)
    ajRoot: TWebHTMLDiv;
    ajceur: TWebButton;
    ajTema: TWebHTMLDiv;
    ajManual: TWebHTMLDiv;
    lblInicial: TWebHTMLDiv;
    ajStock: TWebSpinEdit;
    ajBoxToque: TWebHTMLSpan;
    ajToast: TWebHTMLDiv;
    ajmusd: TWebSpinEdit;
    ajToastTxt: TWebHTMLSpan;
    ajcusd: TWebButton;
    ajChkToque: TWebButton;
    ajmmlc: TWebSpinEdit;
    ajcmlc: TWebButton;
    ajBase: TWebHTMLDiv;
    ajmeur: TWebSpinEdit;
    procedure WebFormCreate(Sender: TObject);
  end;

var
  Form8: TForm8;

implementation

{$R *.dfm}

uses
  uShell, uNavegacion, uAjustes, uTasas, uAjustesService, uDom;

const
  I_UP     = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M18 15l-6-6-6 6"/></svg>';
  I_DOWN   = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M6 9l6 6 6-6"/></svg>';
  I_EYE    = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M1 12s4-8 11-8 11 8 11 8-4 8-11 8-11-8-11-8z"/><circle cx="12" cy="12" r="3"/></svg>';
  I_EYEOFF = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M17.9 17.9A10.1 10.1 0 0112 20C5 20 1 12 1 12a18.4 18.4 0 015.1-5.9M9.9 4.2A9.1 9.1 0 0112 4c7 0 11 8 11 8a18.5 18.5 0 01-2.2 3.2M1 1l22 22"/></svg>';
  I_EDIT   = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M12 20h9M16.5 3.5a2.1 2.1 0 013 3L7 19l-4 1 1-4z"/></svg>';
  I_TRASH  = '<svg class="aj-i" viewBox="0 0 24 24"><path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/></svg>';

var
  GTimer: NativeInt;
  GBan: array of TCartelAdm;
  GFaq: array of TFaqAdm;
  GFaqEdit: Integer;              // 0 = pregunta nueva

{ ---------- utilidades ---------- }

function El(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function Cerca(E: TJSElement; const Selector: string): TJSElement;
begin
  asm
    Result = E.closest(Selector);
  end;
end;

function EsChange(Event: TJSEvent): Boolean;
begin
  asm
    Result = (Event.type === 'change');
  end;
end;

function LeerNumero(const Id: string): Double;
begin
  asm
    var e = document.getElementById(Id);
    var n = e ? parseFloat(String(e.value).replace(',', '.')) : NaN;
    Result = isNaN(n) ? 0 : n;
  end;
end;

function Valor(const Id: string): string;
begin
  asm
    var e = document.getElementById(Id);
    Result = e ? String(e.value) : '';
  end;
end;

procedure PonerTexto(const Id, S: string);
begin
  asm
    var e = document.getElementById(Id);
    if (e) e.value = S;
  end;
end;

function Vacio(const Id: string): Boolean;
begin
  Result := Trim(Valor(Id)) = '';
end;

function Texto(V: Double): string;
begin
  asm
    Result = String(V);
  end;
end;

function BoolTxt(V: Boolean): string;
begin
  if V then Result := 'true' else Result := 'false';
end;

function Confirmar(const Msg: string): Boolean;
begin
  asm
    Result = window.confirm(Msg);
  end;
end;

procedure PonerValor(const Id: string; V: Double);
begin
  asm
    var e = document.getElementById(Id);
    if (e && document.activeElement !== e) e.value = (V > 0) ? V : '';
  end;
end;

procedure PonerDeshabilitado(const Id: string; Valor: Boolean);
begin
  asm
    var e = document.getElementById(Id);
    if (e) e.disabled = Valor;
  end;
end;

procedure PonerCheck(const Id: string; Activo: Boolean);
begin
  asm
    var e = document.getElementById(Id);
    if (e) { e.classList.toggle('on', Activo); e.setAttribute('aria-checked', Activo ? 'true' : 'false'); }
  end;
end;

procedure Ver(const Id: string; Visible: Boolean);
begin
  asm
    var e = document.getElementById(Id);
    if (e) e.hidden = !Visible;
  end;
end;

procedure MarcarSeg(const ContId, Valor: string);
begin
  asm
    var c = document.getElementById(ContId);
    if (c) c.querySelectorAll('button').forEach(function (b) {
      b.classList.toggle('on', b.getAttribute('data-v') === Valor);
    });
  end;
end;

function IdDe(B: TJSElement): Integer;
var
  C: TJSElement;
begin
  Result := 0;
  C := Cerca(B, '[data-id]');
  if C <> nil then
    Result := StrToIntDef(string(C.getAttribute('data-id')), 0);
end;

procedure Aviso(const Msg: string);
begin
  if El('ajToastTxt') = nil then Exit;          // ya saliste de Ajustes
  El('ajToastTxt').innerHTML := Msg;
  El('ajToast').removeAttribute('hidden');
  window.clearTimeout(GTimer);
  GTimer := window.setTimeout(
    procedure
    begin
      if El('ajToast') <> nil then
        El('ajToast').setAttribute('hidden', '');
    end, 2200);
end;

{ ---------- pintado de ajustes ---------- }

procedure PonerSwitch(const Sw, St: string; Activo: Boolean);
begin
  PonerCheck(Sw, Activo);
  asm
    var s = document.getElementById(St);
    if (s) {
      s.textContent = Activo ? 'Habilitada en tienda' : 'Deshabilitada';
      s.classList.toggle('on', Activo);
      s.classList.toggle('off', !Activo);
    }
  end;
end;

procedure PintarPct(Pct: Double);
begin
  El('ajPctVista').textContent := 'Equivale a ' + Texto(100 + Pct) + ' por cada 100 USD';
end;

procedure RefrescarMoneda(const Mon: string);
var
  Act: Boolean;
begin
  Act := TAjustes.MonedaActiva(Mon);
  PonerCheck('ajc-' + Mon, Act);
  PonerValor('ajm-' + Mon, TAjustes.TasaManual(Mon));
  PonerDeshabilitado('ajm-' + Mon, not Act);
end;

procedure Refrescar;
var
  Pct: Double;
  S: string;
begin
  if El('ajRoot') = nil then Exit;

  // inventario
  MarcarSeg('ajTema', TAjustes.Tema);
  MarcarSeg('ajBase', TAjustes.MonedaBase);
  PonerCheck('ajBoxToque', TAjustes.UsarToque);
  PonerCheck('ajChkToque', TAjustes.UsarToque);
  Ver('ajManual', not TAjustes.UsarToque);
  RefrescarMoneda('usd');
  RefrescarMoneda('eur');
  RefrescarMoneda('mlc');
  PonerValor('ajStock', TAjustes.LimiteStock);

  // tienda
  PonerSwitch('ajSwDom', 'ajStDom', TAjustes.EntregaDomicilio);
  PonerSwitch('ajSwRec', 'ajStRec', TAjustes.EntregaRecoger);
  PonerSwitch('ajSwUsd', 'ajStUsd', TAjustes.RemesaUsd);
  PonerSwitch('ajSwMn', 'ajStMn', TAjustes.RemesaMn);
  Ver('ajWarnEnt', (not TAjustes.EntregaDomicilio) and (not TAjustes.EntregaRecoger));
  Ver('ajWarnRem', (not TAjustes.RemesaUsd) and (not TAjustes.RemesaMn));

  Pct := TAjustes.RemesaPct;
  S := Texto(Pct);
  asm
    var e = document.getElementById('ajPct');
    if (e && document.activeElement !== e) e.value = S;
  end;
  El('ajUsdSub').textContent := 'Efectivo directo en dólares (' + Texto(100 + Pct) + ' por 100)';
  PintarPct(Pct);
end;

procedure Pestana(const V: string);
begin
  MarcarSeg('ajTabs', V);
  Ver('ajInv', V = 'inv');
  Ver('ajTienda', V = 'tienda');
end;

{ ---------- pintado de banners y preguntas ---------- }

procedure PintarBanners;
var
  i: Integer;
  C: TCartelAdm;
  H, Dis: string;
begin
  if El('ajBanList') = nil then Exit;
  if Length(GBan) = 0 then
  begin
    El('ajBanList').innerHTML := '<div class="aj-vacio">No hay banners. Toca "Adicionar" para crear uno.</div>';
    Ver('ajBanHint', False);
    Exit;
  end;

  H := '';
  for i := 0 to High(GBan) do
  begin
    C := GBan[i];
    if C.Activo then
      H := H + '<article class="aj-card" data-id="' + IntToStr(C.Id) + '">'
    else
      H := H + '<article class="aj-card off" data-id="' + IntToStr(C.Id) + '">';
    H := H + '<div class="aj-badges"><span class="aj-pill ord">#' + IntToStr(i + 1) + '</span>';
    if C.Etiqueta <> '' then H := H + '<span class="aj-pill">' + Esc(C.Etiqueta) + '</span>';
    if C.Activo then
      H := H + '<span class="aj-pill vis">Visible</span>'
    else
      H := H + '<span class="aj-pill hid">Oculto</span>';
    H := H + '</div><b>' + Esc(C.Titulo) + '</b>';
    if C.Texto <> '' then H := H + '<small>' + Esc(C.Texto) + '</small>';

    H := H + '<div class="aj-acts">';
    if i = 0 then Dis := ' disabled' else Dis := '';
    H := H + '<button type="button" class="aj-act mv" data-aj="banmov" data-v="-1"' + Dis
      + ' aria-label="Subir banner">' + I_UP + '</button>';
    if i = High(GBan) then Dis := ' disabled' else Dis := '';
    H := H + '<button type="button" class="aj-act mv" data-aj="banmov" data-v="1"' + Dis
      + ' aria-label="Bajar banner">' + I_DOWN + '</button>';
    if C.Activo then
      H := H + '<button type="button" class="aj-act" data-aj="banvis">' + I_EYEOFF + 'Ocultar</button>'
    else
      H := H + '<button type="button" class="aj-act" data-aj="banvis">' + I_EYE + 'Mostrar</button>';
    H := H + '<button type="button" class="aj-act del" data-aj="bandel" aria-label="Eliminar banner">'
      + I_TRASH + '</button></div></article>';
  end;
  El('ajBanList').innerHTML := H;
  Ver('ajBanHint', Length(GBan) > 3);
end;

procedure PintarFaqs;
var
  i: Integer;
  F: TFaqAdm;
  H: string;
begin
  if El('ajFaqList') = nil then Exit;
  if Length(GFaq) = 0 then
  begin
    El('ajFaqList').innerHTML := '<div class="aj-vacio">No hay preguntas. Toca "Adicionar" para crear una.</div>';
    Ver('ajFaqHint', False);
    Exit;
  end;

  H := '';
  for i := 0 to High(GFaq) do
  begin
    F := GFaq[i];
    if F.Activo then
      H := H + '<article class="aj-card" data-id="' + IntToStr(F.Id) + '">'
    else
      H := H + '<article class="aj-card off" data-id="' + IntToStr(F.Id) + '">';
    H := H + '<div class="aj-badges">';
    if F.Categoria <> '' then H := H + '<span class="aj-pill">' + Esc(F.Categoria) + '</span>';
    if F.Activo then
      H := H + '<span class="aj-pill vis">Visible</span>'
    else
      H := H + '<span class="aj-pill hid">Oculto</span>';
    H := H + '</div><b>' + Esc(F.Pregunta) + '</b><small>' + Esc(F.Respuesta) + '</small>'
      + '<div class="aj-acts">';
    if F.Activo then
      H := H + '<button type="button" class="aj-act" data-aj="faqvis">' + I_EYEOFF + 'Ocultar</button>'
    else
      H := H + '<button type="button" class="aj-act" data-aj="faqvis">' + I_EYE + 'Mostrar</button>';
    H := H + '<button type="button" class="aj-act" data-aj="faqedit">' + I_EDIT + 'Editar</button>'
      + '<button type="button" class="aj-act del" data-aj="faqdel" aria-label="Eliminar pregunta">'
      + I_TRASH + '</button></div></article>';
  end;
  El('ajFaqList').innerHTML := H;
  Ver('ajFaqHint', Length(GFaq) > 3);
end;

function IndiceBan(Id: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  for k := 0 to High(GBan) do
    if GBan[k].Id = Id then Exit(k);
end;

function IndiceFaq(Id: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  for k := 0 to High(GFaq) do
    if GFaq[k].Id = Id then Exit(k);
end;

procedure CerrarModales;
begin
  Ver('ajBanModal', False);
  Ver('ajFaqModal', False);
end;

{ ---------- guardar ajustes en la BD ---------- }

// Le dice a la cola offline qué ajuste es esta escritura (si pasa a la cola, la lectura de
// tienda_ajustes lo muestra aplicado mientras no se envíe)
procedure InfoAjuste(const Clave, Val: string);
begin
  asm
    window.CFOpInfo = { t: Date.now(), kind: 'ajuste', cola: 'ajuste', clave: Clave, valor: Val };
  end;
end;

procedure LimpiarInfo;
begin
  asm
    window.CFOpInfo = null;
  end;
end;

[async]
procedure Guardar(const Clave, Valor, MsgOk: string);
var
  R: TResultadoAjuste;
begin
  InfoAjuste(Clave, Valor);
  try
    R := await(TResultadoAjuste, TAjustesService.Guardar(Clave, Valor));
  finally
    LimpiarInfo;
  end;
  Refrescar;
  if R.Ok then
  begin
    if MsgOk <> '' then Aviso(MsgOk);
  end
  else
    Aviso(R.Error);
end;

// Pasa a manual: si no hay tasa definida, parte de la última real de elToque
[async]
procedure CambiarToque(Nuevo: Boolean);
var
  G: TTasasCup;
  R: TResultadoAjuste;
begin
  if not Nuevo then
  begin
    G := TTasas.Guardada;
    if TAjustes.TasaManual('usd') <= 0 then
    begin
      InfoAjuste('tasa_usd_manual', Texto(G.Usd));
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_usd_manual', Texto(G.Usd)));
      LimpiarInfo;
    end;
    if TAjustes.TasaManual('eur') <= 0 then
    begin
      InfoAjuste('tasa_eur_manual', Texto(G.Eur));
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_eur_manual', Texto(G.Eur)));
      LimpiarInfo;
    end;
    if TAjustes.TasaManual('mlc') <= 0 then
    begin
      InfoAjuste('tasa_mlc_manual', Texto(G.Mlc));
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_mlc_manual', Texto(G.Mlc)));
      LimpiarInfo;
    end;
    Guardar('tasa_modo', 'manual', 'Modo de tasas manual');
  end
  else
    Guardar('tasa_modo', 'toque', 'Usando tasas de elToque');
end;

[async]
procedure CargarDeBD;
var
  Ok: Boolean;
begin
  Ok := await(Boolean, TAjustesService.Cargar);
  Refrescar;
  if not Ok then
    Aviso('Sin conexión: mostrando los últimos ajustes guardados');
end;

{ ---------- banners ---------- }

[async]
procedure CargarBanners;
var
  R: TResultadoCartelesAdm;
begin
  R := await(TResultadoCartelesAdm, TAjustesService.CargarCarteles);
  if El('ajBanList') = nil then Exit;
  if not R.Ok then
  begin
    El('ajBanList').innerHTML := '<div class="aj-vacio">' + Esc(R.Error) + '</div>';
    Exit;
  end;
  GBan := R.Items;
  PintarBanners;
end;

// Cambia de lugar con el vecino y renumera el orden (1, 2, 3...)
[async]
procedure MoverBanner(Id, Dir: Integer);
var
  i, j, k: Integer;
  T: TCartelAdm;
  O: TJSObject;
  R: TResultadoAjuste;
  Fallo: string;
begin
  i := IndiceBan(Id);
  j := i + Dir;
  if (i < 0) or (j < 0) or (j > High(GBan)) then Exit;
  T := GBan[i];
  GBan[i] := GBan[j];
  GBan[j] := T;
  PintarBanners;

  Fallo := '';
  for k := 0 to High(GBan) do
    if GBan[k].Orden <> k + 1 then
    begin
      O := TJSObject.new;
      O['orden'] := k + 1;
      R := await(TResultadoAjuste, TAjustesService.CambiarCartel(GBan[k].Id, O));
      if R.Ok then GBan[k].Orden := k + 1 else Fallo := R.Error;
    end;
  if Fallo = '' then
    Aviso('Orden de banners actualizado')
  else
  begin
    Aviso(Fallo);
    CargarBanners;
  end;
end;

[async]
procedure AlternarBanner(Id: Integer);
var
  i: Integer;
  O: TJSObject;
  R: TResultadoAjuste;
begin
  i := IndiceBan(Id);
  if i < 0 then Exit;
  O := TJSObject.new;
  O['activo'] := not GBan[i].Activo;
  R := await(TResultadoAjuste, TAjustesService.CambiarCartel(Id, O));
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  GBan[i].Activo := not GBan[i].Activo;
  PintarBanners;
  if GBan[i].Activo then Aviso('Banner visible en la tienda') else Aviso('Banner oculto');
end;

[async]
procedure BorrarBanner(Id: Integer);
var
  R: TResultadoAjuste;
begin
  if not Confirmar('¿Eliminar este banner?') then Exit;
  R := await(TResultadoAjuste, TAjustesService.BorrarCartel(Id));
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  Aviso('Banner eliminado');
  CargarBanners;
end;

procedure AbrirBanner;
begin
  PonerTexto('ajBanTag', 'Promo');
  PonerTexto('ajBanTit', '');
  PonerTexto('ajBanSub', '');
  Ver('ajBanModal', True);
end;

[async]
procedure GuardarBanner;
var
  C: TCartelAdm;
  R: TResultadoAjuste;
  k, Max: Integer;
begin
  C := TCartelAdm.Create;
  C.Etiqueta := Valor('ajBanTag');
  C.Titulo := Trim(Valor('ajBanTit'));
  C.Texto := Trim(Valor('ajBanSub'));
  if C.Titulo = '' then
  begin
    Aviso('Escribe el título del banner');
    Exit;
  end;
  // el de remesas usa el cartel NexoFamiliar y lleva a la pantalla de remesas
  if C.Etiqueta = 'Remesas' then
  begin
    C.Tipo := 'remesas';
    C.BotonTexto := 'Enviar remesa →';
    C.Destino := '#/remesas';
  end
  else
    C.Tipo := 'promo';
  Max := 0;
  for k := 0 to High(GBan) do
    if GBan[k].Orden > Max then Max := GBan[k].Orden;
  C.Orden := Max + 1;
  C.Activo := True;

  R := await(TResultadoAjuste, TAjustesService.CrearCartel(C));
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  CerrarModales;
  Aviso('Banner creado');
  CargarBanners;
end;

{ ---------- preguntas frecuentes ---------- }

[async]
procedure CargarFaqs;
var
  R: TResultadoFaqAdm;
begin
  R := await(TResultadoFaqAdm, TAjustesService.CargarFaq);
  if El('ajFaqList') = nil then Exit;
  if not R.Ok then
  begin
    El('ajFaqList').innerHTML := '<div class="aj-vacio">' + Esc(R.Error) + '</div>';
    Exit;
  end;
  GFaq := R.Items;
  PintarFaqs;
end;

[async]
procedure AlternarFaq(Id: Integer);
var
  i: Integer;
  O: TJSObject;
  R: TResultadoAjuste;
begin
  i := IndiceFaq(Id);
  if i < 0 then Exit;
  O := TJSObject.new;
  O['activo'] := not GFaq[i].Activo;
  R := await(TResultadoAjuste, TAjustesService.CambiarFaq(Id, O));
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  GFaq[i].Activo := not GFaq[i].Activo;
  PintarFaqs;
  if GFaq[i].Activo then Aviso('Pregunta visible en la tienda') else Aviso('Pregunta oculta');
end;

[async]
procedure BorrarFaq(Id: Integer);
var
  R: TResultadoAjuste;
begin
  if not Confirmar('¿Eliminar esta pregunta?') then Exit;
  R := await(TResultadoAjuste, TAjustesService.BorrarFaq(Id));
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  Aviso('Pregunta eliminada');
  CargarFaqs;
end;

// Id = 0: pregunta nueva
procedure AbrirFaq(Id: Integer);
var
  i: Integer;
begin
  GFaqEdit := Id;
  i := IndiceFaq(Id);
  if i >= 0 then
  begin
    El('ajFaqModalTit').textContent := 'Editar pregunta';
    PonerTexto('ajFaqCat', GFaq[i].Categoria);
    PonerTexto('ajFaqPre', GFaq[i].Pregunta);
    PonerTexto('ajFaqRes', GFaq[i].Respuesta);
  end
  else
  begin
    GFaqEdit := 0;
    El('ajFaqModalTit').textContent := 'Adicionar pregunta';
    PonerTexto('ajFaqCat', 'Compras');
    PonerTexto('ajFaqPre', '');
    PonerTexto('ajFaqRes', '');
  end;
  Ver('ajFaqModal', True);
end;

[async]
procedure GuardarFaq;
var
  F: TFaqAdm;
  O: TJSObject;
  R: TResultadoAjuste;
  k, Max: Integer;
begin
  F := TFaqAdm.Create;
  F.Categoria := Valor('ajFaqCat');
  F.Pregunta := Trim(Valor('ajFaqPre'));
  F.Respuesta := Trim(Valor('ajFaqRes'));
  if (F.Pregunta = '') or (F.Respuesta = '') then
  begin
    Aviso('Escribe la pregunta y la respuesta');
    Exit;
  end;

  if GFaqEdit > 0 then
  begin
    O := TJSObject.new;
    O['categoria'] := F.Categoria;
    O['pregunta'] := F.Pregunta;
    O['respuesta'] := F.Respuesta;
    R := await(TResultadoAjuste, TAjustesService.CambiarFaq(GFaqEdit, O));
  end
  else
  begin
    Max := 0;
    for k := 0 to High(GFaq) do
      if GFaq[k].Orden > Max then Max := GFaq[k].Orden;
    F.Orden := Max + 1;
    F.Activo := True;
    R := await(TResultadoAjuste, TAjustesService.CrearFaq(F));
  end;
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  CerrarModales;
  if GFaqEdit > 0 then Aviso('Pregunta actualizada') else Aviso('Pregunta creada');
  GFaqEdit := 0;
  CargarFaqs;
end;

// Cuando la cola envía algo (o vuelve la conexión) se relee todo: lo pendiente ya quedó en el servidor
function AlSync(Event: TJSEvent): Boolean;
begin
  Result := True;
  if El('ajRoot') = nil then
  begin
    window.removeEventListener('cf-sync', @AlSync);
    Exit;
  end;
  CargarDeBD;
  CargarBanners;
  CargarFaqs;
end;

{ ---------- eventos ---------- }

function AlClic(Event: TJSEvent): Boolean;
var
  B: TJSElement;
  Acc, Val: string;
  V: Double;
begin
  Result := True;
  B := Cerca(TJSElement(Event.target), '[data-aj]');
  if B = nil then Exit;
  Acc := string(B.getAttribute('data-aj'));
  Val := string(B.getAttribute('data-v'));

  if Acc = 'tab' then
    Pestana(Val)
  else if Acc = 'tema' then
  begin
    TAjustes.PonerTema(Val);
    TAjustes.Aplicar;
    Refrescar;
    if Val = 'light' then Aviso('Modo claro activado') else Aviso('Modo oscuro activado');
  end
  else if Acc = 'toque' then
    CambiarToque(not TAjustes.UsarToque)
  else if Acc = 'act' then
    Guardar('tasa_' + Val + '_activa', BoolTxt(not TAjustes.MonedaActiva(Val)), '')
  else if Acc = 'base' then
  begin
    TAjustes.PonerMonedaBase(Val);
    Refrescar;
    Aviso('Moneda predeterminada: ' + UpperCase(Val));
  end
  else if Acc = 'sw' then
  begin
    if B.classList.contains('on') then
      Guardar(string(B.getAttribute('data-k')), 'false', 'Opción deshabilitada')
    else
      Guardar(string(B.getAttribute('data-k')), 'true', 'Opción habilitada');
  end
  else if Acc = 'pct' then
  begin
    V := LeerNumero('ajPct');
    if Vacio('ajPct') then
      Aviso('Escribe el porcentaje')
    else if (V < 0) or (V > 100) then
      Aviso('El porcentaje debe estar entre 0 y 100')
    else
      Guardar('remesa_pct', Texto(V), 'Comisión guardada: ' + Texto(V) + '%');
  end
  // banners
  else if Acc = 'banadd' then AbrirBanner
  else if Acc = 'banmov' then MoverBanner(IdDe(B), StrToIntDef(Val, 0))
  else if Acc = 'banvis' then AlternarBanner(IdDe(B))
  else if Acc = 'bandel' then BorrarBanner(IdDe(B))
  else if Acc = 'banguardar' then GuardarBanner
  // preguntas
  else if Acc = 'faqadd' then AbrirFaq(0)
  else if Acc = 'faqedit' then AbrirFaq(IdDe(B))
  else if Acc = 'faqvis' then AlternarFaq(IdDe(B))
  else if Acc = 'faqdel' then BorrarFaq(IdDe(B))
  else if Acc = 'faqguardar' then GuardarFaq
  // modales
  else if Acc = 'cerrar' then CerrarModales
  else if (Acc = 'fondo') and (B = TJSElement(Event.target)) then CerrarModales
  // sistema
  else if Acc = 'salir' then
    TShell.CerrarSesion
  else if Acc = 'atras' then
  begin
    if window.history.length > 1 then
      window.history.back
    else
      window.location.hash := '/vender';
  end;
end;

// 'input' solo actualiza la vista previa; 'change' (al soltar el campo) guarda en la BD
function AlEntrada(Event: TJSEvent): Boolean;
var
  Id: string;
  V: Double;
begin
  Result := True;
  Id := string(TJSElement(Event.target).id);

  if Id = 'ajPct' then
  begin
    PintarPct(LeerNumero(Id));                  // se guarda con el botón "Guardar"
    Exit;
  end;
  if not EsChange(Event) then Exit;
  V := LeerNumero(Id);

  if Copy(Id, 1, 4) = 'ajm-' then
  begin
    if V > 0 then
      Guardar('tasa_' + Copy(Id, 5, 3) + '_manual', Texto(V), 'Tasa manual guardada')
    else
      Refrescar;
  end
  else if Id = 'ajStock' then
  begin
    if V >= 1 then
      Guardar('stock_bajo', IntToStr(Trunc(V)), 'Aviso de stock bajo: ' + IntToStr(Trunc(V)))
    else
      Refrescar;
  end;
end;

procedure TForm8.WebFormCreate(Sender: TObject);
begin
  TNavegacion.Registrar(Self);
  TShell.Activar('mas');

  GFaqEdit := 0;
  Pestana('inv');
  Refrescar;                                    // al instante con la copia local

  El('ajRoot').addEventListener('click', @AlClic);
  El('ajRoot').addEventListener('input', @AlEntrada);
  El('ajRoot').addEventListener('change', @AlEntrada);

  window.addEventListener('cf-sync', @AlSync);  // la misma función: no se duplica al volver a entrar
  CargarDeBD;                                   // y luego con lo que hay en la BD
  CargarBanners;
  CargarFaqs;
end;

end.
