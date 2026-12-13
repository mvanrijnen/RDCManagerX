unit RdcmX.Storage.Rdg;

{
  RDCMan .rdg lezen en schrijven (alleen bytes <-> model; bestands-I/O zit in RdcmX.Storage).

  XML-keuze: inlezen met Xml.XMLDoc (MSXML-DOM, robuust en standaard aanwezig), daarna omzetten naar de
  lichtgewicht TRdcXmlNode-boom. Schrijven met TRdcXmlWriter, omdat MSXML niet dezelfde bytes produceert als
  RDCMan (.NET XmlWriter: `<x />` met spatie, CRLF, BOM, geen regeleinde aan het eind).

  Round-trip:
  - Properties en secties worden als element bewaard; onbekende kind-elementen gaan dus vanzelf mee.
  - Onbekende elementen op node-niveau (bijv. smartGroup) en direct onder <RDCMan> worden met hun anker
    (het voorgaande bekende element) bewaard en direct daarna teruggeschreven.
  - programVersion/schemaVersion en opmaak (BOM, regeleinde, inspringing, declaratie) blijven behouden.
  - Volgorde bij schrijven: credentialsProfiles, properties, secties (TRdcNodeSettings-volgorde), kinderen.

  Wachtwoorden: de inhoud van <password> wordt bij inlezen verwijderd (met melding in Warnings) en altijd leeg
  geschreven. RDCManX slaat nooit wachtwoorden op.

  RDCManX-extra's (TRdcxSettings) worden NIET in de .rdg geschreven, maar in een sidecar (RdcmX.Storage.Sidecar).

  Niet ondersteund: schemaVersion < 3 (oudere RDCMan-indeling), XML-commentaar (wordt niet bewaard).
}

interface

uses
  System.Classes, System.SysUtils,
  RdcmX.Model, RdcmX.XmlTree;

type
  ERdcFormatError = class(Exception);

  TRdcRdgFormat = class abstract
  public
    /// <summary>Leest een .rdg; AFileName is alleen voor meldingen.</summary>
    class function Read(const ABytes: TBytes; const AFileName: string = ''): TRdcFile; static;
    class function Write(AFile: TRdcFile): TBytes; static;
    /// <summary>Bouwt de XML-boom die Write wegschrijft (voor tests en conversie).</summary>
    class function BuildXml(AFile: TRdcFile): TRdcXmlNode; static;
    /// <summary>XML-bytes naar elementboom; AFormat krijgt de gedetecteerde opmaak.</summary>
    class function ParseXml(const ABytes: TBytes; out AFormat: TRdcXmlFormat): TRdcXmlNode; static;
    class function ParseXmlText(const AText: string): TRdcXmlNode; static;
  end;

implementation

uses
  Winapi.ActiveX, Winapi.Windows,
  System.Generics.Collections, System.Variants,
  Xml.Win.msxmldom, Xml.XMLDoc, Xml.XMLIntf,
  mvr.Core.Lang;

const
  cPasswordElement = 'password';

{ XML inlezen }

function ConvertElement(const ANode: IXMLNode): TRdcXmlNode;
var
  lChild: IXMLNode;
  lHasElements: Boolean;
  lIndex: Integer;
  lText: string;
begin
  Result := TRdcXmlNode.Create(ANode.NodeName);
  try
    for lIndex := 0 to ANode.AttributeNodes.Count - 1 do
      Result.SetAttribute(ANode.AttributeNodes[lIndex].NodeName, VarToStr(ANode.AttributeNodes[lIndex].NodeValue));
    lText := '';
    lHasElements := False;
    for lIndex := 0 to ANode.ChildNodes.Count - 1 do
    begin
      lChild := ANode.ChildNodes[lIndex];
      case lChild.NodeType of
        ntElement:
          begin
            Result.AddChild(ConvertElement(lChild));
            lHasElements := True;
          end;
        ntText, ntCData:
          lText := lText + VarToStr(lChild.NodeValue);
      end;
    end;
    // Witruimte tussen kind-elementen is opmaak, geen inhoud.
    if not lHasElements then
      Result.Text := lText
    else if Trim(lText) <> '' then
      Result.Text := Trim(lText);
  except
    Result.Free;
    raise;
  end;
