unit fAjustes;

// Ajustes (ruta #/ajustes). Dos pestañas:
//  - Inventario: tema y moneda predeterminada (de este equipo);
//    tasas elToque/manual y aviso de stock bajo (compartidos, en la BD).
//  - Tienda: tipos de entrega y remesas (en la BD).
// Lo compartido se guarda en tienda_ajustes (uAjustesService); uAjustes guarda la copia local.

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
  uShell, uNavegacion, uAjustes, uTasas, uAjustesService;

var
  GTimer: NativeInt;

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

function Vacio(const Id: string): Boolean;
begin
  asm
    var e = document.getElementById(Id);
    Result = !e || String(e.value).trim() === '';
  end;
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

{ ---------- pintado ---------- }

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
  if El('ajRoot') = nil then Exit;              // ya saliste de Ajustes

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

{ ---------- guardar en la BD ---------- }

[async]
procedure Guardar(const Clave, Valor, MsgOk: string);
var
  R: TResultadoAjuste;
begin
  R := await(TResultadoAjuste, TAjustesService.Guardar(Clave, Valor));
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
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_usd_manual', Texto(G.Usd)));
    if TAjustes.TasaManual('eur') <= 0 then
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_eur_manual', Texto(G.Eur)));
    if TAjustes.TasaManual('mlc') <= 0 then
      R := await(TResultadoAjuste, TAjustesService.Guardar('tasa_mlc_manual', Texto(G.Mlc)));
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

{ ---------- eventos ---------- }

function AlClic(Event: TJSEvent): Boolean;
var
  B: TJSElement;
  Acc, Val: string;
    Activo: Boolean;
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
    Activo := B.classList.contains('on');
    if Activo then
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
  V := LeerNumero(Id);

  if Id = 'ajPct' then
  begin
    PintarPct(V);                               // se guarda con el botón "Guardar"
    Exit;
  end;
  if not EsChange(Event) then Exit;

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

  Pestana('inv');
  Refrescar;                                    // al instante con la copia local

  El('ajRoot').addEventListener('click', @AlClic);
  El('ajRoot').addEventListener('input', @AlEntrada);
  El('ajRoot').addEventListener('change', @AlEntrada);

  CargarDeBD;                                   // y luego con lo que hay en la BD
end;

end.
