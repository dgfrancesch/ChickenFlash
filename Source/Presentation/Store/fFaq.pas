unit fFaq;

// Preguntas frecuentes (ruta #/faq). HTML: fFaq.html. Estilos: tienda.css (todo bajo #tfRoot).
// Lee la tabla faq (solo activas, ordenadas por "orden"). El admin las edita en la BD.

interface

uses
  System.SysUtils, System.Classes, JS, Web, WEBLib.Graphics, WEBLib.Controls,
  WEBLib.Forms, WEBLib.Dialogs;

type
  TForm20 = class(TWebForm)
    procedure WebFormCreate(Sender: TObject);
  private
    FFaq: TJSArray;
    FCat: string;            // '' = todas
    FBusqueda: string;
    FAbierta: Integer;       // id de la pregunta abierta (0 = ninguna)
    [async]
    procedure Cargar;
    procedure PintarChips;
    procedure Pintar;
    procedure Filtrar(const Cat: string);
    procedure Buscar(const Texto: string);
    procedure Alternar(Id: Integer);
    procedure AbrirWhatsApp;
  end;

var
  Form20: TForm20;

implementation

uses
  uShell, uDom, uNavegacion, uConfig,uPie;

{$R *.dfm}

const
  WA_TEL = '5350502014';

function Por(const Id: string): TJSElement;
begin
  Result := document.getElementById(Id);
end;

function Normalizar(const S: string): string;
begin
  asm
    Result = String(S).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  end;
end;

function PedirFaq(const Url, Key: string): TJSPromise;
begin
  asm
    Result = fetch(Url + '/rest/v1/faq?select=id,categoria,pregunta,respuesta&activo=eq.true&order=orden.asc,id.asc', {
      headers: { apikey: Key, Authorization: 'Bearer ' + Key }
    }).then(function (r) {
      if (!r.ok) { throw new Error('HTTP ' + r.status); }
      return r.json();
    });
  end;
end;

{ ---------- eventos del HTML ---------- }

function AlClicFaq(Event: TJSEvent): Boolean;
var
  El: TJSElement;
  F: TForm20;
  Ac: string;
begin
  Result := True;
  if not (TShell.Actual is TForm20) then Exit;
  F := TForm20(TShell.Actual);
  El := Ancestro(TJSElement(Event.target), '[data-ac]');
  if El = nil then Exit;
  Ac := string(El.getAttribute('data-ac'));

  if Ac = 'volver' then TNavegacion.IrARuta('tienda')
  else if Ac = 'cat' then F.Filtrar(string(El.getAttribute('data-cat')))
  else if Ac = 'faq' then F.Alternar(StrToIntDef(string(El.getAttribute('data-id')), 0))
  else if Ac = 'wa' then F.AbrirWhatsApp;
end;

function AlEscribirFaq(Event: TJSEvent): Boolean;
var
  Inp: TJSElement;
begin
  Result := True;
  if not (TShell.Actual is TForm20) then Exit;
  Inp := Ancestro(TJSElement(Event.target), '#tfBuscar');
  if Inp = nil then Exit;
  TForm20(TShell.Actual).Buscar(string(TJSHTMLInputElement(Inp).value));
end;

{ ---------- pantalla ---------- }

procedure TForm20.WebFormCreate(Sender: TObject);
begin
  TShell.Actual := Self;
  asm
    document.body.classList.add('tc-body');
    window.scrollTo(0, 0);
  end;
  FFaq := TJSArray.new;
  FCat := '';
  FBusqueda := '';
  FAbierta := 0;

  PonerPie('tfPie');                // el mismo pie de la tienda, login y registro
  Por('tfRoot').addEventListener('click', @AlClicFaq);
  Por('tfRoot').addEventListener('input', @AlEscribirFaq);
  if TNavegacion.RutaActual <> 'faq' then
    TNavegacion.IrARuta('faq', True);
  Cargar;
end;

procedure TForm20.Cargar;
var
  R: TJSArray;
