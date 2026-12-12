unit fDashboardCliente;

// Tienda del cliente (ruta #/tienda). HTML: fDashboardCliente.html. Estilos: tienda.css (prefijo tc-).
// Lee  obtener_productos_tienda y la tabla carteles (uTiendaService).
// El carrito vive en el equipo ('cf:tienda_cart', 'cf:tienda_jabas'): sumar y quitar no toca la BD.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs, WEBLib.WebCtrls, uInventarioService, uTiendaService,
  Vcl.StdCtrls, WEBLib.StdCtrls, Vcl.Controls;

type
  TForm15 = class(TWebForm)
    ccMenuInicial: TWebHTMLDiv;
    ccCtWa: TWebHTMLSpan;
    ccGrid: TWebHTMLDiv;
    ccBuscar: TWebEdit;
    ccRail: TWebHTMLDiv;
    ccFiltros: TWebHTMLDiv;
    ccVisorFoto: TWebHTMLDiv;
    ccPie: TWebHTMLDiv;
    ccCdLista: TWebHTMLDiv;
    ccTrack: TWebHTMLDiv;
    ccInfo: TWebHTMLDiv;
    ccCdPie: TWebHTMLDiv;
    ccRoot: TWebHTMLDiv;
    ccCtDir: TWebHTMLSpan;
    ccTitulo: TWebLabel;
    ccCats: TWebHTMLDiv;
    ccVisor: TWebHTMLDiv;
    ccMsg: TWebMemo;
    ccToast: TWebHTMLDiv;
    ccFondo: TWebHTMLDiv;
    ccVisorDetalle: TWebHTMLSpan;
    ccCdHint: TWebHTMLDiv;
    ccMenuDeseos: TWebHTMLSpan;
    ccCtHor: TWebHTMLSpan;
    ccDots: TWebHTMLDiv;
    ccCnt: TWebHTMLSpan;                       // ElementID = ccRoot
    procedure WebFormCreate(Sender: TObject);
  private
    FSecciones: array of TSeccion;
    FProductos: array of TProducto;
    FQ: array of Double;                       // cantidad en el carrito (mismo orden que FProductos)
    FJabas: array of TJaba;                    // jabas disponibles (sin vender) de todos los productos
    FJabaSel: array of Boolean;                // jaba elegida para el carrito (mismo orden que FJabas)
    FSeccionId: Integer;                       // 0 = todos, -1 = lista de deseos
    FBusqueda: string;
    FTop: TEnteros;                            // ids de "Más vendidos"
    FAjustes: TJSObject;                       // tienda_ajustes (contacto, sobre nosotros)
    [async]
    procedure Cargar;
    [async]
    procedure CargarTop;
    [async]
    procedure CargarCarteles;
    function IndiceDe(Id: Integer): Integer;
    function TonoDe(SeccionId: Integer): Integer;
    function TieneJabas(ProductoId: Integer): Boolean;
    function IndiceJaba(Id: Integer): Integer;
    procedure RecalcularJabas(ProductoId: Integer);
    procedure LimpiarJabas(ProductoId: Integer);
    procedure AlternarJaba(Id: Integer);
    procedure ElegirJaba(ProductoId, Clave: Integer);
    procedure PonerJabas(Card: TJSElement; ProductoId: Integer);
    procedure RestaurarJabas;
    procedure GuardarCarrito;
    procedure RestaurarCarrito;
    function Ajuste(const Clave, Defecto: string): string;
    function RemesasOff: Boolean;
    procedure AplicarRemesas;
    function CrearTarjeta(i: Integer): TJSElement;
    procedure PonerControl(Card: TJSElement; i: Integer);
    procedure RefrescarTarjetas(Id: Integer);
    procedure RefrescarDeseo(Id: Integer);
    procedure PintarTop;
    procedure PintarResumen;
    procedure Info(const Clave: string);
    procedure CerrarModal(const Cual: string);
    procedure EnviarWhatsApp;
    procedure PintarCarteles(RC: TResultadoCarteles);
    procedure PintarFiltros;
    procedure PintarProductos;
    procedure PintarCarrito;
    procedure Repintar;
    procedure Accionar(Id: Integer; const Accion: string);
    procedure Vaciar;
    procedure AlternarDeseo(Id: Integer);
    procedure Zoom(Id: Integer);
    procedure FiltrarSeccion(Id: Integer);
    procedure Buscar(const Texto: string);
    procedure Menu(Abrir: Boolean);
    procedure Ir(const Ruta: string);
    procedure Pagar;
  end;

var
  Form15: TForm15;

implementation

uses
  uShell, uSession, uDom, uNavegacion, uPie;

{$R *.dfm}

const
  // rutas que ya existen; las demás muestran "Próximamente"
  RUTAS_ACTIVAS = ',tienda,beneficiarios,cuenta,ordenes,faq,remesas,';

{ ---------- utilidades ---------- }

