unit uPrecarga;

// Al abrir la app con internet, guarda una copia de lo que usan TODAS las pantallas
// (deudas, caja, reportes, tasas, secciones, historial, ajustes, banners, preguntas, pedidos...) para que sigan abriendo si luego
// se cae la conexión. No hace falta entrar pantalla por pantalla.
// También le pide al service worker que guarde las fotos de los productos (solo baja las que
// aún no tiene, de 2 en 2, y nunca las vuelve a pedir).
// Se llama desde el Dashboard y corre como máximo una vez cada 10 minutos.
// Productos, secciones y jabas ya los guarda el propio Dashboard al cargar.

interface

uses
  System.SysUtils, JS, Web;

type
  TPrecarga = class
  public
    [async]
    class procedure Calentar;
  end;

implementation

uses
  uSession, uHttp, uInventarioService, uDeudasService, uCajaService,
  uReportesService, uTasas, uHistorialService, uIds, uAjustesService, uAdminPedidosService;

var
  FUltima: Double;

function Ahora: Double;
begin
  asm
    Result = Date.now();
  end;
end;

// Misma ruta que arma Pintar/Ruta en fHistorial: si cambias una, cambia la otra
function RutaHistorial(const Filtro: string): string;
begin
  asm
   var q = '/rest/v1/ventas?select=id,codigo,fecha,total_cup,estado,nota,usuario_id,cierre_id,motivo_anulacion,' +
            'venta_items(producto_id,nombre,cantidad,subtotal_cup),' +
            'pagos(metodo,moneda,monto,monto_cup,creado_en),' +
            'deudas(estado,deudores(nombre))' +
            '&order=fecha.desc&limit=500';
    var hoy = new Date(); hoy.setHours(0, 0, 0, 0);
    if (Filtro === 'hoy') {
      q += '&fecha=gte.' + hoy.toISOString();
    } else if (Filtro === 'ayer') {
      var ayer = new Date(hoy); ayer.setDate(ayer.getDate() - 1);
      q += '&fecha=gte.' + ayer.toISOString() + '&fecha=lt.' + hoy.toISOString();
    }
    Result = q;
  end;
end;

// El service worker guarda las fotos que le falten (no se hace con "ahorro de datos" activado)
// Se usa "ready" y no "controller": así también funciona tras una recarga dura (Ctrl+Shift+R).
procedure PedirFotos(Urls: TJSArray);
begin
  asm
    try {
      var ahorro = navigator.connection && navigator.connection.saveData;
      if (!ahorro && Urls.length && navigator.serviceWorker) {
        navigator.serviceWorker.ready.then(function (reg) {
          if (reg && reg.active) { reg.active.postMessage({ tipo: 'fotos', urls: Urls }); }
        });
      }
    } catch (e) { }
  end;
end;

class procedure TPrecarga.Calentar;
var
  RD: TResultadoDeudas;
  RC: TResultadoCaja;
  RR: TResultadoReporte;
  RS: TResultadoSecciones;
  RP: TResultadoProductos;
  RA: TApiResponse;
  RCa: TResultadoCartelesAdm;
  RF: TResultadoFaqAdm;
  RAd: TResultadoAdmin;
  T: TTasasCup;
  Urls: TJSArray;
  i: Integer;
  B: Boolean;
begin
  if (not TSession.Existe) or THttp.SinRedSospechada then Exit;
  if (FUltima > 0) and (Ahora - FUltima < 600000) then Exit;
  FUltima := Ahora;
  try
    // números reservados para crear productos, jabas y secciones sin conexión
    B := await(Boolean, TIds.Rellenar);

    RD := await(TResultadoDeudas, TDeudasService.Cargar);
    RC := await(TResultadoCaja, TCajaService.Leer('resumen'));
    RC := await(TResultadoCaja, TCajaService.Leer('historial:30'));
    RR := await(TResultadoReporte, TReportesService.Cargar('hoy'));
    RR := await(TResultadoReporte, TReportesService.Cargar('semana'));
    RR := await(TResultadoReporte, TReportesService.Cargar('mes'));
    T := await(TTasasCup, TTasas.Consultar);
    RS := await(TResultadoSecciones, TInventarioService.CargarSeccionesTodas);
    RA := await(TApiResponse, THistorialService.Perfiles);
    RA := await(TApiResponse, THttp.Send('GET', RutaHistorial('hoy'), '', TSession.Token));
    RA := await(TApiResponse, THttp.Send('GET', RutaHistorial('ayer'), '', TSession.Token));
    RA := await(TApiResponse, THttp.Send('GET', RutaHistorial('todo'), '', TSession.Token));

    // Ajustes (tasas, entregas, remesas, stock bajo), banners y preguntas frecuentes
    B := await(Boolean, TAjustesService.Cargar);
    RCa := await(TResultadoCartelesAdm, TAjustesService.CargarCarteles);
    RF := await(TResultadoFaqAdm, TAjustesService.CargarFaq);
    // Pedidos web y remesas pendientes, y el estado de la caja que usa esa pantalla
    RAd := await(TResultadoAdmin, TAdminService.Cargar);
    RC := await(TResultadoCaja, TCajaService.Estado);

    // fotos de los productos: al final, para no retrasar lo demás
    RP := await(TResultadoProductos, TInventarioService.CargarProductos);
    if RP.Ok then
    begin
      Urls := TJSArray.new;
      for i := 0 to High(RP.Items) do
        if (RP.Items[i].FotoUrl <> '') and (Pos('blob:', RP.Items[i].FotoUrl) <> 1) then
          Urls.push(RP.Items[i].FotoUrl);
      PedirFotos(Urls);
    end;
  except
    // si algo falla no pasa nada: se vuelve a intentar la próxima vez
  end;
end;

end.
