unit fRegistro;

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, Vcl.Controls, Vcl.StdCtrls, WEBLib.StdCtrls;

type
  TForm14 = class(TWebForm)
    titRegistro: TWebLabel;
    edtTelefono: TWebEdit;
    btnRegistrar: TWebButton;
    lblRegOk: TWebLabel;
    edtNombre: TWebEdit;
    btnVolver: TWebButton;
    edtRegClave: TWebEdit;
    edtRegUsuario: TWebEdit;
    edtRegClave2: TWebEdit;
    lblRegError: TWebLabel;
    btnVerClave: TWebButton;
    procedure WebFormCreate(Sender: TObject);
    [async]
    procedure btnRegistrarClick(Sender: TObject);
    procedure btnVerClaveClick(Sender: TObject);
    procedure btnVolverClick(Sender: TObject);
  private
    FUsuarioCreado: string;
    procedure Marcar(E: TWebEdit; Mal: Boolean);
    function Falla(E: TWebEdit; const Msg: string): Boolean;
    function SoloDigitos(const S: string): string;
    procedure Volver;
  public
  end;

var
  Form14: TForm14;

implementation

{$R *.dfm}

uses
  uClientesService, fLogin, uPie;

procedure TForm14.WebFormCreate(Sender: TObject);
begin
  PonerPie('footerReg');
end;

procedure TForm14.Marcar(E: TWebEdit; Mal: Boolean);
begin
  if Mal then
    E.ElementHandle.classList.add('invalida')
  else
    E.ElementHandle.classList.remove('invalida');
end;

function TForm14.Falla(E: TWebEdit; const Msg: string): Boolean;
begin
  Marcar(E, True);
  lblRegError.Caption := Msg;
  Result := True;
end;

function TForm14.SoloDigitos(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if (S[I] >= '0') and (S[I] <= '9') then
      Result := Result + S[I];
end;

procedure TForm14.btnVerClaveClick(Sender: TObject);
var
  T: string;
begin
  if edtRegClave.ElementHandle.getAttribute('type') = 'password' then
    T := 'text'
  else
    T := 'password';
  edtRegClave.ElementHandle.setAttribute('type', T);
  edtRegClave2.ElementHandle.setAttribute('type', T);
end;
[async]
procedure TForm14.btnRegistrarClick(Sender: TObject);
var
  R: TRegistroResult;
  Sel: TJSHTMLSelectElement;
  V, Pais, Cod, U, Nombre, Dig: string;
begin
  lblRegError.Caption := '';
  lblRegOk.Caption := '';
  Marcar(edtNombre, False);
  Marcar(edtRegUsuario, False);
  Marcar(edtTelefono, False);
  Marcar(edtRegClave, False);
  Marcar(edtRegClave2, False);

  Nombre := Trim(edtNombre.Text);
  U := LowerCase(Trim(edtRegUsuario.Text));
  Dig := SoloDigitos(edtTelefono.Text);

  if Nombre = '' then begin Falla(edtNombre, 'Escribe tu nombre completo'); Exit; end;

  if not TJSRegExp.new('^[a-z0-9._-]{3,30}$').test(U) then
  begin
    Falla(edtRegUsuario, 'Usuario no válido: 3 a 30 caracteres (letras, números, . - _)');
    Exit;
  end;

  if (Length(Dig) < 6) or (Length(Dig) > 15) then
  begin
    Falla(edtTelefono, 'Escribe un teléfono válido');
    Exit;
  end;

  if Length(edtRegClave.Text) < 6 then
  begin
    Falla(edtRegClave, 'La contraseña debe tener al menos 6 caracteres');
    Exit;
  end;

  if edtRegClave.Text <> edtRegClave2.Text then
  begin
    Falla(edtRegClave2, 'Las contraseñas no coinciden');
    Exit;
  end;

  Sel := TJSHTMLSelectElement(document.getElementById('selPais'));
  V := string(Sel.value);                       // "Cuba|+53"
  Pais := Copy(V, 1, Pos('|', V) - 1);
  Cod := Copy(V, Pos('|', V) + 1, 10);

  btnRegistrar.Enabled := False;
  try
    R := await(TRegistroResult,
      TClientesService.Registrar(Nombre, U, Pais, Cod + ' ' + Dig, edtRegClave.Text));
  finally
    btnRegistrar.Enabled := True;
  end;

  if R.Ok then
  begin
    FUsuarioCreado := U;
    btnRegistrar.Enabled := False;
    lblRegOk.Caption := 'Cuenta creada. Ahora inicia sesión.';
    window.setTimeout(@Volver, 1200);
  end
  else
  begin
    if Pos('usuario ya existe', LowerCase(R.Mensaje)) > 0 then
      Marcar(edtRegUsuario, True);
    lblRegError.Caption := R.Mensaje;
  end;
end;

procedure TForm14.btnVolverClick(Sender: TObject);
begin
  Volver;
end;

procedure TForm14.Volver;
begin
  Form1.Visible := True;
  if FUsuarioCreado <> '' then
  begin
    Form1.edtUsuario.Text := FUsuarioCreado;
    Form1.edtClave.Text := '';
  end;
  Free;
end;

end.