function Por(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function R2(V: Double): Double;
begin
  Result := Round(V * 100) / 100;
end;

function Normalizar(const S: string): string;
begin
  asm
    Result = String(S).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  end;
end;

function PrimerNombre(const S: string): string;
begin
  asm
    Result = String(S).trim().split(/\s+/)[0] || '';
  end;
end;

function UnidadDe(P: TProducto): string;
begin
  if P.TipoVenta = 'paquete_peso' then Result := 'paq'
  else if P.TipoVenta = 'unidad' then Result := 'u'
  else Result := 'lb';
end;

function DetalleDe(P: TProducto): string;
begin
  if P.TipoVenta = 'paquete_peso' then
    Result := 'Paquete ' + Numero(P.LibrasPorPaquete, 3) + ' lb'
  else if P.TipoVenta = 'unidad' then
    Result := 'Por unidad'
  else
    Result := 'Por libra';
end;

// libras de 0.5 en 0.5; paquetes y unidades de 1 en 1
function Paso(P: TProducto): Double;
begin
  if P.TipoVenta = 'peso' then Result := 0.5 else Result := 1;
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
    var t = document.getElementById('ccToast');
    if (t) {
      t.textContent = Msg; t.hidden = false;
      clearTimeout(window.CFTcToast);
      window.CFTcToast = setTimeout(function () { t.hidden = true; }, 1800);
    }
  end;
end;

// Bloquea el scroll de la página mientras hay un modal o el menú abierto:
// 1) pone overflow:hidden al documento y a cualquier contenedor con scroll que envuelva la pantalla,
// 2) bloquea rueda, dedo y teclado fuera del modal/menú (dentro, solo se mueve si ese contenido desliza).
procedure BloquearScroll(Bloquear: Boolean);
begin
  asm
    var root = document.getElementById('ccRoot');
    // devuelve cada scroll a donde estaba (el navegador lo puede reiniciar al cambiar el overflow)
    var restaurar = function (lista, y) {
      var f = function () {
        (lista || []).forEach(function (o) { if (o.e.scrollTop !== o.t) { o.e.scrollTop = o.t; } });
        if ((window.pageYOffset || 0) !== y) { window.scrollTo(0, y); }
      };
      f();
      requestAnimationFrame(f);
      setTimeout(f, 60);
    };
    if (Bloquear && !window.CFLockOn) {
      window.CFLockOn = true;
      window.CFLockEls = [];
      window.CFLockY = window.pageYOffset || document.documentElement.scrollTop || 0;
      if (document.activeElement && document.activeElement !== document.body && document.activeElement.blur) {
        document.activeElement.blur();   // un foco arriba también haría saltar la página
      }
      var el = root;
      while (el && el.nodeType === 1) {
        var oy = getComputedStyle(el).overflowY;
        if (el === document.documentElement || el === document.body || oy === 'auto' || oy === 'scroll') {
          window.CFLockEls.push({ e: el, p: el.style.overflow, t: el.scrollTop });
          el.style.setProperty('overflow', 'hidden', 'important');
        }
        el = el.parentElement;
      }
      document.documentElement.classList.add('tc-lock');
      document.body.classList.add('tc-lock');
      window.CFLockFn = function (ev) {
        var box = ev.target && ev.target.closest ? ev.target.closest('.tc-modal, .tc-drawer') : null;
        var ok = false;
        if (box) {
          var n = ev.target;
          while (n && n.nodeType === 1) {
            var o = getComputedStyle(n).overflowY;
            if ((o === 'auto' || o === 'scroll') && n.scrollHeight > n.clientHeight + 1) { ok = true; break; }
            if (n === box) { break; }
            n = n.parentElement;
          }
        }
        if (!ok) { ev.preventDefault(); }
      };
      window.CFLockKey = function (ev) {
        var t = ev.target;
        var teclas = [' ', 'PageDown', 'PageUp', 'Home', 'End', 'ArrowUp', 'ArrowDown'];
        if (teclas.indexOf(ev.key) >= 0 && !(t && t.closest && t.closest('textarea, input'))) { ev.preventDefault(); }
      };
      document.addEventListener('wheel', window.CFLockFn, { passive: false });
      document.addEventListener('touchmove', window.CFLockFn, { passive: false });
      document.addEventListener('keydown', window.CFLockKey);
      restaurar(window.CFLockEls, window.CFLockY);
    }
    else if (!Bloquear && window.CFLockOn) {
      window.CFLockOn = false;
      var lista = window.CFLockEls || [];
      var y = window.CFLockY || 0;
      lista.forEach(function (o) {
        o.e.style.removeProperty('overflow');
        if (o.p) { o.e.style.overflow = o.p; }
      });
      window.CFLockEls = [];
      document.documentElement.classList.remove('tc-lock');
      document.body.classList.remove('tc-lock');
      document.removeEventListener('wheel', window.CFLockFn, { passive: false });
      document.removeEventListener('touchmove', window.CFLockFn, { passive: false });
      document.removeEventListener('keydown', window.CFLockKey);
      restaurar(lista, y);
    }
  end;
end;

function SoloDigitos(const S: string): string;
begin
  asm
    Result = String(S).replace(/\D/g, '');
  end;
end;

procedure Ocultar(const Id: string; Valor: Boolean);
begin
  asm
    var e = document.getElementById(Id);
    if (e) { e.hidden = Valor; }
  end;
end;

// texto del admin -> HTML seguro con saltos de línea
function ATextoHtml(const S: string): string;
begin
  asm
    Result = String(S).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\n/g, '<br>');
  end;
end;

function SonNexo(const T: string): Boolean;
begin
  asm
    Result = /^nexo\s*familiar$/i.test(String(T).trim());
  end;
end;

{ lista de deseos: guardada en el equipo ('cf:tienda_deseos', se borra al cerrar sesión) }

function EsDeseo(Id: Integer): Boolean;
begin
  asm
    var a = [];
    try { a = JSON.parse(localStorage.getItem('cf:tienda_deseos') || '[]'); } catch (e) { a = []; }
    Result = Array.isArray(a) && a.indexOf(Id) >= 0;
  end;
end;

function CuentaDeseos: Integer;
begin
  asm
    var a = [];
    try { a = JSON.parse(localStorage.getItem('cf:tienda_deseos') || '[]'); } catch (e) { a = []; }
    Result = Array.isArray(a) ? a.length : 0;
  end;
end;

// devuelve True si quedó marcado como deseo
function CambiarDeseo(Id: Integer): Boolean;
begin
  asm
    var a = [];
    try { a = JSON.parse(localStorage.getItem('cf:tienda_deseos') || '[]'); } catch (e) { a = []; }
    if (!Array.isArray(a)) { a = []; }
    var k = a.indexOf(Id);
    if (k >= 0) { a.splice(k, 1); } else { a.push(Id); }
    try { localStorage.setItem('cf:tienda_deseos', JSON.stringify(a)); } catch (e) { }
    Result = k < 0;
  end;
end;

// La foto aparece cuando carga; si falla se queda el ícono
procedure PonerFoto(Ph: TJSElement; const Url: string);
begin
  asm
    var img = Ph.querySelector('.tc-foto');
    if (img && Url) {
      img.addEventListener('load', function () { img.removeAttribute('hidden'); });
      img.addEventListener('error', function () { img.setAttribute('hidden', ''); });
      img.setAttribute('src', Url);
    }
  end;
end;

