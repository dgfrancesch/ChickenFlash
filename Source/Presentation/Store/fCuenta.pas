unit fCuenta;

// Mi cuenta del cliente (ruta #/cuenta). HTML: fCuenta.html. Estilos: cuenta.css (tc-).
// Servicio: uCuentaService. Tabla: clientes (08_cuenta_municipio.sql).

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, uCuentaService, Vcl.StdCtrls, WEBLib.StdCtrls,
  Vcl.Controls, WEBLib.WebCtrls;

type
  TForm18 = class(TWebForm)
    cuPais: TWebComboBox;
    cuTel: TWebEdit;
    cuActual: TWebEdit;
    cuToast: TWebHTMLDiv;
    cuPie: TWebHTMLDiv;
    cuAv: TWebHTMLDiv;
    cuClaveBtn: TWebButton;
    cuRoot: TWebHTMLDiv;
    cuClaveBody: TWebHTMLDiv;
    cuConf: TWebEdit;
    cuNueva: TWebEdit;
    cuMun: TWebEdit;
    cuEmail: TWebEdit;
    cuGuardar: TWebButton;
    cuDir: TWebEdit;
    cuErr: TWebHTMLDiv;
    procedure WebFormCreate(Sender: TObject);
  private
    FCuenta: TCuenta;
    FGuardando: Boolean;
    [async]
    procedure Cargar;
    [async]
    procedure Guardar;
    procedure Pintar;
    procedure PintarCabecera;
    procedure AlternarClave;
    procedure Atras;
  end;

var
  Form18: TForm18;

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

// Para contraseñas: sin recortar espacios
function ValorCrudo(const Id: string): string;
begin
  asm
    var e = document.getElementById(Id);
    Result = e ? String(e.value || '') : '';
  end;
end;

procedure PonerValor(const Id, V: string);
begin
  asm
    var e = document.getElementById(Id);
    if (e) { e.value = V; }
  end;
end;

// Arma el selector de país con las plantillas del HTML: los 18 principales
// (#tplPaisesTop) + "Más países…". Con Todos = True, o si el país elegido está en la
// lista larga (#tplPaises), agrega la lista completa y quita "Más países…".
procedure ArmarPaises(const Elegido: string; Todos: Boolean);
begin
  asm
    var s = document.getElementById('cuPais');
    var top = document.getElementById('tplPaisesTop');
    var rest = document.getElementById('tplPaises');
    if (s && top && rest) {
      var tiene = function (nodo, v) {
        var o = nodo.querySelectorAll('option');
        for (var i = 0; i < o.length; i++) { if (o[i].value === v) { return true; } }
        return false;
      };
      var cargarTodo = Todos;
      var resto = rest.content.cloneNode(true);
      s.innerHTML = '';
      s.appendChild(top.content.cloneNode(true));
      if (!cargarTodo && Elegido && !tiene(s, Elegido) && tiene(resto, Elegido)) { cargarTodo = true; }
      if (cargarTodo) {
        s.appendChild(resto);
      } else {
        var m = document.createElement('option');
        m.value = 'mas';
        m.textContent = '➕ Más países…';
        s.appendChild(m);
      }
      if (Elegido && !tiene(s, Elegido)) {
        var o2 = document.createElement('option');
        o2.value = Elegido; o2.textContent = Elegido; s.appendChild(o2);
      }
      s.value = Elegido || 'Cuba';
      s.setAttribute('data-prev', s.value);
    }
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
    var b = document.getElementById('cuGuardar');
    if (b) { b.disabled = !Activo; }
  end;
end;

procedure MostrarError(const Msg: string);
begin
  asm
    var e = document.getElementById('cuErr');
    if (e) {
      e.textContent = Msg;
      if (Msg) { e.removeAttribute('hidden'); } else { e.setAttribute('hidden', ''); }
    }
  end;
end;

procedure Aviso(const Msg: string);
begin
  asm
    var t = document.getElementById('cuToast');
    if (t) {
      t.textContent = Msg; t.hidden = false;
      clearTimeout(window.CFTcToast);
      window.CFTcToast = setTimeout(function () { t.hidden = true; }, 2000);
    }
  end;
