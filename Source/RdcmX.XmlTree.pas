unit RdcmX.XmlTree;

{
  Lichtgewicht XML-elementboom + writer in RDCMan-stijl.

  Waarom een eigen boom en writer (en niet direct de MSXML-DOM)?
  - Round-trip: het model bewaart properties en instellingssecties als elementen, zodat onbekende elementen,
    onbekende enum-waarden en onvolledige secties ongewijzigd terug geschreven worden, zonder dat het model
    alle RDCMan-varianten hoeft te kennen.
  - Byte-identieke uitvoer: RDCMan schrijft met de .NET XmlWriter (2 spaties, CRLF, `<x />` met spatie,
    UTF-8 met BOM, geen regeleinde na het root-element). MSXML schrijft `<x/>` en formatteert anders.
  - Geen COM-levensduur in het model; inlezen via MSXML gebeurt alleen in RdcmX.Storage.Rdg.

  Niet ondersteund (komt in RDCMan-bestanden niet voor): gemengde inhoud (tekst én kind-elementen door elkaar),
  commentaar, processing instructions en CDATA (CDATA wordt als gewone tekst gelezen en ge-escaped geschreven).
}

interface

uses
  System.Classes, System.Generics.Collections, System.SysUtils;

type
  TRdcXmlAttribute = record
    Name: string;
    Value: string;
  end;

  TRdcXmlNode = class
  private
    FName: string;
    FText: string;
    FAttributes: TList<TRdcXmlAttribute>;
    FChildren: TObjectList<TRdcXmlNode>;
  public
    constructor Create(const AName: string; const AText: string = '');
    destructor Destroy; override;
    function Clone: TRdcXmlNode;
    function AddChild(const AName: string; const AText: string = ''): TRdcXmlNode; overload;
    function AddChild(ANode: TRdcXmlNode): TRdcXmlNode; overload;
    function InsertChild(AIndex: Integer; ANode: TRdcXmlNode): TRdcXmlNode;
    function FindChild(const AName: string): TRdcXmlNode;
    function IndexOfChild(const AName: string): Integer;
    procedure RemoveChild(const AName: string);
    function ChildText(const AName: string; const ADefault: string = ''): string;
    function HasAttribute(const AName: string): Boolean;
    function GetAttribute(const AName: string; const ADefault: string = ''): string;
    procedure SetAttribute(const AName, AValue: string);
    procedure RemoveAttribute(const AName: string);
    /// <summary>Diepe vergelijking (naam, attributen in volgorde, tekst, kinderen in volgorde).</summary>
    function IsEqual(AOther: TRdcXmlNode): Boolean;
    property Attributes: TList<TRdcXmlAttribute> read FAttributes;
    property Children: TObjectList<TRdcXmlNode> read FChildren;
    property Name: string read FName write FName;
    property Text: string read FText write FText;
  end;

  /// <summary>Opmaak van een XML-bestand, zodat opslaan dezelfde bytes oplevert als het origineel.</summary>
  TRdcXmlFormat = record
    HasBom: Boolean;
    LineBreak: string;
    Indent: string;
    TrailingLineBreak: Boolean;
    Declaration: string;
    /// <summary>Wat RDCMan 2.90 schrijft.</summary>
    class function RdcmanDefault: TRdcXmlFormat; static;
  end;

  TRdcXmlWriter = class abstract
  public
    class function EscapeText(const AValue: string): string; static;
    class function EscapeAttribute(const AValue: string): string; static;
    /// <summary>Volledig document: declaratie + root, ingesprongen volgens AFormat (zonder BOM; die is voor de bytes).</summary>
    class function DocumentText(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat): string; static;
    /// <summary>Eén element zonder inspringing of regeleinden (voor opslag als tekst, bijv. in JSON).</summary>
    class function CompactText(ANode: TRdcXmlNode): string; static;
    /// <summary>Bytes voor het bestand, inclusief BOM indien AFormat.HasBom.</summary>
    class function DocumentBytes(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat): TBytes; static;
  end;

/// <summary>Zet AValue als tekst van kind-element AName; ontbreekt dat, dan wordt het ingevoegd op de plek die AOrder voorschrijft.</summary>
procedure SetChildTextOrdered(AParent: TRdcXmlNode; const AName, AValue: string; const AOrder: array of string);

implementation

{ TRdcXmlNode }

constructor TRdcXmlNode.Create(const AName: string; const AText: string);
begin
  inherited Create;
  FName := AName;
  FText := AText;
  FAttributes := TList<TRdcXmlAttribute>.Create;
  FChildren := TObjectList<TRdcXmlNode>.Create(True);
end;

destructor TRdcXmlNode.Destroy;
begin
  FChildren.Free;
  FAttributes.Free;
  inherited Destroy;
end;