// Cambia solo cada Segundos; se pausa al tocar o con la pestaña oculta; se apaga sola al salir de la pantalla.
// Al cambiar el tamaño de la ventana vuelve a centrar el cartel actual.
procedure IniciarCarrusel(Segundos: Integer);
begin
  asm
    if (window.CFCarTimer) { clearInterval(window.CFCarTimer); window.CFCarTimer = null; }
    if (window.CFCarResize) { window.removeEventListener('resize', window.CFCarResize); window.CFCarResize = null; }
    var t = document.getElementById('ccTrack'), d = document.getElementById('ccDots');
    if (t && d) {
      var pausa = false, cur = 0, enResize = false, tmr = null;
      var actual = function () { return Math.round(t.scrollLeft / Math.max(1, t.clientWidth + 10)); };
      var ir = function (i) {
        var n = t.children.length;
        if (n) { cur = (i + n) % n; t.scrollTo({ left: cur * (t.clientWidth + 10), behavior: 'smooth' }); }
      };
      t.addEventListener('scroll', function () {
        if (enResize) { return; }
        cur = actual();
        d.querySelectorAll('.tc-dot').forEach(function (x, k) { x.classList.toggle('on', k === cur); });
      }, { passive: true });
      window.CFCarResize = function () {
        var tt = document.getElementById('ccTrack');
        if (!tt) { return; }
        enResize = true;
        tt.scrollTo({ left: cur * (tt.clientWidth + 10), behavior: 'auto' });
        clearTimeout(tmr);
        tmr = setTimeout(function () { enResize = false; }, 200);
      };
      window.addEventListener('resize', window.CFCarResize);
      ['touchstart', 'pointerdown'].forEach(function (ev) { t.addEventListener(ev, function () { pausa = true; }, { passive: true }); });
      ['touchend', 'pointerup', 'pointercancel'].forEach(function (ev) { t.addEventListener(ev, function () { pausa = false; }, { passive: true }); });
      d.addEventListener('click', function (e) {
        var b = e.target.closest('[data-slide]');
        if (b) { ir(Number(b.getAttribute('data-slide'))); }
      });
      if (t.children.length > 1) {
        window.CFCarTimer = setInterval(function () {
          if (!document.getElementById('ccTrack')) { clearInterval(window.CFCarTimer); window.CFCarTimer = null; return; }
          if (!document.hidden && !pausa) { ir(cur + 1); }
        }, Segundos * 1000);
      }
    }
  end;
end;

// En PC la rueda del ratón desplaza de lado las secciones y "Más vendidos" (al llegar al borde sigue la página)
procedure RuedaHorizontal(const Id: string);
begin
  asm
    var e = document.getElementById(Id);
    if (e) {
      e.addEventListener('wheel', function (ev) {
        var max = e.scrollWidth - e.clientWidth;
        if (Math.abs(ev.deltaY) > Math.abs(ev.deltaX) && max > 0 &&
            ((ev.deltaY > 0 && e.scrollLeft < max - 1) || (ev.deltaY < 0 && e.scrollLeft > 0))) {
          e.scrollLeft += ev.deltaY;
          ev.preventDefault();
        }
      }, { passive: false });
    }
  end;
end;

{ ---------- eventos del HTML (se crean por código) ---------- }

function AlClicTienda(Event: TJSEvent): Boolean;
var
  El, Fila: TJSElement;
  F: TForm15;
  Ac: string;
  Id: Integer;
begin
  Result := True;
  if not (TShell.Actual is TForm15) then Exit;
  F := TForm15(TShell.Actual);

  // un clic fuera del carrito desplegable lo cierra
  asm
    var cd = document.getElementById('ccCartDrop'), tg = Event.target;
    if (cd && !cd.hidden && !tg.closest('#ccCartDrop') && !tg.closest('[data-ac="carrito"]')) { cd.hidden = true; }
  end;

  El := Ancestro(TJSElement(Event.target), '[data-ac]');
  if El = nil then Exit;
  Ac := string(El.getAttribute('data-ac'));

  Fila := Ancestro(El, '[data-id]');
  if Fila <> nil then
    Id := StrToIntDef(string(Fila.getAttribute('data-id')), 0)
  else
    Id := 0;

  if (Ac = 'mas') or (Ac = 'menos') or (Ac = 'quitar') then F.Accionar(Id, Ac)
  else if Ac = 'jaba' then F.ElegirJaba(Id, StrToIntDef(string(El.getAttribute('data-jabaw')), 0))
  else if Ac = 'jabaquitar' then F.AlternarJaba(StrToIntDef(string(El.getAttribute('data-jabaid')), 0))
  else if Ac = 'deseo' then F.AlternarDeseo(Id)
  else if Ac = 'zoom' then F.Zoom(Id)
  else if Ac = 'seccion' then F.FiltrarSeccion(StrToIntDef(string(El.getAttribute('data-seccion')), 0))
  else if Ac = 'vaciar' then F.Vaciar
  else if Ac = 'pagar' then F.Pagar
  else if Ac = 'carrito' then
  begin
    F.Menu(False);
    asm
      var cd = document.getElementById('ccCartDrop');
      if (cd) { cd.hidden = !cd.hidden; }
    end;
  end
  else if Ac = 'menu' then F.Menu(True)
  else if Ac = 'cerrar' then F.Menu(False)
  else if Ac = 'ir' then F.Ir(string(El.getAttribute('data-ruta')))
  else if Ac = 'inicio' then begin F.Menu(False); F.FiltrarSeccion(0); end
  else if Ac = 'deseos' then begin F.Menu(False); F.FiltrarSeccion(-1); end
  else if Ac = 'pronto' then begin F.Menu(False); Aviso('Próximamente'); end
  else if Ac = 'info' then F.Info(string(El.getAttribute('data-info')))
  else if Ac = 'cerrarinfo' then F.CerrarModal('info')
  else if (Ac = 'fondoinfo') and (El = TJSElement(Event.target)) then F.CerrarModal('info')
  else if Ac = 'enviarwa' then F.EnviarWhatsApp
  else if Ac = 'salir' then TShell.CerrarSesion
  else if Ac = 'cerrarvisor' then F.CerrarModal('visor')
  else if (Ac = 'fondovisor') and (El = TJSElement(Event.target)) then F.CerrarModal('visor');
end;

function AlEscribirTienda(Event: TJSEvent): Boolean;
var
  Inp: TJSElement;
begin
  Result := True;
  if not (TShell.Actual is TForm15) then Exit;
  Inp := Ancestro(TJSElement(Event.target), '#ccBuscar');
  if Inp = nil then Exit;
  TForm15(TShell.Actual).Buscar(string(TJSHTMLInputElement(Inp).value));
end;

{ ---------- pantalla ---------- }

procedure TForm15.WebFormCreate(Sender: TObject);
var
  Nombre: string;
begin
  Nombre := TSession.UserName;
  if Trim(Nombre) <> '' then
  begin
    Por('ccSaludo').textContent := 'Hola, ' + PrimerNombre(Nombre);
    Por('ccMenuNombre').textContent := Nombre;
    Por('ccMenuInicial').textContent := UpperCase(Copy(Trim(Nombre), 1, 1));
  end;
  asm
    document.body.classList.add('tc-body');   // fondo oscuro en toda la página
  end;
  Por('ccBuscar').setAttribute('placeholder', 'Buscar productos...');
  PonerPie('ccPie');                // el mismo pie del login y del registro
  RuedaHorizontal('ccFiltros');
  RuedaHorizontal('ccRail');
  TShell.Actual := Self;            // la barra inferior del admin no aplica al cliente

  ccRoot.ElementHandle.addEventListener('click', @AlClicTienda);
  ccRoot.ElementHandle.addEventListener('input', @AlEscribirTienda);
  if TNavegacion.RutaActual <> 'tienda' then
    TNavegacion.IrARuta('tienda', True);
  Cargar;
    // quitar el foco automático del buscador (en celular abre el teclado solo)
  asm
    var quitarFoco = function () {
      var a = document.activeElement;
      if (a && a.id === 'ccBuscar') { a.blur(); }
    };
    setTimeout(quitarFoco, 0);
    setTimeout(quitarFoco, 300);
  end;