end;

function DetectFormat(const ABytes: TBytes; out AText: string): TRdcXmlFormat;
var
  lBomLength: Integer;
  lDeclarationEnd: Integer;
  lLineStart: Integer;
  lPos: Integer;
begin
  Result := TRdcXmlFormat.RdcmanDefault;
  lBomLength := 0;
  Result.HasBom := (Length(ABytes) >= 3) and (ABytes[0] = $EF) and (ABytes[1] = $BB) and (ABytes[2] = $BF);
  if Result.HasBom then
    lBomLength := 3;
  AText := TEncoding.UTF8.GetString(ABytes, lBomLength, Length(ABytes) - lBomLength);

  if Pos(#13#10, AText) > 0 then
    Result.LineBreak := #13#10
  else if Pos(#10, AText) > 0 then
    Result.LineBreak := #10;
  Result.TrailingLineBreak := AText.EndsWith(#10);

  Result.Declaration := '';
  if AText.StartsWith('<?xml') then
  begin
    lDeclarationEnd := Pos('?>', AText);
    if lDeclarationEnd > 0 then
      Result.Declaration := Copy(AText, 1, lDeclarationEnd + 1);
  end;

  // Inspringing: witruimte vóór het eerste kind-element van de root (derde regel bij een declaratie).
  lPos := Pos(Result.LineBreak + '<', AText);
  if lPos > 0 then
  begin
    lLineStart := Pos(Result.LineBreak, AText, lPos + Length(Result.LineBreak));
    if lLineStart > 0 then
    begin
      lPos := lLineStart + Length(Result.LineBreak);
      Result.Indent := '';
      while (lPos <= Length(AText)) and CharInSet(AText[lPos], [' ', #9]) do
      begin
        Result.Indent := Result.Indent + AText[lPos];
        Inc(lPos);
      end;
      if Result.Indent = '' then
        Result.Indent := '  ';
    end;
  end;
end;

function ParseDocument(const AText: string): TRdcXmlNode;
var
  lComInitialized: Boolean;
  lDocument: IXMLDocument;
begin
  lComInitialized := Succeeded(CoInitializeEx(nil, COINIT_APARTMENTTHREADED));
  try
    lDocument := TXMLDocument.Create(nil);
    lDocument.ParseOptions := [poPreserveWhiteSpace];
    lDocument.LoadFromXML(AText);
    lDocument.Active := True;
    if lDocument.DocumentElement = nil then
      raise ERdcFormatError.Create(_('Leeg XML-document.'));
    Result := ConvertElement(lDocument.DocumentElement);
    lDocument := nil;
  finally
    if lComInitialized then
      CoUninitialize;
  end;
end;

class function TRdcRdgFormat.ParseXml(const ABytes: TBytes; out AFormat: TRdcXmlFormat): TRdcXmlNode;
var
  lText: string;
begin
  AFormat := DetectFormat(ABytes, lText);
  // De declaratie noemt encoding="utf-8"; LoadFromXML krijgt al gedecodeerde tekst, dus declaratie weglaten.
  if AFormat.Declaration <> '' then
    lText := Copy(lText, Length(AFormat.Declaration) + 1, MaxInt);
  Result := ParseDocument(lText);
end;

class function TRdcRdgFormat.ParseXmlText(const AText: string): TRdcXmlNode;
begin
  Result := ParseDocument(AText);
end;

{ Model opbouwen }

type
  TRdgReader = class
  private
    FFile: TRdcFile;
    FFileName: string;
    procedure CopyElementInto(ATarget, ASource: TRdcXmlNode);
    procedure ReadList(AList: TRdcNodeRefList; AElement: TRdcXmlNode; APaths: TList<TPair<TRdcNodeRefList, string>>);
    procedure ReadNodeContent(ANode: TRdcNode; AElement: TRdcXmlNode);
    procedure ReadProfiles(AElement: TRdcXmlNode);
    procedure StripPasswords(AElement: TRdcXmlNode; const AContext: string);
  public
    function Read(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat; const AFileName: string): TRdcFile;
  end;

procedure TRdgReader.CopyElementInto(ATarget, ASource: TRdcXmlNode);
var
  lChild: TRdcXmlNode;
begin
  ATarget.Attributes.Clear;
  ATarget.Attributes.AddRange(ASource.Attributes);
  ATarget.Children.Clear;
  for lChild in ASource.Children do
    ATarget.AddChild(lChild.Clone);
  ATarget.Text := ASource.Text;
end;

procedure TRdgReader.StripPasswords(AElement: TRdcXmlNode; const AContext: string);
var
  lPassword: TRdcXmlNode;
begin
  lPassword := AElement.FindChild(cPasswordElement);
  if (lPassword <> nil) and (lPassword.Text <> '') then
  begin
    lPassword.Text := '';
    FFile.Warnings.Add(Format(_('Opgeslagen wachtwoord genegeerd bij %s; RDCManX slaat geen wachtwoorden op en schrijft het niet terug.'), [AContext]));
  end;
end;

procedure TRdgReader.ReadProfiles(AElement: TRdcXmlNode);
var
  lChild: TRdcXmlNode;
  lElement: TRdcXmlNode;
  lProfile: TRdcCredentialProfile;
begin
  lElement := TRdcXmlNode.Create(AElement.Name);
  lElement.Attributes.AddRange(AElement.Attributes);
  FFile.ProfilesElement := lElement;
  for lChild in AElement.Children do
  begin
    if lChild.Name <> TRdcCredentialProfile.XmlName then
    begin
      FFile.Warnings.Add(Format(_('Onbekend element <%s> in credentialsProfiles genegeerd.'), [lChild.Name]));
      Continue;
    end;
    lProfile := TRdcCredentialProfile.Create;
    lProfile.ReplaceNode(lChild.Clone);
    lProfile.Inherit := False;
    StripPasswords(lProfile.Node, 'credential-profiel "' + lProfile.ProfileName + '"');
    FFile.Profiles.Add(lProfile);
  end;
end;

procedure TRdgReader.ReadNodeContent(ANode: TRdcNode; AElement: TRdcXmlNode);
var
  lAnchorName: string;
  lAnchorNode: TRdcNode;
  lChild: TRdcXmlNode;
  lChildNode: TRdcNode;
  lSection: TRdcSettingsGroup;
  lUnknown: TRdcUnknownElement;
begin
  ANode.ElementAttributes.Attributes.AddRange(AElement.Attributes);
  lAnchorName := '';
  lAnchorNode := nil;
  for lChild in AElement.Children do
  begin
    if (ANode is TRdcFile) and (lChild.Name = 'credentialsProfiles') then
    begin
      ReadProfiles(lChild);
      lAnchorName := lChild.Name;
      lAnchorNode := nil;
      Continue;
    end;
    if lChild.Name = 'properties' then
    begin
      CopyElementInto(ANode.Properties, lChild);
      lAnchorName := lChild.Name;
      lAnchorNode := nil;
      Continue;
    end;
    lSection := ANode.Settings.FindByXmlName(lChild.Name);
    if (lSection <> nil) and lSection.InRdg then
    begin
      lSection.ReplaceNode(lChild.Clone);
      // Ontbrekende sectie = overerven; aanwezig met inherit="None" (of zonder attribuut) = eigen waarden.
      lSection.Inherit := lChild.HasAttribute('inherit') and not SameText(lChild.GetAttribute('inherit'), cRdcInheritNone);
      if (lSection is TRdcLogonCredentials) or (lSection is TRdcGatewaySettings) then
        StripPasswords(lSection.Node, '"' + ANode.Caption + '" (' + lChild.Name + ')');
      lAnchorName := lChild.Name;
      lAnchorNode := nil;
      Continue;
    end;
    if (ANode is TRdcGroup) and ((lChild.Name = 'group') or (lChild.Name = 'server')) then
    begin
      if lChild.Name = 'group' then
        lChildNode := TRdcGroup.Create('')
      else
        lChildNode := TRdcServer.Create('');
      TRdcGroup(ANode).Add(lChildNode);
      ReadNodeContent(lChildNode, lChild);
      lAnchorName := '';
      lAnchorNode := lChildNode;
      Continue;
    end;
    // Onbekend element: ongewijzigd bewaren, verankerd aan het voorgaande element.
    lUnknown := TRdcUnknownElement.Create;
    lUnknown.Element := lChild.Clone;
    lUnknown.AnchorName := lAnchorName;
    lUnknown.AnchorNode := lAnchorNode;
    ANode.Unknown.Add(lUnknown);
  end;
end;

procedure TRdgReader.ReadList(AList: TRdcNodeRefList; AElement: TRdcXmlNode; APaths: TList<TPair<TRdcNodeRefList, string>>);
var
  lChild: TRdcXmlNode;
begin
  AList.Present := True;
  for lChild in AElement.Children do
    APaths.Add(TPair<TRdcNodeRefList, string>.Create(AList, lChild.Text));
end;

function TRdgReader.Read(ARoot: TRdcXmlNode; const AFormat: TRdcXmlFormat; const AFileName: string): TRdcFile;
var
  lAnchorName: string;
  lChild: TRdcXmlNode;
  lFileFound: Boolean;
  lNode: TRdcNode;
  lPair: TPair<TRdcNodeRefList, string>;
  lPaths: TList<TPair<TRdcNodeRefList, string>>;
  lSchemaVersion: Integer;
  lUnknown: TRdcUnknownElement;
begin
  FFileName := AFileName;
  if ARoot.Name <> 'RDCMan' then
    raise ERdcFormatError.CreateFmt(_('%s is geen RDCMan-bestand (root-element <%s>).'), [AFileName, ARoot.Name]);
  lSchemaVersion := StrToIntDef(ARoot.GetAttribute('schemaVersion'), 0);
  if lSchemaVersion < 3 then
    raise ERdcFormatError.CreateFmt(_('%s heeft schemaVersion %s; alleen schemaVersion 3 (RDCMan 2.7 en nieuwer) wordt ondersteund.'), [AFileName, ARoot.GetAttribute('schemaVersion')]);

  FFile := TRdcFile.Create('');
  lPaths := TList<TPair<TRdcNodeRefList, string>>.Create;
  try
    try
      FFile.XmlFormat := AFormat;
      FFile.Format := ffRdg;
      FFile.RootElement.Attributes.Clear;
      FFile.RootElement.Attributes.AddRange(ARoot.Attributes);
      // Lijsten die niet in het bestand staan, ook niet terugschrijven.
      FFile.Connected.Present := False;
      FFile.Favorites.Present := False;
      FFile.RecentlyUsed.Present := False;

      lFileFound := False;
      lAnchorName := '';
      for lChild in ARoot.Children do
      begin
        if (lChild.Name = 'file') and not lFileFound then
        begin
          lFileFound := True;
          ReadNodeContent(FFile, lChild);
        end
        else if lChild.Name = 'connected' then
          ReadList(FFile.Connected, lChild, lPaths)
        else if lChild.Name = 'favorites' then
          ReadList(FFile.Favorites, lChild, lPaths)
        else if lChild.Name = 'recentlyUsed' then
          ReadList(FFile.RecentlyUsed, lChild, lPaths)
        else
        begin
          lUnknown := TRdcUnknownElement.Create;
          lUnknown.Element := lChild.Clone;
          lUnknown.AnchorName := lAnchorName;
          FFile.RootUnknown.Add(lUnknown);
        end;
        lAnchorName := lChild.Name;
      end;
      if not lFileFound then
        raise ERdcFormatError.CreateFmt(_('%s bevat geen <file>-element.'), [AFileName]);

      // Paden pas herleiden als de hele boom staat.
      for lPair in lPaths do
      begin
        lNode := FFile.FindByPath(lPair.Value);
        if lNode = nil then
          FFile.Warnings.Add(Format(_('Pad "%s" verwijst niet naar een bestaande node; wordt ongewijzigd bewaard.'), [lPair.Value]));
        lPair.Key.AddPath(lPair.Value, lNode);
      end;
      FFile.Modified := False;
      Result := FFile;
    except
      FFile.Free;
      raise;
    end;
  finally
    lPaths.Free;
  end;
end;

class function TRdcRdgFormat.Read(const ABytes: TBytes; const AFileName: string): TRdcFile;
var
  lFormat: TRdcXmlFormat;
  lReader: TRdgReader;
  lRoot: TRdcXmlNode;
begin
  lRoot := ParseXml(ABytes, lFormat);
  lReader := TRdgReader.Create;
  try
    Result := lReader.Read(lRoot, lFormat, AFileName);
  finally
    lReader.Free;
    lRoot.Free;
  end;
end;

{ Schrijven }

type
  TRdgWriter = class
  private
    procedure EmitUnknown(ATarget: TRdcXmlNode; AUnknown: TObjectList<TRdcUnknownElement>; const AAnchorName: string; AAnchorNode: TRdcNode; AEmitted: TList<TRdcUnknownElement>);
    function BuildNode(ANode: TRdcNode; const AElementName: string): TRdcXmlNode;
    function BuildList(const AName: string; AList: TRdcNodeRefList): TRdcXmlNode;
    procedure ClearPassword(AElement: TRdcXmlNode);
  public
    function Build(AFile: TRdcFile): TRdcXmlNode;
  end;

procedure TRdgWriter.ClearPassword(AElement: TRdcXmlNode);
var
  lPassword: TRdcXmlNode;
begin
  lPassword := AElement.FindChild(cPasswordElement);
  if lPassword <> nil then
    lPassword.Text := '';
end;

procedure TRdgWriter.EmitUnknown(ATarget: TRdcXmlNode; AUnknown: TObjectList<TRdcUnknownElement>; const AAnchorName: string; AAnchorNode: TRdcNode; AEmitted: TList<TRdcUnknownElement>);
var
  lUnknown: TRdcUnknownElement;
begin
  for lUnknown in AUnknown do
    if not AEmitted.Contains(lUnknown) and (lUnknown.AnchorNode = AAnchorNode) and ((AAnchorNode <> nil) or (lUnknown.AnchorName = AAnchorName)) then
    begin
      ATarget.AddChild(lUnknown.Element.Clone);
      AEmitted.Add(lUnknown);
    end;
end;

function TRdgWriter.BuildNode(ANode: TRdcNode; const AElementName: string): TRdcXmlNode;
var
  lChild: TRdcNode;
  lEmitted: TList<TRdcUnknownElement>;
  lFile: TRdcFile;
  lIndex: Integer;
  lProfile: TRdcCredentialProfile;
  lProfiles: TRdcXmlNode;
  lSection: TRdcSettingsGroup;
  lSectionElement: TRdcXmlNode;
  lUnknown: TRdcUnknownElement;
begin
  Result := TRdcXmlNode.Create(AElementName);
  Result.Attributes.AddRange(ANode.ElementAttributes.Attributes);
  lEmitted := TList<TRdcUnknownElement>.Create;
  try
    EmitUnknown(Result, ANode.Unknown, '', nil, lEmitted);

    if ANode is TRdcFile then
    begin
      lFile := TRdcFile(ANode);
      if (lFile.ProfilesElement <> nil) or (lFile.Profiles.Count > 0) then
      begin
        lProfiles := Result.AddChild('credentialsProfiles');
        if lFile.ProfilesElement <> nil then
          lProfiles.Attributes.AddRange(lFile.ProfilesElement.Attributes);
        for lProfile in lFile.Profiles do
        begin
          lSectionElement := lProfiles.AddChild(lProfile.Node.Clone);
          ClearPassword(lSectionElement);
        end;
        EmitUnknown(Result, ANode.Unknown, 'credentialsProfiles', nil, lEmitted);
      end;
    end;

    Result.AddChild(ANode.Properties.Clone);
    EmitUnknown(Result, ANode.Unknown, 'properties', nil, lEmitted);

    for lSection in ANode.Settings.Groups do
    begin
      if not lSection.InRdg or lSection.Inherit then
        Continue;
      lSectionElement := lSection.Node.Clone;
      lSectionElement.Name := lSection.XmlName;
      if lSectionElement.HasAttribute('inherit') then
        lSectionElement.SetAttribute('inherit', cRdcInheritNone)
      else
      begin
        lSectionElement.SetAttribute('inherit', cRdcInheritNone);
        // inherit als eerste attribuut, zoals RDCMan.
        lSectionElement.Attributes.Move(lSectionElement.Attributes.Count - 1, 0);
      end;
      ClearPassword(lSectionElement);
      Result.AddChild(lSectionElement);
      EmitUnknown(Result, ANode.Unknown, lSection.XmlName, nil, lEmitted);
    end;

    if ANode is TRdcGroup then
      for lIndex := 0 to TRdcGroup(ANode).Count - 1 do
      begin
        lChild := TRdcGroup(ANode)[lIndex];
        if lChild is TRdcGroup then
          Result.AddChild(BuildNode(lChild, 'group'))
        else
          Result.AddChild(BuildNode(lChild, 'server'));
        EmitUnknown(Result, ANode.Unknown, '', lChild, lEmitted);
      end;

    // Onbekende elementen waarvan het anker niet meer bestaat (bijv. sectie nu overgeërfd): achteraan.
    for lUnknown in ANode.Unknown do
      if not lEmitted.Contains(lUnknown) then
        Result.AddChild(lUnknown.Element.Clone);
  finally
    lEmitted.Free;
  end;
end;

function TRdgWriter.BuildList(const AName: string; AList: TRdcNodeRefList): TRdcXmlNode;
var
  lIndex: Integer;
begin
  Result := TRdcXmlNode.Create(AName);
  for lIndex := 0 to AList.Count - 1 do
    Result.AddChild('server', AList.CurrentPath(lIndex));
end;

function TRdgWriter.Build(AFile: TRdcFile): TRdcXmlNode;
var
  lEmitted: TList<TRdcUnknownElement>;
  lUnknown: TRdcUnknownElement;

  procedure EmitRoot(const AAnchor: string);
  var
    lItem: TRdcUnknownElement;
  begin
    for lItem in AFile.RootUnknown do
      if not lEmitted.Contains(lItem) and (lItem.AnchorName = AAnchor) then
      begin
        Result.AddChild(lItem.Element.Clone);
        lEmitted.Add(lItem);
      end;
  end;

begin
  Result := TRdcXmlNode.Create('RDCMan');
  lEmitted := TList<TRdcUnknownElement>.Create;
  try
    Result.Attributes.AddRange(AFile.RootElement.Attributes);
    EmitRoot('');
    Result.AddChild(BuildNode(AFile, 'file'));
    EmitRoot('file');
    if AFile.Connected.Present or (AFile.Connected.Count > 0) then
    begin
      Result.AddChild(BuildList('connected', AFile.Connected));
      EmitRoot('connected');
    end;
    if AFile.Favorites.Present or (AFile.Favorites.Count > 0) then
    begin
      Result.AddChild(BuildList('favorites', AFile.Favorites));
      EmitRoot('favorites');
    end;
    if AFile.RecentlyUsed.Present or (AFile.RecentlyUsed.Count > 0) then
    begin
      Result.AddChild(BuildList('recentlyUsed', AFile.RecentlyUsed));
      EmitRoot('recentlyUsed');
    end;
    for lUnknown in AFile.RootUnknown do
      if not lEmitted.Contains(lUnknown) then
        Result.AddChild(lUnknown.Element.Clone);
  finally
    lEmitted.Free;
  end;
end;

class function TRdcRdgFormat.BuildXml(AFile: TRdcFile): TRdcXmlNode;
var
  lWriter: TRdgWriter;
begin
  lWriter := TRdgWriter.Create;
  try
    Result := lWriter.Build(AFile);
  finally
    lWriter.Free;
  end;
end;

class function TRdcRdgFormat.Write(AFile: TRdcFile): TBytes;
var
  lRoot: TRdcXmlNode;
begin
  lRoot := BuildXml(AFile);
  try
    Result := TRdcXmlWriter.DocumentBytes(lRoot, AFile.XmlFormat);
  finally
    lRoot.Free;
  end;
end;

end.