end;

procedure LimpiarClaves;
begin
  PonerValor('cuActual', '');
  PonerValor('cuNueva', '');
  PonerValor('cuConf', '');
end;

function EmailValido(const S: string): Boolean;
begin
  asm
    Result = /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(String(S));
  end;
end;

// Vuelve a la tienda (solo si todavía estamos en esta pantalla)
// Vuelve a la pantalla anterior (solo si todavía estamos en esta pantalla)
procedure VolverTienda;
begin
  if TShell.Actual is TForm18 then
    TNavegacion.Volver('tienda');
end;

{ ---------- eventos del HTML (se crean por código) ---------- }

function AlClicCuenta(Event: TJSEvent): Boolean;
var
  El, Inp: TJSElement;
  F: TForm18;
  Ac: string;
begin
  Result := True;
  if not (TShell.Actual is TForm18) then Exit;
  F := TForm18(TShell.Actual);
  El := Ancestro(TJSElement(Event.target), '[data-ac]');
  if El = nil then Exit;
  Ac := string(El.getAttribute('data-ac'));
  if Ac = 'guardar' then
    F.Guardar
  else if Ac = 'atras' then
    F.Atras
  else if Ac = 'clave' then
    F.AlternarClave
  else if Ac = 'ojo' then
  begin
    Inp := Por(string(El.getAttribute('data-for')));
    if Inp <> nil then
    begin
      if string(Inp.getAttribute('type')) = 'password' then
        Inp.setAttribute('type', 'text')
      else
        Inp.setAttribute('type', 'password');
    end;
  end;
end;

// Enter en un campo guarda (en el selector de país no)
function AlTeclaCuenta(Event: TJSEvent): Boolean;
var
  Enter: Boolean;
begin
  Result := True;
  if not (TShell.Actual is TForm18) then Exit;
  asm
    var t = Event.target;
    Enter = (Event.key === 'Enter' && t && t.classList && t.classList.contains('tc-inp')
             && t.tagName !== 'SELECT');
  end;
  if Enter then
    TForm18(TShell.Actual).Guardar;
end;

// "Más países…" despliega la lista completa y vuelve a abrir el selector
function AlCambiarCuenta(Event: TJSEvent): Boolean;
var
  Mas: Boolean;
  Prev: string;
begin
  Result := True;
  if not (TShell.Actual is TForm18) then Exit;
  asm
    var t = Event.target;
    Mas = !!(t && t.id === 'cuPais' && t.value === 'mas');
    Prev = (t && t.getAttribute) ? (t.getAttribute('data-prev') || 'Cuba') : 'Cuba';
    if (t && t.id === 'cuPais' && !Mas) { t.setAttribute('data-prev', t.value); }
  end;
  if Mas then
  begin
    ArmarPaises(Prev, True);
    asm
      try { document.getElementById('cuPais').showPicker(); } catch (e) { }
    end;
  end;
end;

{ ---------- pantalla ---------- }

procedure TForm18.WebFormCreate(Sender: TObject);
begin
  TShell.Actual := Self;
  asm
    document.body.classList.add('tc-body');
  end;
  PonerPie('cuPie');
  ArmarPaises('Cuba', False);                 // el selector queda listo mientras carga la cuenta
  Por('cuRoot').addEventListener('click', @AlClicCuenta);
  Por('cuRoot').addEventListener('keydown', @AlTeclaCuenta);
  Por('cuRoot').addEventListener('change', @AlCambiarCuenta);
  if TNavegacion.RutaActual <> 'cuenta' then
    TNavegacion.IrARuta('cuenta', True);
  Cargar;
end;

procedure TForm18.Atras;
begin
  TNavegacion.Volver('tienda');
end;

procedure TForm18.AlternarClave;
begin
  asm
    var b = document.getElementById('cuClaveBody');
    var t = document.getElementById('cuClaveBtn');
    var abrir = b.hasAttribute('hidden');
    if (abrir) { b.removeAttribute('hidden'); } else { b.setAttribute('hidden', ''); }
    t.setAttribute('aria-expanded', String(abrir));
  end;