end;

procedure TForm15.Cargar;
var
  RS: TResultadoSecciones;
  RP: TResultadoProductos;
  RJ: TResultadoJabas;
  i: Integer;
begin
  Por('ccGrid').innerHTML := '<div class="tc-vacio">Cargando productos...</div>';
  CargarCarteles;                              // en paralelo: no se espera

  RS := await(TResultadoSecciones, TTiendaService.CargarSecciones);
  if TShell.Actual <> Self then Exit;
  if not RS.Ok then
  begin
    Por('ccGrid').innerHTML := '<div class="tc-vacio">' + Esc(RS.Error) + '</div>';
    Exit;
  end;
  RP := await(TResultadoProductos, TTiendaService.CargarProductos);
  if TShell.Actual <> Self then Exit;
  if not RP.Ok then
  begin
    Por('ccGrid').innerHTML := '<div class="tc-vacio">' + Esc(RP.Error) + '</div>';
    Exit;
  end;

  // jabas disponibles (si falla, los productos se venden por libra normal)
    RJ := await(TResultadoJabas, TTiendaService.CargarJabas);
  if TShell.Actual <> Self then Exit;

  FSecciones := RS.Items;
  FProductos := RP.Items;
  SetLength(FQ, Length(FProductos));
  for i := 0 to High(FQ) do
    FQ[i] := 0;

  if RJ.Ok then
    FJabas := RJ.Items
  else
    SetLength(FJabas, 0);
  SetLength(FJabaSel, Length(FJabas));
  for i := 0 to High(FJabaSel) do
    FJabaSel[i] := False;

  FSeccionId := 0;
  RestaurarCarrito;
  RestaurarJabas;
  PintarFiltros;
  Repintar;
  CargarTop;
end;

procedure TForm15.CargarTop;
var
  RT: TResultadoTop;
begin
  RT := await(TResultadoTop, TTiendaService.CargarTop);
  if TShell.Actual <> Self then Exit;
  if RT.Ok then
  begin
    FTop := RT.Ids;
    PintarTop;
  end;
end;

procedure TForm15.CargarCarteles;
var
  RC: TResultadoCarteles;
begin
  RC := await(TResultadoCarteles, TTiendaService.CargarCarteles);
  if TShell.Actual <> Self then Exit;
  if RC.Ok then
  begin
    FAjustes := RC.Ajustes;
    PintarCarteles(RC);
    AplicarRemesas;
  end;
end;

function TForm15.IndiceDe(Id: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FProductos) do
    if FProductos[i].Id = Id then
    begin
      Result := i;
      Exit;
    end;
end;

// Cada sección toma uno de 4 tonos para las fotos sin imagen
function TForm15.TonoDe(SeccionId: Integer): Integer;
var
  i: Integer;
begin
  Result := 1;
  for i := 0 to High(FSecciones) do
    if FSecciones[i].Id = SeccionId then
    begin
      Result := (i mod 4) + 1;
      Exit;
    end;
end;

{ ---------- jabas ---------- }

function TForm15.TieneJabas(ProductoId: Integer): Boolean;
var
  j: Integer;
begin
  Result := False;
  for j := 0 to High(FJabas) do
    if FJabas[j].ProductoId = ProductoId then
    begin
      Result := True;
      Exit;
    end;
end;

function TForm15.IndiceJaba(Id: Integer): Integer;
var
  j: Integer;
begin
  Result := -1;
  for j := 0 to High(FJabas) do
    if FJabas[j].Id = Id then
    begin
      Result := j;
      Exit;
    end;
end;

// La cantidad del producto es la suma de los pesos de las jabas elegidas
procedure TForm15.RecalcularJabas(ProductoId: Integer);
var
  j, k: Integer;
  Suma: Double;
begin
  k := IndiceDe(ProductoId);
  if k < 0 then Exit;
  Suma := 0;
  for j := 0 to High(FJabas) do
    if (FJabas[j].ProductoId = ProductoId) and FJabaSel[j] then
      Suma := Suma + FJabas[j].Peso;
  FQ[k] := Round(Suma * 1000) / 1000;
end;

// ProductoId = 0: todas
procedure TForm15.LimpiarJabas(ProductoId: Integer);
var
  j, k: Integer;
begin
  for j := 0 to High(FJabas) do
    if (ProductoId = 0) or (FJabas[j].ProductoId = ProductoId) then
    begin
      FJabaSel[j] := False;
      k := IndiceDe(FJabas[j].ProductoId);
      if k >= 0 then FQ[k] := 0;
    end;
end;

// Quita (o pone) una jaba concreta
procedure TForm15.AlternarJaba(Id: Integer);
var
  j: Integer;
begin
  j := IndiceJaba(Id);
  if j < 0 then Exit;
  FJabaSel[j] := not FJabaSel[j];
  RecalcularJabas(FJabas[j].ProductoId);
  RefrescarTarjetas(FJabas[j].ProductoId);
  PintarCarrito;
  GuardarCarrito;
end;

// Agrega al carrito la primera jaba libre de ese peso (Clave = peso x 1000)
procedure TForm15.ElegirJaba(ProductoId, Clave: Integer);
var
  j: Integer;
begin
  for j := 0 to High(FJabas) do
    if (FJabas[j].ProductoId = ProductoId) and (not FJabaSel[j])
      and (Round(FJabas[j].Peso * 1000) = Clave) then
    begin
      FJabaSel[j] := True;
      RecalcularJabas(ProductoId);
      RefrescarTarjetas(ProductoId);
      PintarCarrito;
      GuardarCarrito;
      Aviso('Agregado al carrito');
      Exit;
    end;
end;

// Chips de la tarjeta: primero las jabas ya en el carrito (tocar = quitar),
// luego un chip por peso disponible con cuántas quedan. Se ven 4 y el resto en scroll.
procedure TForm15.PonerJabas(Card: TJSElement; ProductoId: Integer);
var
  Ctl: TJSElement;
  Claves, Cuentas: array of Integer;
  j, k, n, Clave, Hallado, Tmp: Integer;
  Html, Texto: string;