function TRdcXmlNode.Clone: TRdcXmlNode;
var
  lChild: TRdcXmlNode;
begin
  Result := TRdcXmlNode.Create(FName, FText);
  Result.FAttributes.AddRange(FAttributes);
  for lChild in FChildren do
    Result.FChildren.Add(lChild.Clone);
end;

function TRdcXmlNode.AddChild(const AName: string; const AText: string): TRdcXmlNode;
begin
  Result := AddChild(TRdcXmlNode.Create(AName, AText));
end;

function TRdcXmlNode.AddChild(ANode: TRdcXmlNode): TRdcXmlNode;
begin
  FChildren.Add(ANode);
  Result := ANode;
end;

function TRdcXmlNode.InsertChild(AIndex: Integer; ANode: TRdcXmlNode): TRdcXmlNode;
begin
  FChildren.Insert(AIndex, ANode);
  Result := ANode;
end;

function TRdcXmlNode.IndexOfChild(const AName: string): Integer;
begin
  for Result := 0 to FChildren.Count - 1 do
    if FChildren[Result].FName = AName then
      Exit;
  Result := -1;
end;

function TRdcXmlNode.FindChild(const AName: string): TRdcXmlNode;
var
  lIndex: Integer;
begin
  lIndex := IndexOfChild(AName);
  if lIndex >= 0 then
    Result := FChildren[lIndex]
  else
    Result := nil;
end;

procedure TRdcXmlNode.RemoveChild(const AName: string);
var
  lIndex: Integer;
begin
  lIndex := IndexOfChild(AName);
  if lIndex >= 0 then
    FChildren.Delete(lIndex);
end;

function TRdcXmlNode.ChildText(const AName: string; const ADefault: string): string;
var
  lChild: TRdcXmlNode;
begin
  lChild := FindChild(AName);
  if lChild <> nil then
    Result := lChild.FText
  else
    Result := ADefault;
end;

function TRdcXmlNode.HasAttribute(const AName: string): Boolean;
var
  lAttribute: TRdcXmlAttribute;
begin
  for lAttribute in FAttributes do
    if lAttribute.Name = AName then
      Exit(True);
  Result := False;
end;

function TRdcXmlNode.GetAttribute(const AName: string; const ADefault: string): string;
var
  lAttribute: TRdcXmlAttribute;
begin
  for lAttribute in FAttributes do
    if lAttribute.Name = AName then
      Exit(lAttribute.Value);
  Result := ADefault;
end;

procedure TRdcXmlNode.SetAttribute(const AName, AValue: string);
var
  lAttribute: TRdcXmlAttribute;
  lIndex: Integer;
begin
  for lIndex := 0 to FAttributes.Count - 1 do
    if FAttributes[lIndex].Name = AName then
    begin
      lAttribute := FAttributes[lIndex];
      lAttribute.Value := AValue;
      FAttributes[lIndex] := lAttribute;
      Exit;
    end;
  lAttribute.Name := AName;
  lAttribute.Value := AValue;
  FAttributes.Add(lAttribute);
end;

procedure TRdcXmlNode.RemoveAttribute(const AName: string);
var
  lIndex: Integer;
begin
  for lIndex := FAttributes.Count - 1 downto 0 do
    if FAttributes[lIndex].Name = AName then
      FAttributes.Delete(lIndex);
end;

function TRdcXmlNode.IsEqual(AOther: TRdcXmlNode): Boolean;
var
  lIndex: Integer;
begin
  Result := (AOther <> nil) and (FName = AOther.FName) and (FText = AOther.FText) and (FAttributes.Count = AOther.FAttributes.Count) and (FChildren.Count = AOther.FChildren.Count);
  if not Result then
    Exit;
  for lIndex := 0 to FAttributes.Count - 1 do
    if (FAttributes[lIndex].Name <> AOther.FAttributes[lIndex].Name) or (FAttributes[lIndex].Value <> AOther.FAttributes[lIndex].Value) then
      Exit(False);
  for lIndex := 0 to FChildren.Count - 1 do
    if not FChildren[lIndex].IsEqual(AOther.FChildren[lIndex]) then
      Exit(False);
end;

{ TRdcXmlFormat }

class function TRdcXmlFormat.RdcmanDefault: TRdcXmlFormat;
begin
  Result.HasBom := True;
  Result.LineBreak := #13#10;
  Result.Indent := '  ';
  Result.TrailingLineBreak := False;
  Result.Declaration := '<?xml version="1.0" encoding="utf-8"?>';
end;

{ TRdcXmlWriter }

class function TRdcXmlWriter.EscapeText(const AValue: string): string;
var
  lBuilder: TStringBuilder;
  lChar: Char;
