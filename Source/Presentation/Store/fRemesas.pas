unit fRemesas;

// Envío de remesas NexoFamiliar (ruta #/remesas). HTML: fRemesas.html. Estilos: tienda.css (prefijo rm-).
// Ajeno a ventas, pagos y caja: se guarda en la tabla remesas (crear_remesa) y se arma el mensaje de WhatsApp.
// Tasa MN: la misma que Cobrar (uTasas: elToque, o la manual si en Ajustes no se usa elToque).
// Recargo de la entrega en USD: tienda_ajustes.remesa_pct (10 por defecto).
// No usa componentes del diseñador: todo se toma del HTML por su id.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, uBeneficiariosService, uTasas, uRemesasService;

type
  TForm21 = class(TWebForm)
    procedure WebFormCreate(Sender: TObject);
  private
    FBens: array of TBeneficiario;
    FBenId: Integer;
    FModo: string;              // 'usd' | 'mn'
        FUsd: Boolean;              // entrega en USD habilitada (Ajustes)
    FMn: Boolean;               // entrega en MN habilitada (Ajustes)
    FMonto: Double;             // USD a entregar
    FPct: Double;               // recargo de la entrega en USD
    FTasa: Double;              // CUP por USD que usa la app
    FTasaReal: Boolean;         // False = tasa de ejemplo (nunca se bajó una real)
    FIdRemesa: string;          // uuid del intento actual (reenviar no duplica)
    FEnviando: Boolean;
    FWaUrl: string;
    FWaTexto: string;
    [async]
    procedure CargarBeneficiarios;
    [async]
    procedure CargarTasa;
    [async]
    procedure CargarPct;
    [async]
    procedure Enviar;
    procedure PonerTasa(T: TTasasCup);
    function BeneficiarioActual: TBeneficiario;
    procedure PintarBeneficiarios;
    procedure PintarModo;
    procedure PintarResumen;
    procedure MarcarPresets;
    procedure ElegirBeneficiario(Id: Integer);
    procedure ElegirModo(const M: string);
    procedure ElegirMonto(V: Double);
    procedure LeerMonto;
    procedure ArmarMensaje(R: TResultadoRemesa);
    procedure CerrarModal;
  end;

var
  Form21: TForm21;

implementation

uses
  uShell, uSession, uDom, uNavegacion, uPie, uAjustes, uAjustesService;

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
    var t = document.getElementById('rmToast');
    if (t) {
      t.textContent = Texto;
      t.removeAttribute('hidden');
      clearTimeout(window.__rmT);
      window.__rmT = setTimeout(function () { t.setAttribute('hidden', ''); }, 2600);
    }
  end;
end;