begin
  Ctl := Card.querySelector('.tc-ctl');
  if Ctl = nil then Exit;

  SetLength(Claves, 0);
  SetLength(Cuentas, 0);
  for j := 0 to High(FJabas) do
  begin
    if (FJabas[j].ProductoId <> ProductoId) or FJabaSel[j] then Continue;
    Clave := Round(FJabas[j].Peso * 1000);
    Hallado := -1;
    for k := 0 to High(Claves) do
      if Claves[k] = Clave then Hallado := k;
    if Hallado < 0 then
    begin
      SetLength(Claves, Length(Claves) + 1);
      SetLength(Cuentas, Length(Cuentas) + 1);
      Hallado := High(Claves);
      Claves[Hallado] := Clave;
      Cuentas[Hallado] := 0;
    end;
    Inc(Cuentas[Hallado]);
  end;

  // de menor a mayor peso
  for n := 0 to High(Claves) - 1 do
    for k := 0 to High(Claves) - 1 - n do
      if Claves[k] > Claves[k + 1] then
      begin
        Tmp := Claves[k]; Claves[k] := Claves[k + 1]; Claves[k + 1] := Tmp;
        Tmp := Cuentas[k]; Cuentas[k] := Cuentas[k + 1]; Cuentas[k + 1] := Tmp;
      end;

  // 2 columnas, alto para 2 filas (4 chips); si hay más, se desliza
  Html := '<div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:6px;'
    + 'max-height:84px;overflow-y:auto;align-content:start;margin-top:8px">';

  // jabas ya en el carrito
  for j := 0 to High(FJabas) do
    if (FJabas[j].ProductoId = ProductoId) and FJabaSel[j] then
      Html := Html + '<button class="tc-chip on" type="button" data-ac="jabaquitar" data-jabaid="'
        + IntToStr(FJabas[j].Id) + '">' + Numero(FJabas[j].Peso, 3) + ' lb &#10005;</button>';

  // jabas disponibles por peso
  for k := 0 to High(Claves) do
  begin
    Texto := Numero(Claves[k] / 1000, 3) + ' lb';
    if Cuentas[k] > 1 then
      Texto := Texto + ' &times;' + IntToStr(Cuentas[k]);
    Html := Html + '<button class="tc-chip" type="button" data-ac="jaba" data-jabaw="'
      + IntToStr(Claves[k]) + '">' + Texto + '</button>';
  end;
  Html := Html + '</div>';
  Ctl.innerHTML := Html;
end;

// Recupera las jabas elegidas guardadas en el equipo
procedure TForm15.RestaurarJabas;
var
  Txt: string;
  A: TJSArray;
  j, m: Integer;
begin
  Txt := string(window.localStorage.getItem('cf:tienda_jabas'));
  if (Txt = '') or (Txt = 'null') then Exit;
  try
    A := TJSArray(TJSJSON.parse(Txt));
    for j := 0 to A.length - 1 do
    begin
      m := IndiceJaba(Integer(A[j]));
      if m >= 0 then FJabaSel[m] := True;
    end;
    for j := 0 to High(FJabas) do
      if FJabaSel[j] then RecalcularJabas(FJabas[j].ProductoId);
  except
  end;
end;

{ ---------- carrito (en el equipo) ---------- }

procedure TForm15.GuardarCarrito;
var
  O: TJSObject;
  A: TJSArray;
  i, j: Integer;
begin
  O := TJSObject.new;
  for i := 0 to High(FProductos) do
    if (FQ[i] > 0) and (not TieneJabas(FProductos[i].Id)) then
      O[IntToStr(FProductos[i].Id)] := FQ[i];
  window.localStorage.setItem('cf:tienda_cart', TJSJSON.stringify(O));

  A := TJSArray.new;
  for j := 0 to High(FJabas) do
    if FJabaSel[j] then A.push(FJabas[j].Id);
  window.localStorage.setItem('cf:tienda_jabas', TJSJSON.stringify(A));
end;

// Recupera el carrito guardado; si un producto ya no existe o tiene menos stock, se ajusta
procedure TForm15.RestaurarCarrito;
var
  Txt: string;
  O: TJSObject;
  i: Integer;
  V: Double;
begin
  Txt := string(window.localStorage.getItem('cf:tienda_cart'));
  if (Txt = '') or (Txt = 'null') then Exit;
  try
    O := TJSObject(TJSJSON.parse(Txt));
    for i := 0 to High(FProductos) do
      if (not TieneJabas(FProductos[i].Id)) and
         (not isUndefined(O[IntToStr(FProductos[i].Id)])) then
      begin
        V := Double(O[IntToStr(FProductos[i].Id)]);
        if V > FProductos[i].Stock then V := FProductos[i].Stock;
        if V > 0 then FQ[i] := V;
      end;
  except
  end;
end;

procedure TForm15.Accionar(Id: Integer; const Accion: string);
var
  i: Integer;
  V: Double;
begin
  i := IndiceDe(Id);
  if i < 0 then Exit;

  // productos con jabas: lo único que se hace aquí es quitarlos
  if TieneJabas(Id) then
  begin
    if Accion = 'quitar' then
    begin
      LimpiarJabas(Id);
      Aviso('Producto quitado');
      RefrescarTarjetas(Id);
      PintarCarrito;
      GuardarCarrito;
    end;
    Exit;
  end;

  if Accion = 'mas' then
  begin
    V := R2(FQ[i] + Paso(FProductos[i]));
    if V > FProductos[i].Stock then
    begin
      V := FProductos[i].Stock;
      Aviso('Solo quedan ' + Numero(V, 2) + ' ' + UnidadDe(FProductos[i]));
    end
    else if FQ[i] = 0 then
      Aviso('Agregado al carrito');
    FQ[i] := V;
  end
  else if Accion = 'menos' then
  begin
    V := R2(FQ[i] - Paso(FProductos[i]));
    if V < 0 then V := 0;
    FQ[i] := V;
  end
  else if Accion = 'quitar' then
  begin
    FQ[i] := 0;
    Aviso('Producto quitado');
  end;
  RefrescarTarjetas(Id);
  PintarCarrito;
  GuardarCarrito;
end;

procedure TForm15.Vaciar;
var
  i: Integer;
begin
  for i := 0 to High(FQ) do
    FQ[i] := 0;
  LimpiarJabas(0);
  RefrescarTarjetas(0);
  PintarCarrito;
  GuardarCarrito;
  Aviso('Carrito vaciado');
end;

procedure TForm15.Pagar;
var
  i, j: Integer;
  Items: TJSArray;
  A: TJSArray;
  It, Obj: TJSObject;
