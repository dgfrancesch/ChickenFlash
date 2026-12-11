unit fBeneficiarios;

// Beneficiarios del cliente (ruta #/beneficiarios). HTML: fBeneficiarios.html. Estilos: tienda.css (tc-).
// Servicio: uBeneficiariosService. Tabla: beneficiarios (05_beneficiarios.sql).

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, WEBLib.WebCtrls, uBeneficiariosService,
  Vcl.StdCtrls, WEBLib.StdCtrls, Vcl.Controls;

type
  TForm16 = class(TWebForm)
    bnMun: TWebEdit;
    bnNombre: TWebEdit;
    bnToast: TWebHTMLDiv;
    bnParent: TWebEdit;
    bnPie: TWebHTMLDiv;
    WebHTMLDiv1: TWebHTMLDiv;
    bnGuardar: TWebButton;
    bnDir: TWebEdit;
    bnLista: TWebHTMLDiv;
    bnCi: TWebEdit;
    bnTel: TWebEdit;
    bnAtras: TWebButton;                       // ElementID = bnRoot
    procedure WebFormCreate(Sender: TObject);
    procedure bnGuardarClick(Sender: TObject);
    procedure bnAtrasClick(Sender: TObject);
  private
    FLista: array of TBeneficiario;
    FEditId: Integer;                          // 0 = creando, >0 = editando ese Id
    [async]
    procedure Cargar;
    [async]
    procedure Guardar;
    [async]
    procedure Eliminar(Id: Integer);
    procedure Pintar;
    procedure Atras;
    procedure Editar(Id: Integer);
    procedure CancelarEdicion;
  end;

var
  Form16: TForm16;

implementation

uses
  uShell, uDom, uNavegacion, uPie;

{$R *.dfm}

{ ---------- utilidades ---------- }