procedure CopiarTexto(const Texto: string);
begin
  asm
    var t = document.getElementById('rmToast');
    var msg = function (s) {
      if (!t) { return; }
      t.textContent = s;
      t.removeAttribute('hidden');
      clearTimeout(window.__rmT);
      window.__rmT = setTimeout(function () { t.setAttribute('hidden', ''); }, 2600);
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

{ ---------- eventos del HTML ---------- }

function AlClicRem(Event: TJSEvent): Boolean;
var
  El: TJSElement;
  F: TForm21;
begin
  Result := True;
  if not (TShell.Actual is TForm21) then Exit;
  F := TForm21(TShell.Actual);

  El := Ancestro(TJSElement(Event.target), '[data-pick-ben]');
  if El <> nil then
  begin
    F.ElegirBeneficiario(StrToIntDef(string(El.getAttribute('data-pick-ben')), 0));
    Exit;
  end;

  El := Ancestro(TJSElement(Event.target), '[data-amt]');
  if El <> nil then
  begin
    F.ElegirMonto(StrToIntDef(string(El.getAttribute('data-amt')), 0));
    Exit;
  end;

  El := Ancestro(TJSElement(Event.target), '[data-modo]');
  if El <> nil then
  begin
    F.ElegirModo(string(El.getAttribute('data-modo')));
    Exit;
  end;

  if Ancestro(TJSElement(Event.target), '#rmEnviar') <> nil then
    F.Enviar
  else if Ancestro(TJSElement(Event.target), '#rmCopiar') <> nil then
    CopiarTexto(F.FWaTexto)
  else if Ancestro(TJSElement(Event.target), '#rmCerrar') <> nil then
    F.CerrarModal;
end;

function AlEscribirRem(Event: TJSEvent): Boolean;
begin
  Result := True;
  if not (TShell.Actual is TForm21) then Exit;
  if Ancestro(TJSElement(Event.target), '#rmMonto') <> nil then
    TForm21(TShell.Actual).LeerMonto;
end;

{ ---------- pantalla ---------- }

procedure TForm21.WebFormCreate(Sender: TObject);
begin
  TShell.Actual := Self;
  FModo := 'usd';
    FPct := TAjustes.RemesaPct;         // copia local; CargarPct la actualiza desde la BD
  FUsd := TAjustes.RemesaUsd;
  FMn := TAjustes.RemesaMn;
  FBenId := 0;
  FIdRemesa := '';
  FEnviando := False;
  asm
    document.body.classList.add('tc-body');   // fondo oscuro en toda la página
  end;
  Fc('rmCli').textContent := 'NexoFamiliar · ' + TSession.UserName;
  Fc('rmRoot').addEventListener('click', @AlClicRem);
  Fc('rmRoot').addEventListener('input', @AlEscribirRem);
  PonerPie('rmPie');
  if TNavegacion.RutaActual <> 'remesas' then
    TNavegacion.IrARuta('remesas', True);

  PonerTasa(TTasas.Guardada);     // al instante la última tasa; luego se consulta la de ahora
  ElegirMonto(100);
  PintarModo;
  CargarTasa;
  CargarPct;
  CargarBeneficiarios;
end;

procedure TForm21.CargarTasa;
var
  T: TTasasCup;
begin
  T := await(TTasasCup, TTasas.Consultar);
  if TShell.Actual <> Self then Exit;
  PonerTasa(T);
end;

// Porcentaje y monedas habilitadas, desde tienda_ajustes
procedure TForm21.CargarPct;
var
  Ok: Boolean;
begin
  Ok := await(Boolean, TAjustesService.Cargar);
  if TShell.Actual <> Self then Exit;
  if TAjustes.RemesaPct <> FPct then FIdRemesa := '';
  FPct := TAjustes.RemesaPct;
  FUsd := TAjustes.RemesaUsd;
  FMn := TAjustes.RemesaMn;
  PintarModo;
  PintarResumen;
end;

procedure TForm21.PintarModo;
var
  Lista: TJSNodeList;
  k: Integer;
  B: TJSElement;
  M: string;
  Hab: Boolean;
begin
  // si la moneda elegida se deshabilitó en Ajustes, se pasa a la otra
  if not (((FModo = 'usd') and FUsd) or ((FModo = 'mn') and FMn)) then
  begin
    if FUsd then FModo := 'usd'
    else if FMn then FModo := 'mn'
    else FModo := '';
    FIdRemesa := '';
  end;

  Lista := document.querySelectorAll('#rmModos [data-modo]');
  for k := 0 to Lista.length - 1 do
  begin
    B := TJSElement(Lista.item(k));
    M := string(B.getAttribute('data-modo'));
    Hab := ((M = 'usd') and FUsd) or ((M = 'mn') and FMn);
    if Hab then B.removeAttribute('hidden') else B.setAttribute('hidden', '');
    PonerClase(B, 'on', M = FModo);
  end;
  if FModo = '' then
    Fc('rmSinModo').removeAttribute('hidden')
  else
    Fc('rmSinModo').setAttribute('hidden', '');
  Fc('rmTagUsd').textContent := Numero(100 + FPct, 2) + ' por 100';
end;

procedure TForm21.PintarResumen;
var
  Total: Double;
begin
  if FModo = '' then
  begin
    Fc('rmRecibe').textContent := '—';
    Fc('rmTasaInfo').textContent := 'No disponible';
    Fc('rmTotal').textContent := '—';
    Fc('rmEnviar').setAttribute('disabled', '');
    Exit;
  end;

  if FModo = 'usd' then
  begin
    Total := R2(FMonto * (1 + FPct / 100));
    Fc('rmRecibe').textContent := Numero(FMonto, 2) + ' USD';
    Fc('rmTasaInfo').textContent := Numero(100 + FPct, 2) + ' por 100 USD (+' + Numero(FPct, 2) + '%)';
  end
  else
  begin
    Total := FMonto;
    Fc('rmRecibe').textContent := Miles(FMonto * FTasa) + ' CUP';
    Fc('rmTasaInfo').textContent := '1 USD = ' + Miles(FTasa) + ' CUP';
  end;
  Fc('rmTotal').textContent := Numero(Total, 2) + ' USD';

  if (FMonto <= 0) or (FBenId = 0) or FEnviando then
    Fc('rmEnviar').setAttribute('disabled', '')
  else
    Fc('rmEnviar').removeAttribute('disabled');
end;

procedure TForm21.PonerTasa(T: TTasasCup);
begin
  if T.EfUsd <> FTasa then FIdRemesa := '';
  FTasa := T.EfUsd;
  FTasaReal := T.ManUsd or (T.Origen <> 'ejemplo');
  if FTasaReal then
    Fc('rmTasaPill').textContent := '1 USD = ' + Miles(FTasa) + ' CUP'
  else
    Fc('rmTasaPill').textContent := 'Sin tasa del día';
  if T.ManUsd then
    Fc('rmTagMn').textContent := 'Tasa del día · ' + Miles(FTasa) + ' CUP'
  else
    Fc('rmTagMn').textContent := 'elToque · ' + Miles(FTasa) + ' CUP';
  PintarResumen;
end;

function TForm21.BeneficiarioActual: TBeneficiario;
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

// Igual que en Finalizar compra (comparte la selección 'cf:ben')
procedure TForm21.CargarBeneficiarios;
var
  R: TResultadoBeneficiarios;
  i, Previo, Guardado: Integer;
  Txt: string;
begin
  R := await(TResultadoBeneficiarios, TBeneficiariosService.Cargar);
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    Fc('rmBens').innerHTML := '<div class="rm-vacio">' + Esc(R.Error) + '</div>';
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
  PintarResumen;
end;

{ ---------- pintado ---------- }

procedure TForm21.PintarBeneficiarios;
var
  i: Integer;
  B: TBeneficiario;
  Html, Nom, Det: string;
begin
  if Length(FBens) = 0 then
  begin
    Fc('rmBens').innerHTML :=
      '<div class="rm-vacio">No tienes beneficiarios. <a href="#/beneficiarios">Agrega uno</a></div>';
    Fc('rmBenHint').setAttribute('hidden', '');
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
      Html := Html + '<div class="rm-ben on">'
    else
      Html := Html + '<div class="rm-ben">';
    Html := Html + '<button type="button" class="rm-bpick" data-pick-ben="' + IntToStr(B.Id) + '">'
      + '<span class="rm-radio"></span>'
      + '<span class="rm-binfo"><b>' + Nom + '</b><small>' + Det + '</small></span></button></div>';
  end;
  Fc('rmBens').innerHTML := Html;

  if Length(FBens) > 2 then
    Fc('rmBenHint').removeAttribute('hidden')
  else
    Fc('rmBenHint').setAttribute('hidden', '');
end;

procedure TForm21.MarcarPresets;
var
  Lista: TJSNodeList;
  k: Integer;
  B: TJSElement;
begin
  Lista := document.querySelectorAll('#rmPresets [data-amt]');
  for k := 0 to Lista.length - 1 do
  begin
    B := TJSElement(Lista.item(k));
    PonerClase(B, 'on', StrToIntDef(string(B.getAttribute('data-amt')), 0) = FMonto);
  end;
end;

{ ---------- acciones ---------- }

procedure TForm21.ElegirBeneficiario(Id: Integer);
var
  Txt: string;
begin
  FBenId := Id;
  FIdRemesa := '';
  Txt := IntToStr(Id);
  asm
    sessionStorage.setItem('cf:ben', Txt);
  end;
  PintarBeneficiarios;
  PintarResumen;
end;

procedure TForm21.ElegirModo(const M: string);
begin
  FModo := M;
  FIdRemesa := '';
  PintarModo;
  PintarResumen;
end;

// Botones rápidos: ponen el monto en la caja (el monto sigue siendo libre)
procedure TForm21.ElegirMonto(V: Double);
begin
  FMonto := R2(V);
  FIdRemesa := '';
  asm
    var e = document.getElementById('rmMonto');
    if (e) { e.value = String(V); }
  end;
  MarcarPresets;
  PintarResumen;
end;

procedure TForm21.LeerMonto;
var
  V: Double;
begin
  asm
    var e = document.getElementById('rmMonto');
    V = parseFloat(String(e ? e.value : '').replace(',', '.'));
    if (!isFinite(V) || V < 0) { V = 0; }
  end;
  FMonto := R2(V);
  FIdRemesa := '';
  MarcarPresets;
  PintarResumen;
end;

// Texto que el cliente envía al WhatsApp (valores calculados por el servidor)
// Texto que el cliente envía al WhatsApp (valores calculados por el servidor)
procedure TForm21.ArmarMensaje(R: TResultadoRemesa);
var
  B: TBeneficiario;
  T, Enc, Tel: string;
begin
  B := BeneficiarioActual;
  T := '*Remesa ' + R.Codigo + ' · NexoFamiliar*' + #10
    + 'Cliente: ' + TSession.UserName + #10;
  if B <> nil then
  begin
    T := T + 'Beneficiario: ' + B.Nombre + #10
      + 'Teléfono: ' + B.Telefono + #10;
    if B.Carnet <> '' then T := T + 'Carnet: ' + B.Carnet + #10;
    T := T + 'Municipio: ' + B.Municipio + #10 + 'Dirección: ' + B.Direccion + #10;
  end;
  T := T + #10;
  if R.Modo = 'usd' then
    T := T + 'Modalidad: Entrega en USD (' + Numero(100 + R.Pct, 2) + ' por 100)' + #10
      + 'Beneficiario recibe: *' + Numero(R.Recibe, 2) + ' USD*' + #10
  else
    T := T + 'Modalidad: Entrega en MN (1 USD = ' + Miles(R.Tasa) + ' CUP)' + #10
      + 'Beneficiario recibe: *' + Miles(R.Recibe) + ' CUP*' + #10;
  T := T + '*Total a pagar: ' + Numero(R.TotalUsd, 2) + ' USD*' + #10 + 'Pago: pendiente';

  FWaTexto := T;
  Tel := string(Fc('rmRoot').getAttribute('data-wa'));
  asm
    Enc = encodeURIComponent(T);
    Tel = String(Tel).replace(/\D/g, '');
  end;
  FWaUrl := 'https://wa.me/' + Tel + '?text=' + Enc;
end;

procedure TForm21.Enviar;
var
  R: TResultadoRemesa;
  Tasa: Double;
begin
    if FEnviando or (FModo = '') or (FMonto <= 0) or (FBenId = 0) then Exit;
  if (FModo = 'mn') and not FTasaReal then
  begin
    Aviso('No hay tasa del día. Conéctate a internet e intenta de nuevo.');
    Exit;
  end;
  FEnviando := True;
  PintarResumen;

  if FModo = 'mn' then Tasa := FTasa else Tasa := 0;
  if FIdRemesa = '' then FIdRemesa := NuevoUuid;

  R := await(TResultadoRemesa, TRemesasService.Crear(FIdRemesa, FBenId, FModo, FMonto, Tasa));
  if TShell.Actual <> Self then Exit;
  FEnviando := False;
  PintarResumen;

  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;

  ArmarMensaje(R);
  Fc('rmModalTit').textContent := 'Remesa ' + R.Codigo + ' lista';
  Fc('rmMsg').textContent := FWaTexto;
  Fc('rmWaLink').setAttribute('href', FWaUrl);
  Fc('rmModal').removeAttribute('hidden');
  asm
    document.body.style.overflow = 'hidden';
  end;
  FIdRemesa := '';
end;

procedure TForm21.CerrarModal;
begin
  Fc('rmModal').setAttribute('hidden', '');
  asm
    document.body.style.overflow = '';
  end;
  TNavegacion.IrARuta('tienda');
end;

end.