begin
  // Zoals de .NET XmlWriter: &, < en > in tekst.
  lBuilder := TStringBuilder.Create(Length(AValue) + 8);
  try
    for lChar in AValue do
      case lChar of
        '&': lBuilder.Append('&amp;');
        '<': lBuilder.Append('&lt;');
        '>': lBuilder.Append('&gt;');
      else
        lBuilder.Append(lChar);
      end;
    Result := lBuilder.ToString;
  finally
    lBuilder.Free;
  end;
end;

class function TRdcXmlWriter.EscapeAttribute(const AValue: string): string;
begin
  Result := StringReplace(EscapeText(AValue), '"', '&quot;', [rfReplaceAll]);
end;

procedure WriteNode(ABuilder: TStringBuilder; ANode: TRdcXmlNode; ALevel: Integer; const AFormat: TRdcXmlFormat; APretty: Boolean);
var
  lAttribute: TRdcXmlAttribute;
  lChild: TRdcXmlNode;
  lIndent: string;
  lIndex: Integer;
begin
  lIndent := '';
  if APretty then
    for lIndex := 1 to ALevel do
      lIndent := lIndent + AFormat.Indent;
  ABuilder.Append(lIndent).Append('<').Append(ANode.Name);
  for lAttribute in ANode.Attributes do
    ABuilder.Append(' ').Append(lAttribute.Name).Append('="').Append(TRdcXmlWriter.EscapeAttribute(lAttribute.Value)).Append('"');

  if (ANode.Children.Count = 0) and (ANode.Text = '') then
  begin
    ABuilder.Append(' />');
    Exit;
  end;
  ABuilder.Append('>');
  ABuilder.Append(TRdcXmlWriter.EscapeText(ANode.Text));
  if ANode.Children.Count > 0 then
  begin
    for lChild in ANode.Children do
    begin
      if APretty then
        ABuilder.Append(AFormat.LineBreak);
      WriteNode(ABuilder, lChild, ALevel + 1, AFormat, APretty);
    end;
    if APretty then
      ABuilder.Append(AFormat.LineBreak).Append(lIndent);
  end;
  ABuilder.Append('</').Append(ANode.Name).Append('>');
end;

class function TRdcXmlWriter.DocumentText(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat): string;
var
  lBuilder: TStringBuilder;
begin
  lBuilder := TStringBuilder.Create;
  try
    if AFormat.Declaration <> '' then
      lBuilder.Append(AFormat.Declaration).Append(AFormat.LineBreak);
    WriteNode(lBuilder, ARoot, 0, AFormat, True);
    if AFormat.TrailingLineBreak then
      lBuilder.Append(AFormat.LineBreak);
    Result := lBuilder.ToString;
  finally
    lBuilder.Free;
  end;
end;

class function TRdcXmlWriter.CompactText(ANode: TRdcXmlNode): string;
var
  lBuilder: TStringBuilder;
begin
  lBuilder := TStringBuilder.Create;
  try
    WriteNode(lBuilder, ANode, 0, TRdcXmlFormat.RdcmanDefault, False);
    Result := lBuilder.ToString;
  finally
    lBuilder.Free;
  end;
end;

class function TRdcXmlWriter.DocumentBytes(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat): TBytes;
var
  lBody: TBytes;
  lPreamble: TBytes;
begin
  lBody := TEncoding.UTF8.GetBytes(DocumentText(ARoot, AFormat));
  if AFormat.HasBom then
  begin
    lPreamble := TEncoding.UTF8.GetPreamble;
    Result := lPreamble + lBody;
  end
  else
    Result := lBody;
end;

procedure SetChildTextOrdered(AParent: TRdcXmlNode; const AName, AValue: string; const AOrder: array of string);
var
  lChild: TRdcXmlNode;
  lIndex: Integer;
  lInsertAt: Integer;
  lOrderIndex: Integer;
  lOwnOrder: Integer;

  function OrderOf(const AElementName: string): Integer;
  var
    lI: Integer;
  begin
    for lI := Low(AOrder) to High(AOrder) do
      if AOrder[lI] = AElementName then
        Exit(lI);
    Result := MaxInt;
  end;

begin
  lChild := AParent.FindChild(AName);
  if lChild <> nil then
  begin
    lChild.Text := AValue;
    Exit;
  end;
  // Invoegen vóór het eerste bestaande element dat volgens AOrder later komt.
  lOwnOrder := OrderOf(AName);
  lInsertAt := AParent.Children.Count;
  for lIndex := 0 to AParent.Children.Count - 1 do
  begin
    lOrderIndex := OrderOf(AParent.Children[lIndex].Name);
    if (lOrderIndex <> MaxInt) and (lOrderIndex > lOwnOrder) then
    begin
      lInsertAt := lIndex;
      Break;
    end;
  end;
  AParent.InsertChild(lInsertAt, TRdcXmlNode.Create(AName, AValue));
end;

end.