function Por(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function Valor(const Id: string): string;
begin
  asm
    var e = document.getElementById(Id);
    Result = e ? String(e.value || '').trim() : '';
  end;
end;

procedure PonerValor(const Id, V: string);
begin
  asm
    var e = document.getElementById(Id);
    if (e) { e.value = V; }
  end;
end;

procedure LimpiarCampos;
begin
  asm
    ['bnNombre', 'bnParent', 'bnTel', 'bnMun', 'bnCi', 'bnDir'].forEach(function (id) {
      var e = document.getElementById(id);
      if (e) { e.value = ''; }
    });
  end;
end;

procedure Enfocar(const Id: string);
begin
  asm
    var e = document.getElementById(Id);
    if (e) { e.focus(); }
  end;
end;

procedure BotonGuardar(Activo: Boolean);
begin
  asm
    var b = document.getElementById('bnGuardar');
    if (b) { b.disabled = !Activo; }
  end;
end;

procedure ModoEdicion(Editando: Boolean);
begin
  asm
    var t = document.getElementById('bnGuardarTxt');
    if (t) { t.textContent = Editando ? 'Guardar cambios' : 'Guardar beneficiario'; }
    var c = document.getElementById('bnCancelar');
    if (c) { c.hidden = !Editando; }
    var h = document.getElementById('bnTitulo');
    if (h) { h.textContent = Editando ? 'Editar beneficiario' : 'Añadir beneficiario'; }
  end;
end;

function SoloOnceDigitos(const S: string): Boolean;
begin
  asm
    Result = /^\d{11}$/.test(String(S));
  end;
end;

procedure Aviso(const Msg: string);
begin
  asm
    var t = document.getElementById('bnToast');
    if (t) {
      t.textContent = Msg; t.hidden = false;
      clearTimeout(window.CFTcToast);
      window.CFTcToast = setTimeout(function () { t.hidden = true; }, 2000);
    }
  end;
end;

function Confirmar(const Msg: string): Boolean;
begin
  asm
    Result = window.confirm(Msg);
  end;
end;

{ ---------- eventos del HTML (se crean por código) ---------- }

function AlClicBen(Event: TJSEvent): Boolean;
var
  El: TJSElement;
  F: TForm16;
  Ac: string;
begin
  Result := True;
  if not (TShell.Actual is TForm16) then Exit;
  F := TForm16(TShell.Actual);
  El := Ancestro(TJSElement(Event.target), '[data-ac]');
  if El = nil then Exit;
  Ac := string(El.getAttribute('data-ac'));
  if Ac = 'guardar' then F.Guardar
  else if Ac = 'atras' then F.Atras
  else if Ac = 'editar' then F.Editar(StrToIntDef(string(El.getAttribute('data-id')), 0))
  else if Ac = 'cancelar' then F.CancelarEdicion
  else if Ac = 'eliminar' then F.Eliminar(StrToIntDef(string(El.getAttribute('data-id')), 0));
end;

// Enter en cualquier campo guarda
function AlTeclaBen(Event: TJSEvent): Boolean;
var
  Enter: Boolean;
begin
  Result := True;
  if not (TShell.Actual is TForm16) then Exit;
  asm
    var t = Event.target;
    Enter = (Event.key === 'Enter' && t && t.classList && t.classList.contains('tc-inp'));
  end;
  if Enter then
    TForm16(TShell.Actual).Guardar;
end;

{ ---------- pantalla ---------- }

procedure TForm16.WebFormCreate(Sender: TObject);
begin
  TShell.Actual := Self;
  FEditId := 0;
  asm
    document.body.classList.add('tc-body');
  end;
  PonerPie('bnPie');
  // bnGuardar y bnAtras ya tienen OnClick en el DFM: no añadir listener aquí
  Por('bnLista').addEventListener('click', @AlClicBen);
  Por('bnCancelar').addEventListener('click', @AlClicBen);
  Por('bnRoot').addEventListener('keydown', @AlTeclaBen);
  if TNavegacion.RutaActual <> 'beneficiarios' then
    TNavegacion.IrARuta('beneficiarios', True);
  Cargar;
end;

procedure TForm16.Atras;
begin
  TNavegacion.Volver('tienda');
end;

procedure TForm16.Cargar;
var
  R: TResultadoBeneficiarios;
begin
  Por('bnLista').innerHTML := '<div class="tc-vacio">Cargando...</div>';
  R := await(TResultadoBeneficiarios, TBeneficiariosService.Cargar);
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    Por('bnLista').innerHTML := '<div class="tc-vacio">' + Esc(R.Error) + '</div>';
    Exit;
  end;
  FLista := R.Items;
  Pintar;
end;

procedure TForm16.Pintar;
var
  i: Integer;
  B: TBeneficiario;
  Fila, Btn: TJSElement;
  Nombre, Detalle: string;
begin
  Por('bnLista').innerHTML := '';
  if Length(FLista) = 0 then
  begin
    Por('bnLista').innerHTML := '<div class="tc-vacio">A&uacute;n no tienes beneficiarios guardados.</div>';
    Exit;
  end;
  for i := 0 to High(FLista) do
  begin
    B := FLista[i];
    Fila := Clonar('tplBenT');
    Nombre := B.Nombre;
    if B.Parentesco <> '' then Nombre := Nombre + ' (' + B.Parentesco + ')';
    Detalle := B.Telefono + ' - ' + B.Direccion + ', ' + B.Municipio;
    Fila.querySelector('.tc-b-n').textContent := Nombre;
    Fila.querySelector('.tc-b-s').textContent := Detalle;
    Btn := Fila.querySelector('.tc-saved-del');
    Btn.setAttribute('data-id', IntToStr(B.Id));
    Btn := Fila.querySelector('.tc-saved-edit');
    Btn.setAttribute('data-id', IntToStr(B.Id));
    Por('bnLista').appendChild(Fila);
  end;
end;

procedure TForm16.Editar(Id: Integer);
var
  i: Integer;
  B: TBeneficiario;
begin
  for i := 0 to High(FLista) do
    if FLista[i].Id = Id then
    begin
      B := FLista[i];
      FEditId := Id;
      PonerValor('bnNombre', B.Nombre);
      PonerValor('bnParent', B.Parentesco);
      PonerValor('bnTel', B.Telefono);
      PonerValor('bnMun', B.Municipio);
      PonerValor('bnCi', B.Carnet);
      PonerValor('bnDir', B.Direccion);
      ModoEdicion(True);
      asm
        window.scrollTo({ top: 0, behavior: 'smooth' });
      end;
      Enfocar('bnNombre');
      Exit;
    end;
end;

procedure TForm16.CancelarEdicion;
begin
  FEditId := 0;
  LimpiarCampos;
  ModoEdicion(False);
end;

procedure TForm16.Guardar;
var
  B: TBeneficiario;
  R: TResultadoBen;
  Editando: Boolean;
begin
  B := TBeneficiario.Create;
  B.Nombre := Valor('bnNombre');
  B.Parentesco := Valor('bnParent');
  B.Telefono := Valor('bnTel');
  B.Municipio := Valor('bnMun');
  B.Carnet := Valor('bnCi');
  B.Direccion := Valor('bnDir');

  if B.Nombre = '' then begin Aviso('Escribe el nombre completo'); Enfocar('bnNombre'); Exit; end;
  if B.Telefono = '' then begin Aviso('Escribe el teléfono'); Enfocar('bnTel'); Exit; end;
  if B.Municipio = '' then begin Aviso('Escribe el municipio'); Enfocar('bnMun'); Exit; end;
  if B.Direccion = '' then begin Aviso('Escribe la dirección completa'); Enfocar('bnDir'); Exit; end;
  if (B.Carnet <> '') and (not SoloOnceDigitos(B.Carnet)) then
  begin
    Aviso('El carnet debe tener 11 dígitos');
    Enfocar('bnCi');
    Exit;
  end;

  Editando := FEditId > 0;
  if Editando then B.Id := FEditId;

  BotonGuardar(False);
  if Editando then
    R := await(TResultadoBen, TBeneficiariosService.Actualizar(B))
  else
    R := await(TResultadoBen, TBeneficiariosService.Crear(B));
  if TShell.Actual <> Self then Exit;
  BotonGuardar(True);
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  LimpiarCampos;
  if Editando then
  begin
    FEditId := 0;
    ModoEdicion(False);
    Aviso('Beneficiario actualizado');
  end
  else
    Aviso('Beneficiario guardado para compras y remesas');
  Cargar;
end;

procedure TForm16.Eliminar(Id: Integer);
var
  R: TResultadoBen;
  i: Integer;
  Nombre: string;
begin
  Nombre := 'este beneficiario';
  for i := 0 to High(FLista) do
    if FLista[i].Id = Id then Nombre := FLista[i].Nombre;
  if not Confirmar('¿Eliminar a ' + Nombre + '?') then Exit;

  R := await(TResultadoBen, TBeneficiariosService.Eliminar(Id));
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    Aviso(R.Error);
    Exit;
  end;
  if Id = FEditId then CancelarEdicion;
  Aviso('Beneficiario eliminado');
  Cargar;
end;

procedure TForm16.bnGuardarClick(Sender: TObject);
begin
  Guardar;
end;

procedure TForm16.bnAtrasClick(Sender: TObject);
begin
  Atras;
end;

end.