begin
  Por('tfLista').innerHTML := '<div class="tc-vacio">Cargando preguntas...</div>';
  try
    R := await(TJSArray, PedirFaq(SB_URL, SB_KEY));
  except
    if TShell.Actual = Self then
      Por('tfLista').innerHTML := '<div class="tc-vacio">No se pudieron cargar las preguntas. Revisa tu conexi&oacute;n.</div>';
    Exit;
  end;
  if TShell.Actual <> Self then Exit;

  FFaq := R;
  if FFaq.length > 0 then
    FAbierta := Integer(TJSObject(FFaq[0])['id']);   // la primera abierta
  PintarChips;
  Pintar;
end;

procedure TForm20.PintarChips;
var
  i: Integer;
  Cat, Vistas: string;

  procedure Chip(const Nombre, Valor: string);
  var
    B: TJSElement;
  begin
    B := Clonar('tplChipF');
    B.textContent := Nombre;
    B.setAttribute('data-cat', Valor);
    if Valor = FCat then B.setAttribute('class', 'tc-chip on');
    Por('tfChips').appendChild(B);
  end;

begin
  Por('tfChips').innerHTML := '';
  Chip('Todas', '');
  Vistas := ',';
  for i := 0 to FFaq.length - 1 do
  begin
    Cat := string(TJSObject(FFaq[i])['categoria']);
    if Pos(',' + Cat + ',', Vistas) = 0 then
    begin
      Vistas := Vistas + Cat + ',';
      Chip(Cat, Cat);
    end;
  end;
end;

procedure TForm20.Pintar;
var
  i, N, Id: Integer;
  O: TJSObject;
  Cat, Preg, Resp: string;
  Card, Btn, Ans: TJSElement;
begin
  Por('tfLista').innerHTML := '';
  N := 0;
  for i := 0 to FFaq.length - 1 do
  begin
    O := TJSObject(FFaq[i]);
    Id := Integer(O['id']);
    Cat := string(O['categoria']);
    Preg := string(O['pregunta']);
    Resp := string(O['respuesta']);

    if (FCat <> '') and (Cat <> FCat) then Continue;
    if (FBusqueda <> '') and (Pos(FBusqueda, Normalizar(Preg)) = 0)
       and (Pos(FBusqueda, Normalizar(Resp)) = 0) then Continue;

    Card := Clonar('tplFaqF');
    Btn := Card.querySelector('.tf-q');
    Ans := Card.querySelector('.tf-a');
    Btn.setAttribute('data-id', IntToStr(Id));
    Card.querySelector('.tf-cat').textContent := Cat;
    Card.querySelector('.tf-q-txt').textContent := Preg;
    Ans.textContent := Resp;                       // texto plano: seguro aunque el admin escriba < >
    if Id = FAbierta then
    begin
      Card.setAttribute('class', 'tf-item open');
      Btn.setAttribute('aria-expanded', 'true');
      Ans.removeAttribute('hidden');
    end;
    Por('tfLista').appendChild(Card);
    Inc(N);
  end;

  if N = 1 then
    Por('tfCount').textContent := '1 duda'
  else
    Por('tfCount').textContent := IntToStr(N) + ' dudas';

  if N = 0 then
    Por('tfLista').innerHTML :=
      '<div class="tc-vacio">No encontramos preguntas con ese t&eacute;rmino. Prueba otra palabra o escr&iacute;benos por WhatsApp.</div>';
end;

procedure TForm20.Filtrar(const Cat: string);
begin
  FCat := Cat;
  PintarChips;
  Pintar;
end;

procedure TForm20.Buscar(const Texto: string);
begin
  FBusqueda := Normalizar(Trim(Texto));
  Pintar;
end;

procedure TForm20.Alternar(Id: Integer);
begin
  if FAbierta = Id then FAbierta := 0 else FAbierta := Id;
  Pintar;
end;

procedure TForm20.AbrirWhatsApp;
var
  Tel: string;
begin
  Tel := WA_TEL;
  asm
    var msg = encodeURIComponent('Hola Chicken Flash / NexoFamiliar, tengo una consulta sobre la tienda.');
    window.open('https://wa.me/' + Tel + '?text=' + msg, '_blank', 'noopener');
  end;
end;

end.
