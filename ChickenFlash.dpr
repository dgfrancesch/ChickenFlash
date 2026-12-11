program ChickenFlash;

{$R *.dres}

uses
  Web,
  WEBLib.Forms,
  uAuthService in 'Source\Domain\Services\uAuthService.pas',
  fLogin in 'Source\Presentation\fLogin.pas' {Form1: TWebForm} {*.html},
  uConfig in 'Source\Infraestructure\uConfig.pas',
  uHttp in 'Source\Infraestructure\uHttp.pas',
  uSession in 'Source\Infraestructure\uSession.pas',
  fDashboard in 'Source\Presentation\fDashboard.pas' {Form2: TWebForm} {*.html},
  uPie in 'Source\Presentation\uPie.pas',
  fInventory in 'Source\Presentation\fInventory.pas' {Form3: TWebForm} {*.html},
  uShell in 'Source\Presentation\uShell.pas',
  uNavegacion in 'Source\Presentation\uNavegacion.pas',
  fAddProduct in 'Source\Presentation\fAddProduct.pas' {Form4: TWebForm} {*.html},
  uInventarioService in 'Source\Domain\Services\uInventarioService.pas',
  uDom in 'Source\Infraestructure\uDom.pas',
  fSecciones in 'Source\Presentation\fSecciones.pas' {Form5: TWebForm} {*.html},
  uVentasService in 'Source\Domain\Services\uVentasService.pas',
  fCobrar in 'Source\Presentation\fCobrar.pas' {Form6: TWebForm} {*.html},
  uTasas in 'Source\Infraestructure\uTasas.pas',
  fTasas in 'Source\Presentation\fTasas.pas' {Form7: TWebForm} {*.html},
  uAjustes in 'Source\Infraestructure\uAjustes.pas',
  fAjustes in 'Source\Presentation\fAjustes.pas' {Form8: TWebForm} {*.html},
  fHistorial in 'Source\Presentation\fHistorial.pas' {Form9: TWebForm} {*.html},
  fConteo in 'Source\Presentation\fConteo.pas' {Form10: TWebForm} {*.html},
  fDeudas in 'Source\Presentation\fDeudas.pas' {Form11: TWebForm} {*.html},
  uDeudasService in 'Source\Domain\Services\uDeudasService.pas',
  fReportes in 'Source\Presentation\fReportes.pas' {Form12: TWebForm} {*.html},
  uReportesService in 'Source\Domain\Services\uReportesService.pas',
  fCaja in 'Source\Presentation\fCaja.pas' {Form13: TWebForm} {*.html},
  uCajaService in 'Source\Domain\Services\uCajaService.pas',
  uOffline in 'Source\Infraestructure\uOffline.pas',
  uSync in 'Source\Infraestructure\uSync.pas',
  uPrecarga in 'Source\Infraestructure\uPrecarga.pas',
  uReLogin in 'Source\Infraestructure\uReLogin.pas',
  uHistorialService in 'Source\Domain\Services\uHistorialService.pas',
  uIds in 'Source\Infraestructure\uIds.pas',
  uClientesService in 'Source\Domain\Services\uClientesService.pas',
  fRegistro in 'Source\Presentation\Store\fRegistro.pas' {Form14: TWebForm} {*.html},
  fDashboardCliente in 'Source\Presentation\Store\fDashboardCliente.pas' {Form15: TWebForm} {*.html},
  uTiendaService in 'Source\Domain\Services\uTiendaService.pas',
  uBeneficiariosService in 'Source\Domain\Services\uBeneficiariosService.pas',
  fBeneficiarios in 'Source\Presentation\Store\fBeneficiarios.pas' {Form16: TWebForm} {*.html},
  uPedidosService in 'Source\Domain\Services\uPedidosService.pas',
  fFinalizarCompra in 'Source\Presentation\Store\fFinalizarCompra.pas' {Form17: TWebForm} {*.html},
  fCuenta in 'Source\Presentation\Store\fCuenta.pas' {Form18: TWebForm} {*.html},
  uCuentaService in 'Source\Domain\Services\uCuentaService.pas',
  fMisOrdenes in 'Source\Presentation\Store\fMisOrdenes.pas' {Form19: TWebForm} {*.html},
  fFaq in 'Source\Presentation\Store\fFaq.pas' {Form20: TWebForm} {*.html},
  uRemesasService in 'Source\Domain\Services\uRemesasService.pas',
  fRemesas in 'Source\Presentation\Store\fRemesas.pas' {Form21: TWebForm} {*.html},
  fAdminPedidos in 'Source\Presentation\fAdminPedidos.pas' {Form22: TWebForm} {*.html},
  uAdminPedidosService in 'Source\Domain\Services\uAdminPedidosService.pas',
  uAjustesService in 'Source\Domain\Services\uAjustesService.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  if TAuthService.HaySesion then
  begin
    if TNavegacion.EsCliente then
    begin
      // sesión de cliente: abre la tienda, sin la barra ni el menú del admin
      TNavegacion.IniciarTienda;
      TNavegacion.IrARuta('tienda', True);
      Application.CreateForm(TForm15, Form15);
  Application.CreateForm(TForm16, Form16);
  Application.CreateForm(TForm17, Form17);
  Application.CreateForm(TForm18, Form18);
  Application.CreateForm(TForm19, Form19);
  Application.CreateForm(TForm20, Form20);
  Application.CreateForm(TForm21, Form21);
  Application.CreateForm(TForm22, Form22);
  end
    else
    begin
      TNavegacion.Iniciar;
      TNavegacion.IrARuta(TNavegacion.RutaActual, True); // normaliza la URL
      if TNavegacion.RutaActual = 'inventario' then
        Application.CreateForm(TForm3, Form3)
      else if TNavegacion.RutaActual = 'agregar' then
        Application.CreateForm(TForm4, Form4)
      else if TNavegacion.RutaActual = 'secciones' then
        Application.CreateForm(TForm5, Form5)
      else
        Application.CreateForm(TForm2, Form2);
    end;
  end
  else
  begin
    window.history.replaceState(nil, '', window.location.pathname + window.location.search);
    Application.CreateForm(TForm1, Form1);
  end;
  Application.Run;
end.
