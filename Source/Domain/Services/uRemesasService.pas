unit uRemesasService;

// Remesas NexoFamiliar (tabla remesas, 08_remesas.sql). Ajenas a ventas, pagos y caja.
// Crear NO pasa por la cola offline: el código REM-xxxx lo da el servidor.

interface

uses
  System.SysUtils, JS, Web, uHttp;

const
  PCT_DEFECTO = 10;   // si no se puede leer tienda_ajustes.remesa_pct

type
  TResultadoRemesa = class
  public
    Ok: Boolean;
    Error: string;
    Id: string;
    Codigo: string;     // REM-1001
    Modo: string;       // 'usd' | 'mn'
    Recibe: Double;     // USD o CUP según el modo
    TotalUsd: Double;   // lo que paga el cliente
    Tasa: Double;       // CUP por USD (modo mn)
    Pct: Double;        // recargo aplicado (modo usd)
  end;

  TResultadoPct = class
  public
    Ok: Boolean;
    Pct: Double;
  end;

  TRemesasService = class
  public
    // Recargo de la entrega en USD (tienda_ajustes.remesa_pct)
    [async]
    class function CargarPct: TResultadoPct;
    // IdRemesa es un uuid del cliente: reenviarlo es seguro. Tasa = 0 en modo usd.
    [async]
    class function Crear(const IdRemesa: string; BeneficiarioId: Integer;
      const Modo: string; MontoUsd, Tasa: Double): TResultadoRemesa;
  end;

implementation

uses
  uSession;

function MensajeBD(const Body: string): string;
var
  O: TJSObject;
begin
  Result := '';
  try
    O := TJSObject(TJSJSON.parse(Body));
    if O.hasOwnProperty('message') then
      Result := string(O['message']);
  except
    Result := '';
  end;
end;

function NumJS(V: JSValue): Double;
begin
  if isNull(V) or isUndefined(V) then Result := 0 else Result := Double(V);
end;

function ErrorRemesa(R: TApiResponse): string;
var
  M: string;
begin
  console.log('Error BD ' + IntToStr(R.Status) + ': ' + R.Body);
  M := MensajeBD(R.Body);
  if R.Status = 0 then
    Result := 'Sin conexión. Necesitas internet para enviar la remesa.'
  else if Pos('monto inválido', M) > 0 then
    Result := 'Escribe un monto válido.'
  else if Pos('tasa inválida', M) > 0 then
    Result := 'No hay tasa del día. Intenta de nuevo en un momento.'
  else if Pos('beneficiario inválido', M) > 0 then
    Result := 'Elige un beneficiario válido.'
  else if Pos('no autorizado', M) > 0 then
    Result := 'Tu cuenta no puede enviar remesas.'
      else if Pos('modalidad no disponible', M) > 0 then
    Result := 'Esa forma de entrega no está disponible ahora.'
  else
    case R.Status of
      401: Result := 'Tu sesión venció. Vuelve a iniciar sesión.';
      403: Result := 'No tienes permiso para hacer esto.';
    else
      Result := 'No se pudo enviar la remesa (' + IntToStr(R.Status) + ').';
    end;
end;

class function TRemesasService.CargarPct: TResultadoPct;
var
  R: TApiResponse;
  Arr: TJSArray;
  Txt: string;
  V: Double;
begin
  Result := TResultadoPct.Create;
  Result.Pct := PCT_DEFECTO;
  R := await(TApiResponse, THttp.Send('GET',
    '/rest/v1/tienda_ajustes?select=valor&clave=eq.remesa_pct', '', TSession.Token));
  if not R.Ok then Exit;
  Arr := TJSArray(TJSJSON.parse(R.Body));
  if Arr.length = 0 then Exit;
  Txt := string(TJSObject(Arr[0])['valor']);
  asm
    V = parseFloat(String(Txt).replace(',', '.'));
    if (!isFinite(V) || V < 0) { V = -1; }
  end;
  if V >= 0 then
  begin
    Result.Pct := V;
    Result.Ok := True;
  end;
end;

class function TRemesasService.Crear(const IdRemesa: string; BeneficiarioId: Integer;
  const Modo: string; MontoUsd, Tasa: Double): TResultadoRemesa;
var
  Body, O: TJSObject;
  R: TApiResponse;
begin
  Result := TResultadoRemesa.Create;
  Body := TJSObject.new;
  Body['p_id'] := IdRemesa;
  Body['p_beneficiario_id'] := BeneficiarioId;
  Body['p_modo'] := Modo;
  Body['p_monto'] := MontoUsd;
  if Tasa > 0 then Body['p_tasa'] := Tasa else Body['p_tasa'] := null;

  R := await(TApiResponse, THttp.Send('POST', '/rest/v1/rpc/crear_remesa',
    TJSJSON.stringify(Body), TSession.Token));
  if not R.Ok then
  begin
    Result.Error := ErrorRemesa(R);
    Exit;
  end;

  O := TJSObject(TJSJSON.parse(R.Body));
  Result.Id := string(O['id']);
  Result.Codigo := string(O['codigo']);
  Result.Modo := string(O['modo']);
  Result.Recibe := NumJS(O['recibe']);
  Result.TotalUsd := NumJS(O['total_usd']);
  Result.Tasa := NumJS(O['tasa']);
  Result.Pct := NumJS(O['pct']);
  Result.Ok := True;
end;

end.