end;

procedure TForm18.Cargar;
var
  R: TResultadoCuenta;
begin
  R := await(TResultadoCuenta, TCuentaService.Cargar);
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    MostrarError(R.Error);
    Exit;
  end;
  FCuenta := R.Cuenta;
  Pintar;
  BotonGuardar(True);
end;

procedure TForm18.PintarCabecera;
var
  Sub: string;
begin
  Por('cuAv').textContent := UpperCase(Copy(FCuenta.Nombre, 1, 1));
  Por('cuNombre').textContent := FCuenta.Nombre;
  Sub := '@' + FCuenta.Usuario + ' · ';
  if FCuenta.Municipio <> '' then Sub := Sub + FCuenta.Municipio + ', ';
  Sub := Sub + FCuenta.Pais;
  Por('cuSub').textContent := Sub;
end;

procedure TForm18.Pintar;
begin
  PintarCabecera;
  PonerValor('cuEmail', FCuenta.Email);
  PonerValor('cuTel', FCuenta.Telefono);
  PonerValor('cuDir', FCuenta.Direccion);
  PonerValor('cuMun', FCuenta.Municipio);
  ArmarPaises(FCuenta.Pais, False);
end;

procedure TForm18.Guardar;
var
  C: TCuenta;
  R: TResultadoCuenta;
  RC: TResultadoClave;
  Actual, Nueva, Conf: string;
  CambiaClave: Boolean;
begin
  if FGuardando or (FCuenta = nil) then Exit;
  MostrarError('');

  C := TCuenta.Create;
  C.Email := Valor('cuEmail');
  C.Telefono := Valor('cuTel');
  C.Direccion := Valor('cuDir');
  C.Municipio := Valor('cuMun');
  C.Pais := Valor('cuPais');
  Actual := ValorCrudo('cuActual');
  Nueva := ValorCrudo('cuNueva');
  Conf := ValorCrudo('cuConf');
  CambiaClave := (Nueva <> '') or (Conf <> '');

  if C.Telefono = '' then
  begin
    MostrarError('Escribe tu teléfono.');
    Enfocar('cuTel');
    Exit;
  end;
  if (C.Email <> '') and (not EmailValido(C.Email)) then
  begin
    MostrarError('El correo no es válido.');
    Enfocar('cuEmail');
    Exit;
  end;
  if CambiaClave then
  begin
    if Actual = '' then
    begin
      MostrarError('Ingresa tu contraseña actual para cambiarla.');
      Enfocar('cuActual');
      Exit;
    end;
    if Length(Nueva) < 6 then
    begin
      MostrarError('La nueva contraseña debe tener al menos 6 caracteres.');
      Enfocar('cuNueva');
      Exit;
    end;
    if Nueva <> Conf then
    begin
      MostrarError('Las nuevas contraseñas no coinciden.');
      Enfocar('cuConf');
      Exit;
    end;
  end;

  FGuardando := True;
  BotonGuardar(False);

  R := await(TResultadoCuenta, TCuentaService.Guardar(C));
  if TShell.Actual <> Self then Exit;
  if not R.Ok then
  begin
    FGuardando := False;
    BotonGuardar(True);
    MostrarError(R.Error);
    Exit;
  end;
  FCuenta := R.Cuenta;
  PintarCabecera;

  if CambiaClave then
  begin
    RC := await(TResultadoClave, TCuentaService.CambiarClave(FCuenta.Usuario, Actual, Nueva));
    if TShell.Actual <> Self then Exit;
    if not RC.Ok then
    begin
      FGuardando := False;
      BotonGuardar(True);
      MostrarError('Tus datos se guardaron, pero la contraseña no cambió: ' + RC.Error);
      Exit;
    end;
    LimpiarClaves;
    Aviso('Datos y contraseña actualizados');
  end
  else
    Aviso('Cambios guardados');

  // el botón queda bloqueado (FGuardando sigue en True) mientras se ve el aviso
  window.setTimeout(@VolverTienda, 700);
end;

end.