begin
  Items := TJSArray.new;
  for i := 0 to High(FQ) do
    if FQ[i] > 0 then
    begin
      It := TJSObject.new;
      It['id'] := FProductos[i].Id;
      It['nombre'] := FProductos[i].Nombre;
      It['unidad'] := UnidadDe(FProductos[i]);   // 'lb' | 'paq' | 'u'
      It['cantidad'] := FQ[i];
      It['precio'] := FProductos[i].Precio;
      if TieneJabas(FProductos[i].Id) then
      begin
        A := TJSArray.new;
        for j := 0 to High(FJabas) do
          if FJabaSel[j] and (FJabas[j].ProductoId = FProductos[i].Id) then
            A.push(FJabas[j].Id);
        It['jabas'] := A;
      end;
      Items.push(It);
    end;
  if Items.length = 0 then Exit;

  Obj := TJSObject.new;
  Obj['items'] := Items;
  window.sessionStorage.setItem('carrito', TJSJSON.stringify(Obj));
  GuardarCarrito;
  Por('ccCartDrop').setAttribute('hidden', '');
  TNavegacion.IrARuta('finalizar');
end;

{ ---------- deseos, visor, menú ---------- }

procedure TForm15.AlternarDeseo(Id: Integer);
begin
  if CambiarDeseo(Id) then
    Aviso('Guardado en lista de deseos')
  else
    Aviso('Quitado de deseos');
  if FSeccionId = -1 then
    Repintar                       // en la lista de deseos la tarjeta debe salir
  else
  begin
    RefrescarDeseo(Id);
    PintarCarrito;
  end;
end;

procedure TForm15.Zoom(Id: Integer);
var
  i: Integer;
  P: TProducto;
begin
  i := IndiceDe(Id);
  if i < 0 then Exit;
  P := FProductos[i];
  Por('ccVisorTitulo').textContent := P.Nombre;
  if P.FotoUrl <> '' then
    Por('ccVisorFoto').innerHTML := '<img src="' + Esc(P.FotoUrl) + '" alt="">'
  else
    Por('ccVisorFoto').innerHTML :=
      '<svg class="tc-i" style="width:54px;height:54px;color:var(--gold)"><use href="#tc-bolsa"/></svg>';
  Por('ccVisorDetalle').textContent := DetalleDe(P) + ' - ' + UnidadDe(P);
  Por('ccVisorPrecio').textContent := Miles(P.Precio) + ' CUP';
  Por('ccVisor').removeAttribute('hidden');
  BloquearScroll(True);
end;

procedure TForm15.Menu(Abrir: Boolean);
begin
  if Abrir then
  begin
    Por('ccCartDrop').setAttribute('hidden', '');
    Por('ccFondo').removeAttribute('hidden');
    Por('ccMenu').removeAttribute('hidden');
    BloquearScroll(True);
  end
  else
  begin
    Por('ccFondo').setAttribute('hidden', '');
    Por('ccMenu').setAttribute('hidden', '');
    BloquearScroll(False);
  end;
end;

procedure TForm15.Ir(const Ruta: string);
var
  R: string;
