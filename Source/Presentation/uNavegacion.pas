unit uNavegacion;

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Forms;

type
  TNavegacion = class
  private
    class var FEscuchando: Boolean;
  public
    class procedure Registrar(AForm: TWebForm);
    class procedure IrA(AClase: TWebFormClass);
    class function RutaActual: string; // lee #/ruta (por defecto 'vender')
    class procedure IrARuta(const ARuta: string; AReemplazar: Boolean = False);
    class procedure Iniciar;
    // ---- tienda del cliente ----
    class procedure PonerRol(const ARol: string);   // se llama al iniciar sesión
    class function EsCliente: Boolean;              // True = la sesión es de un cliente
    class procedure IniciarTienda;                  // escucha #/ruta sin la barra del admin
    class procedure IrACliente(AClase: TWebFormClass);   // abre una pantalla del cliente sin la barra del admin
    class procedure IrATienda;                      // abre fDashboardCliente (TForm15)
     class procedure Volver(const ARutaDefecto: string = 'tienda');  // atrás real (igual que Pedidos)
  end;

implementation

uses
  uShell, uAjustes, fDashboard, fInventory, fAddProduct, fSecciones, fCobrar,fMisOrdenes, fFaq,fRemesas,
  fTasas, fAjustes, fHistorial, fConteo, fDeudas,fReportes,fCaja,fAdminPedidos, fDashboardCliente, fBeneficiarios,fFinalizarCompra,fCuenta;

function ClasePorRuta(const ARuta: string): TWebFormClass;
begin
  if ARuta = 'vender' then
    Result := TForm2
  else if ARuta = 'inventario' then
    Result := TForm3
  else if ARuta = 'agregar' then
    Result := TForm4
  else if ARuta = 'secciones' then
    Result := TForm5
  else if ARuta = 'cobrar' then
    Result := TForm6
  else if ARuta = 'tasas' then
    Result := TForm7
  else if ARuta = 'ajustes' then
    Result := TForm8
  else if ARuta = 'historial' then
    Result := TForm9
    else if ARuta = 'conteo' then
    Result := TForm10
  else if ARuta = 'deudas' then
    Result := TForm11
      else if ARuta = 'reportes' then
    Result := TForm12
      else if ARuta = 'caja' then
    Result := TForm13
      else if ARuta = 'pedidos' then
    Result := TForm22
  else
    Result := nil;
end;

function AlCambiarHash(Event: TJSEvent): Boolean;
var
  Clase: TWebFormClass;
begin
  Result := True;

  // un cliente solo ve las pantallas de la tienda: las del admin nunca se abren
  if TNavegacion.EsCliente then
  begin
    if TNavegacion.RutaActual = 'tienda' then
      TNavegacion.IrACliente(TForm15)
    else if TNavegacion.RutaActual = 'beneficiarios' then
      TNavegacion.IrACliente(TForm16)
    else if TNavegacion.RutaActual = 'finalizar' then
      TNavegacion.IrACliente(TForm17)
        else if TNavegacion.RutaActual = 'cuenta' then
      TNavegacion.IrACliente(TForm18)
          else if TNavegacion.RutaActual = 'ordenes' then
      TNavegacion.IrACliente(TForm19)
      else if TNavegacion.RutaActual = 'faq' then
      TNavegacion.IrACliente(TForm20)
          else if TNavegacion.RutaActual = 'remesas' then
      TNavegacion.IrACliente(TForm21);
    Exit;
  end;

  Clase := ClasePorRuta(TNavegacion.RutaActual);
  if Clase <> nil then
    TNavegacion.IrA(Clase);
  // el formulario nuevo marca su pestaña en WebFormCreate
end;

class procedure TNavegacion.Registrar(AForm: TWebForm);
begin
  TShell.Actual := AForm;
end;

class function TNavegacion.RutaActual: string;
var
  H: string;
begin
  H := window.location.hash;
  if Copy(H, 1, 2) = '#/' then
    Result := Copy(H, 3, 50)
  else
    Result := 'vender';
end;

class procedure TNavegacion.IrARuta(const ARuta: string; AReemplazar: Boolean);
begin
  if AReemplazar then
    window.history.replaceState(nil, '', '#/' + ARuta)
    // no añade historial ni dispara hashchange
  else
    window.location.hash := '/' + ARuta; // añade historial y dispara hashchange
end;

class procedure TNavegacion.IrA(AClase: TWebFormClass);
var
  Anterior: TWebForm;

  procedure AlCrear(AForm: TObject);
  begin
    if Anterior <> nil then
      Anterior.Free;
    TShell.Activar(TShell.Destino);
    TShell.PonerInicial;
  end;

begin
  if (TShell.Actual <> nil) and (TShell.Actual.ClassType = AClase) then
    Exit;
  Anterior := TShell.Actual;
  TShell.Actual := AClase.CreateNew(@AlCrear);
end;

class procedure TNavegacion.Iniciar;
begin
  TAjustes.Aplicar; // aplica el tema guardado en Ajustes
  TShell.AlNavegar := procedure(const Destino: string)
    begin
      if ClasePorRuta(Destino) <> nil then
        IrARuta(Destino)
      else
        console.log('Pantalla pendiente: ' + Destino);
      // caja, historial, tasas...
    end;

  if not FEscuchando then
  begin
    FEscuchando := True;
    window.addEventListener('hashchange', @AlCambiarHash);
  end;

  TShell.Iniciar;
end;

{ ---------- tienda del cliente ---------- }

// El rol se guarda en el equipo para saber qué pantalla abrir al recargar la página.
// Se vuelve a escribir en cada inicio de sesión, así nunca queda el de otro usuario.
class procedure TNavegacion.PonerRol(const ARol: string);
begin
  window.localStorage.setItem('cf:rol', ARol);
end;

class function TNavegacion.EsCliente: Boolean;
begin
  asm
    Result = localStorage.getItem('cf:rol') === 'cliente';
  end;
end;

// No llama a TShell.Iniciar: la barra inferior y el menú "Más" son del admin
class procedure TNavegacion.IniciarTienda;
begin
  if not FEscuchando then
  begin
    FEscuchando := True;
    window.addEventListener('hashchange', @AlCambiarHash);
  end;
end;

class procedure TNavegacion.IrACliente(AClase: TWebFormClass);
var
  Anterior: TWebForm;

  procedure AlCrear(AForm: TObject);
  begin
    if Anterior <> nil then
      Anterior.Free;
  end;

begin
  if (TShell.Actual <> nil) and (TShell.Actual.ClassType = AClase) then
    Exit;
  Anterior := TShell.Actual;
  TShell.Actual := AClase.CreateNew(@AlCrear);
end;

class procedure TNavegacion.IrATienda;
begin
  IrACliente(TForm15);
end;

// Vuelve a la pantalla anterior (igual que el botón atrás de Pedidos).
// Si no hay pantalla anterior (pestaña nueva), va a ARutaDefecto.
class procedure TNavegacion.Volver(const ARutaDefecto: string);
var
  Ruta: string;
begin
  Ruta := ARutaDefecto;
  asm
    if (window.history.length > 1) { window.history.back(); }
    else { window.location.hash = '/' + Ruta; }
  end;
end;
end.
