unit fLogin;

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, Vcl.Controls, Vcl.StdCtrls, WEBLib.StdCtrls,
  WEBLib.ExtCtrls, DateUtils;

type
  TForm1 = class(TWebForm)
    lnkOlvide: TWebLinkLabel;
    titulo: TWebLabel;
    edtClave: TWebEdit;
    lblError: TWebLabel;
    btnCrear: TWebButton;
    btnEntrar: TWebButton;
    btnVer: TWebButton;
    edtUsuario: TWebEdit;
    [async]
    procedure btnEntrarClick(Sender: TObject);
    procedure btnVerClick(Sender: TObject);
    procedure WebFormCreate(Sender: TObject);
    procedure btnCrearClick(Sender: TObject);
  private
    procedure AbrirDashboard;
    procedure Form14Lista(AForm: TObject);
  public
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}

uses
  uAuthService, fDashboard, uShell, uNavegacion, fRegistro, uPie;

procedure TForm1.btnVerClick(Sender: TObject);
begin
  if edtClave.ElementHandle.getAttribute('type') = 'password' then
    edtClave.ElementHandle.setAttribute('type', 'text')
  else
    edtClave.ElementHandle.setAttribute('type', 'password');
end;

procedure TForm1.WebFormCreate(Sender: TObject);
begin
  PonerPie('footer');
end;

procedure TForm1.Form14Lista(AForm: TObject);
begin
  Visible := False;   // oculta el login mientras se ve el registro
  PonerPie('footerReg');
  Form14.titRegistro.Caption := 'Crear cuenta';
end;

procedure TForm1.AbrirDashboard;
begin
  TNavegacion.Registrar(Self);
  TNavegacion.Iniciar;
  TNavegacion.IrARuta('vender', True);
  TNavegacion.IrA(TForm2);
end;

procedure TForm1.btnCrearClick(Sender: TObject);
begin
  Form14 := TForm14.CreateNew(@Form14Lista);
end;

procedure TForm1.btnEntrarClick(Sender: TObject);
var
  R: TAuthResult;
begin
  lblError.Caption := '';
  btnEntrar.Enabled := False;
  try
    R := await(TAuthResult, TAuthService.Login(edtUsuario.Text, edtClave.Text));
  finally
    btnEntrar.Enabled := True;
  end;

   if R.Ok then
  begin
    if R.Rol = 'admin' then
      AbrirDashboard
    else
      // TODO: aquí irá fDashboardCliente
      lblError.Caption := 'Tu cuenta es válida. La tienda estará disponible pronto.';
  end
  else
    lblError.Caption := R.Mensaje;
end;

end.