begin
  R := Ruta;
  if Copy(R, 1, 2) = '#/' then Delete(R, 1, 2);
  if R = '' then Exit;
  Menu(False);
  if (R = 'remesas') and RemesasOff then
  begin
    Aviso('Las remesas no est' + #225 + 'n disponibles por ahora');
    Exit;
  end;
  if Pos(',' + R + ',', RUTAS_ACTIVAS) = 0 then
    Aviso('Próximamente')
  else
    TNavegacion.IrARuta(R);
end;

{ ---------- carteles ---------- }
// Aplica los colores del banner; si el fondo es claro, el texto pasa a oscuro
procedure ColorearCartel(Hero: TJSElement; const F1, F2, Borde: string);
begin
  asm
    if (Hero) {
      if (F1 && F2) {
        var lum = function (h) {
          var m = /^#([0-9a-f]{6})$/i.exec(h);
          if (!m) { return 0; }
          var n = parseInt(m[1], 16);
          return (0.299 * ((n >> 16) & 255) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) / 255;
        };
        Hero.style.background = 'linear-gradient(135deg,' + F1 + ',' + F2 + ')';
        Hero.classList.toggle('tc-hero--claro', (lum(F1) + lum(F2)) / 2 > 0.6);
      }
      if (Borde) { Hero.style.borderColor = Borde; }
    }
  end;
end;

procedure TForm15.PintarCarteles(RC: TResultadoCarteles);
var
  i: Integer;
  C: TCartel;
  Slide, El, Dot: TJSElement;
  Ruta: string;
begin
  Por('ccTrack').innerHTML := '';
  Por('ccDots').innerHTML := '';
  if Length(RC.Items) = 0 then
  begin
    Por('ccCarrusel').setAttribute('hidden', '');
    Exit;
  end;

  for i := 0 to High(RC.Items) do
  begin
    C := RC.Items[i];
    console.log('Cartel "' + C.Titulo + '": ' + C.Fondo1 + ' / ' + C.Fondo2 + ' / ' + C.Borde);   // borra esta línea cuando funcione

    if C.Tipo = 'remesas' then
      Slide := Clonar('tplNexoT')
    else
      Slide := Clonar('tplCartelT');
    ColorearCartel(Slide.querySelector('.tc-hero'), C.Fondo1, C.Fondo2, C.Borde);

    El := Slide.querySelector('.tc-tag');
    if C.Etiqueta = '' then
      El.setAttribute('hidden', '')
    else
      El.textContent := C.Etiqueta;

    El := Slide.querySelector('.tc-ct');
    if SonNexo(C.Titulo) then
      El.innerHTML := '<span class="r">Nexo</span><span class="y">Familiar</span>'
    else
      El.textContent := C.Titulo;

    PonerTexto(Slide, '.tc-cx', C.Texto);

    if C.ImagenUrl <> '' then
    begin
      if C.Tipo = 'remesas' then
        Slide.querySelector('.tc-nexo-logo').setAttribute('src', C.ImagenUrl)
      else
      begin
        El := Slide.querySelector('.tc-hero-img');
        El.setAttribute('src', C.ImagenUrl);
        El.removeAttribute('hidden');
      end;
    end;

    if C.BotonTexto <> '' then
    begin
      El := Slide.querySelector('.tc-cta');
      El.textContent := C.BotonTexto;
      Ruta := C.Destino;
      El.setAttribute('data-ruta', Ruta);
      El.removeAttribute('hidden');
    end;
    Por('ccTrack').appendChild(Slide);

    if Length(RC.Items) > 1 then
    begin
      Dot := TJSElement(document.createElement('button'));
      Dot.setAttribute('type', 'button');
      Dot.setAttribute('data-slide', IntToStr(i));
      Dot.setAttribute('aria-label', 'Cartel ' + IntToStr(i + 1));
      if i = 0 then Dot.setAttribute('class', 'tc-dot on') else Dot.setAttribute('class', 'tc-dot');
      Por('ccDots').appendChild(Dot);
    end;
  end;
  Por('ccCarrusel').removeAttribute('hidden');
  IniciarCarrusel(RC.Segundos);
end;

{ ---------- filtros y búsqueda ---------- }

procedure TForm15.PintarFiltros;
var
  i: Integer;

  procedure Chip(const Nombre: string; Id: Integer);
  var
    B: TJSElement;
  begin
    B := Clonar('tplFiltroT');
    B.textContent := Nombre;
    B.setAttribute('data-seccion', IntToStr(Id));
    if Id = FSeccionId then B.setAttribute('class', 'tc-chip on');
    Por('ccFiltros').appendChild(B);
  end;

begin
  Por('ccFiltros').innerHTML := '';
  Chip('Todos', 0);
  for i := 0 to High(FSecciones) do
    Chip(FSecciones[i].Nombre, FSecciones[i].Id);
  Chip('Resumen', -2);
end;

procedure TForm15.FiltrarSeccion(Id: Integer);
begin
  FSeccionId := Id;
  PintarFiltros;
  PintarProductos;
end;

procedure TForm15.Buscar(const Texto: string);
begin
  FBusqueda := Normalizar(Trim(Texto));
  PintarProductos;
end;

{ ---------- productos ---------- }

function TForm15.CrearTarjeta(i: Integer): TJSElement;
var
  P: TProducto;
  Card, Ph: TJSElement;
  Precio: string;
begin
  P := FProductos[i];
  Card := Clonar('tplProductoT');
  Card.setAttribute('data-id', IntToStr(P.Id));
  Ph := Card.querySelector('.tc-ph');
  Ph.setAttribute('data-tono', IntToStr(TonoDe(P.SeccionId)));
  PonerFoto(Ph, P.FotoUrl);
  PonerTexto(Card, '.tc-un', UnidadDe(P));
  PonerTexto(Card, '.tc-nombre', P.Nombre);
  if TieneJabas(P.Id) then
    PonerTexto(Card, '.tc-detalle', 'Por jaba - elija las que desee')
  else
    PonerTexto(Card, '.tc-detalle', DetalleDe(P));
  Precio := Miles(P.Precio) + ' CUP';
  if P.TipoVenta = 'peso' then Precio := Precio + '/lb';
  PonerTexto(Card, '.tc-precio', Precio);
  PonerClase(Card.querySelector('.tc-wish-btn'), 'tc-liked', EsDeseo(P.Id));

  PonerControl(Card, i);
  Result := Card;
end;

// Pone en la tarjeta los chips de jabas, "Agregar" o el selector de cantidad
procedure TForm15.PonerControl(Card: TJSElement; i: Integer);
var
  Ctl, Molde: TJSElement;
begin
  Ctl := Card.querySelector('.tc-ctl');
  if Ctl = nil then Exit;

  if TieneJabas(FProductos[i].Id) then
  begin
    PonerJabas(Card, FProductos[i].Id);
    Exit;
  end;

  Ctl.innerHTML := '';
  if FQ[i] > 0 then
  begin
    Molde := Clonar('tplCantidadT');
    PonerTexto(Molde, '.tc-q', Numero(FQ[i], 2));
    Ctl.appendChild(Molde);
  end
  else
    Ctl.appendChild(Clonar('tplAgregarT'));
end;

// Cambia SOLO el control de las tarjetas ya pintadas (Id = 0: todas).
// Las tarjetas y sus fotos no se vuelven a crear, así no hay parpadeo.
procedure TForm15.RefrescarTarjetas(Id: Integer);
var
  Lista: TJSNodeList;
  k, i: Integer;
  Card: TJSElement;
begin
  Lista := ccRoot.ElementHandle.querySelectorAll('.tc-prod[data-id]');
  for k := 0 to Lista.length - 1 do
  begin
    Card := TJSElement(Lista.item(k));
    i := IndiceDe(StrToIntDef(string(Card.getAttribute('data-id')), 0));
    if i < 0 then Continue;
    if (Id <> 0) and (FProductos[i].Id <> Id) then Continue;
    PonerControl(Card, i);
  end;
end;

// Cambia solo el corazón de las tarjetas de ese producto
procedure TForm15.RefrescarDeseo(Id: Integer);
var
  Lista: TJSNodeList;
  k: Integer;
  Card: TJSElement;
begin
  Lista := ccRoot.ElementHandle.querySelectorAll('.tc-prod[data-id="' + IntToStr(Id) + '"]');
  for k := 0 to Lista.length - 1 do
  begin
    Card := TJSElement(Lista.item(k));
    PonerClase(Card.querySelector('.tc-wish-btn'), 'tc-liked', EsDeseo(Id));
  end;
end;

procedure TForm15.PintarProductos;
var
  i, N, k: Integer;
  P: TProducto;
  Titulo: string;
begin
  Ocultar('ccCats', FSeccionId <> -2);
  Ocultar('ccGrid', FSeccionId = -2);
  if FSeccionId = -2 then
  begin
    PintarResumen;
    Exit;
  end;
  Por('ccGrid').innerHTML := '';
  N := 0;
  for i := 0 to High(FProductos) do
  begin
    P := FProductos[i];
    if P.Stock <= 0 then Continue;
    if (FSeccionId = -1) and (not EsDeseo(P.Id)) then Continue;
    if (FSeccionId > 0) and (P.SeccionId <> FSeccionId) then Continue;
    if (FBusqueda <> '') and (Pos(FBusqueda, Normalizar(P.Nombre)) = 0) then Continue;

    Por('ccGrid').appendChild(CrearTarjeta(i));
    Inc(N);
  end;

  if FBusqueda <> '' then Titulo := 'Resultados de b&uacute;squeda'
  else if FSeccionId = -1 then Titulo := 'Mi lista de deseos'
  else if FSeccionId = 0 then Titulo := 'Todos los productos'
  else
  begin
    Titulo := 'Productos';
    for k := 0 to High(FSecciones) do
      if FSecciones[k].Id = FSeccionId then Titulo := Esc(FSecciones[k].Nombre);
  end;
  Por('ccTitulo').innerHTML := Titulo;

  if N = 0 then
  begin
    if FSeccionId = -1 then
      Por('ccGrid').innerHTML := '<div class="tc-vacio">A&uacute;n no tienes favoritos. Toca el coraz&oacute;n en un producto.</div>'
    else if FBusqueda <> '' then
      Por('ccGrid').innerHTML := '<div class="tc-vacio">No hay productos que coincidan con tu b&uacute;squeda.</div>'
    else
      Por('ccGrid').innerHTML := '<div class="tc-vacio">No hay productos disponibles por ahora.</div>';
  end;
end;

{ ---------- carrito desplegable ---------- }

procedure TForm15.PintarCarrito;
var
  i, N: Integer;
  Total: Double;
  Fila: TJSElement;
begin
  N := 0;
  Total := 0;
  Por('ccCdLista').innerHTML := '';
  for i := 0 to High(FProductos) do
  begin
    if FQ[i] <= 0 then Continue;
    Inc(N);
    Total := Total + FQ[i] * FProductos[i].Precio;
    Fila := Clonar('tplLineaT');
    Fila.setAttribute('data-id', IntToStr(FProductos[i].Id));
    PonerTexto(Fila, '.tc-nombre', FProductos[i].Nombre);
    PonerTexto(Fila, '.tc-sub', Numero(FQ[i], 2) + ' x ' + Miles(FProductos[i].Precio) + ' = '
      + Miles(FQ[i] * FProductos[i].Precio) + ' CUP');
    PonerTexto(Fila, '.tc-q', Numero(FQ[i], 2));
    // con jabas la cantidad sale de las jabas elegidas: sin +/-
    if TieneJabas(FProductos[i].Id) then
      Fila.querySelector('.tc-cd-step').setAttribute('hidden', '');
    Por('ccCdLista').appendChild(Fila);
  end;

  if N = 1 then
    Por('ccCdTitulo').textContent := 'Tu carrito - 1 producto'
  else
    Por('ccCdTitulo').textContent := 'Tu carrito - ' + IntToStr(N) + ' productos';
  Por('ccCnt').textContent := IntToStr(N);
  if N > 2 then Por('ccCdHint').removeAttribute('hidden') else Por('ccCdHint').setAttribute('hidden', '');
  if N = 0 then
  begin
    Por('ccCnt').setAttribute('hidden', '');
    Por('ccCdPie').setAttribute('hidden', '');
    Por('ccCdLista').innerHTML :=
      '<div class="tc-cd-empty">Tu carrito est&aacute; vac&iacute;o. Agrega productos desde el cat&aacute;logo.</div>';
  end
  else
  begin
    Por('ccCnt').removeAttribute('hidden');
    Por('ccCdPie').removeAttribute('hidden');
    Por('ccCdTotal').textContent := Miles(Total) + ' CUP';
  end;
  Por('ccMenuDeseos').textContent := IntToStr(CuentaDeseos);
end;

function TForm15.Ajuste(const Clave, Defecto: string): string;
begin
  Result := Defecto;
  if (FAjustes <> nil) and (not isUndefined(FAjustes[Clave])) then
    Result := string(FAjustes[Clave]);
end;

// True = el admin deshabilito las DOS formas de entrega de remesas (Ajustes > Tienda)
function TForm15.RemesasOff: Boolean;
begin
  Result := (Ajuste('remesa_usd', 'true') = 'false') and (Ajuste('remesa_mn', 'true') = 'false');
end;

// Con ambas opciones apagadas el boton "Envio de remesas" del panel lateral queda deshabilitado
procedure TForm15.AplicarRemesas;
var
  Off: Boolean;
begin
  Off := RemesasOff;
  asm
    var b = document.querySelector('#ccMenu [data-ruta="remesas"]');
    if (b) {
      b.disabled = Off;
      b.setAttribute('aria-disabled', Off ? 'true' : 'false');
      b.style.opacity = Off ? '.45' : '';
      b.style.cursor = Off ? 'not-allowed' : '';
      var l = b.querySelector('.tc-dr-item-l'), nd = b.querySelector('.tc-nd');
      if (Off && l && !nd) {
        nd = document.createElement('small');
        nd.className = 'tc-nd';
        nd.style.cssText = 'margin-left:6px;color:var(--mut)';
        l.appendChild(nd);
      } else if (!Off && nd) { nd.remove(); }
    }
  end;
end;

procedure TForm15.PintarTop;
var
  j, i, N: Integer;
  Card: TJSElement;
begin
  Por('ccRail').innerHTML := '';
  N := 0;
  for j := 0 to High(FTop) do
  begin
    i := IndiceDe(FTop[j]);
    if (i < 0) or (FProductos[i].Stock <= 0) then Continue;
    Card := CrearTarjeta(i);
    Card.querySelector('.tc-top-tag').removeAttribute('hidden');
    Por('ccRail').appendChild(Card);
    Inc(N);
  end;
  Ocultar('ccTopSec', N = 0);
end;

procedure TForm15.PintarResumen;
var
  i, k, N: Integer;
  Card: TJSElement;
begin
  Por('ccCats').innerHTML := '';
  for i := 0 to High(FSecciones) do
  begin
    N := 0;
    for k := 0 to High(FProductos) do
      if (FProductos[k].SeccionId = FSecciones[i].Id) and (FProductos[k].Stock > 0) then Inc(N);
    Card := Clonar('tplCategoriaT');
    Card.setAttribute('data-seccion', IntToStr(FSecciones[i].Id));
    Card.querySelector('.tc-cat-ico').setAttribute('data-tono', IntToStr(TonoDe(FSecciones[i].Id)));
    PonerTexto(Card, '.tc-cat-n', FSecciones[i].Nombre);
    if N = 1 then
      PonerTexto(Card, '.tc-cat-c', '1 producto')
    else
      PonerTexto(Card, '.tc-cat-c', IntToStr(N) + ' productos');
    Por('ccCats').appendChild(Card);
  end;
  Por('ccTitulo').innerHTML := 'Explorar por categor&iacute;a';
end;

// Contacto: modal con los datos (están escritos en el HTML) y el cuadro "Contáctanos"
procedure TForm15.Info(const Clave: string);
begin
  Menu(False);
  Por('ccInfo').removeAttribute('hidden');
  BloquearScroll(True);
end;

procedure TForm15.CerrarModal(const Cual: string);
begin
  if Cual = 'visor' then
    Por('ccVisor').setAttribute('hidden', '')
  else
    Por('ccInfo').setAttribute('hidden', '');
  BloquearScroll(False);
end;

// Abre WhatsApp con el mensaje ya escrito, hacia el número de contacto
procedure TForm15.EnviarWhatsApp;
var
  Msg, Tel: string;
begin
  asm
    Msg = String(document.getElementById('ccMsg').value || '').trim();
  end;
  if Msg = '' then
  begin
    Aviso('Escribe tu mensaje primero');
    Exit;
  end;
  Tel := SoloDigitos(string(Por('ccCtWa').getAttribute('data-tel')));   // número en el HTML (data-tel)
  asm
    window.open('https://wa.me/' + Tel + '?text=' + encodeURIComponent(Msg), '_blank', 'noopener');
  end;
end;

procedure TForm15.Repintar;
begin
  PintarProductos;
  PintarTop;
  PintarCarrito;
  GuardarCarrito;
end;

end.
