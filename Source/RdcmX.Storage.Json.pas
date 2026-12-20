unit RdcmX.Storage.Json;

(*
  Eigen formaat .rdcx (JSON, System.JSON), alleen bytes <-> model.

  Opbouw (vaste volgorde van keys, ingesprongen met 2 spaties):
    {
      "formatVersion": 1,
      "rdcman": { "programVersion": "2.90", "schemaVersion": "3" },     // voor conversie terug naar .rdg
      "rdgFormat": { "bom": true, "lineBreak": "CRLF", "indent": "  ", "trailingLineBreak": false, "declaration": "..." },
      "credentialsProfiles": { "attributes": {...}, "profiles": [ {...} ] },   // alleen als aanwezig
      "root": { node },
      "connected": [ "pad", ... ], "favorites": [...], "recentlyUsed": [...],   // alleen als aanwezig
      "rootUnknownXml": [ { "anchor": "...", "xml": "<...>" } ],
      "sidecarOrphans": { "pad": {...} },
      "tailnets": [ { "id": "{GUID}", "name": "Thuis", "nodeHostName": "", "ephemeral": true, "controlUrl": "",
                      "localAddress": "" } ],                                   // alleen als aanwezig
      "gateways": [ { "id": "{GUID}", "name": "Werk", "hostName": "rdg.example.com", "port": 0, "usage": "Always",
                      "credsMode": "Session", "authMethod": "NTLM", "userName": "", "domain": "", "tailnetId": "" } ]
    }
  tailnets/gateways (ook in de sidecar): definities per bestand. Geheimen (auth key, state-sleutel,
  gateway-wachtwoord) staan NOOIT hier, maar in de wachtwoordkluis van de pc (op id).
  Node:
    { "type": "file|group|server", "attributes": {...}, "properties": {...}, "settings": { "<sectie>": {...} },
      "children": [ ... ], "unknownXml": [ { "anchor": "properties" | "child:3" | "", "xml": "<...>" } ] }
  Sectie: { "inherit": false, "<element>": "waarde", ... }. Alleen niet-overgeërfde secties worden geschreven.
  Element met attributen of kind-elementen: object met "@attr", "#text" en kind-keys (meerdere gelijknamige
  kinderen als array).

  Afwijking van de opdracht (bewust): velden met de default-waarde worden WEL geschreven als ze in het
  bestand stonden. Anders is .rdg -> .rdcx -> .rdg niet meer byte-identiek (RDCMan schrijft op bestandsniveau
  alle velden, ook defaults).

  Wachtwoorden: nooit. "password" is altijd een lege string.
  formatVersion: hoger dan cRdcxFormatVersion wordt geweigerd; lager wordt gemigreerd (er bestaat nog geen oudere).
*)

interface

uses
  System.Classes, System.JSON, System.SysUtils,
  RdcmX.Model, RdcmX.XmlTree;

const
  cRdcxFormatVersion = 1;

type
  TRdcJsonFormat = class abstract
  public
    class function Read(const ABytes: TBytes; const AFileName: string = ''): TRdcFile; static;
    class function Write(AFile: TRdcFile): TBytes; static;
    // Gedeelde hulpfuncties (ook voor de sidecar)
    class function SectionToJson(ASection: TRdcSettingsGroup): TJSONObject; static;
    class procedure JsonToSection(AObject: TJSONObject; ASection: TRdcSettingsGroup); static;
    class function FormatJson(AValue: TJSONValue): string; static;
    /// <summary>"tailnets"/"gateways" van AFile aan ARoot toevoegen (alleen als er definities zijn).</summary>
    class procedure DefinitionsToJson(AFile: TRdcFile; ARoot: TJSONObject); static;
    /// <summary>"tailnets"/"gateways" uit ARoot in AFile lezen (bestaande worden vervangen).</summary>
    class procedure JsonToDefinitions(ARoot: TJSONObject; AFile: TRdcFile); static;
  end;

implementation

uses
  System.Generics.Collections,
  mvr.Core.Lang,
  RdcmX.Storage.Rdg;

const
  cAttributePrefix = '@';
  cTextKey = '#text';

{ XML-element <-> JSON }

procedure AddAttributesTo(AObject: TJSONObject; ANode: TRdcXmlNode; const ASkip: string = '');
var
  lAttribute: TRdcXmlAttribute;
begin
  for lAttribute in ANode.Attributes do
    if lAttribute.Name <> ASkip then
      AObject.AddPair(cAttributePrefix + lAttribute.Name, lAttribute.Value);
end;

function ElementToJson(ANode: TRdcXmlNode): TJSONValue; forward;

procedure AddChildrenTo(AObject: TJSONObject; ANode: TRdcXmlNode);
var
  lArray: TJSONArray;
  lChild: TRdcXmlNode;
  lCount: Integer;
  lDone: TList<string>;
  lOther: TRdcXmlNode;
begin
  lDone := TList<string>.Create;
  try
    for lChild in ANode.Children do
    begin
      if lDone.Contains(lChild.Name) then
        Continue;
      lDone.Add(lChild.Name);
      lCount := 0;
      for lOther in ANode.Children do
        if lOther.Name = lChild.Name then
          Inc(lCount);
      if lCount = 1 then
        AObject.AddPair(lChild.Name, ElementToJson(lChild))
      else
      begin
        lArray := TJSONArray.Create;
        for lOther in ANode.Children do
          if lOther.Name = lChild.Name then
            lArray.AddElement(ElementToJson(lOther));
        AObject.AddPair(lChild.Name, lArray);
      end;
    end;
  finally
    lDone.Free;
  end;
end;

function ElementToJson(ANode: TRdcXmlNode): TJSONValue;
var
  lObject: TJSONObject;
begin
  if (ANode.Attributes.Count = 0) and (ANode.Children.Count = 0) then
    Exit(TJSONString.Create(ANode.Text));
  lObject := TJSONObject.Create;
  AddAttributesTo(lObject, ANode);
  if ANode.Text <> '' then
    lObject.AddPair(cTextKey, ANode.Text);
  AddChildrenTo(lObject, ANode);
  Result := lObject;
end;

procedure JsonInto(ANode: TRdcXmlNode; AObject: TJSONObject; const ASkip: array of string);
var
  lItem: TJSONValue;
  lPair: TJSONPair;
  lSkip: Boolean;
  lSkipName: string;

  function JsonToElement(const AName: string; AValue: TJSONValue): TRdcXmlNode;
  begin
    Result := TRdcXmlNode.Create(AName);
    if AValue is TJSONObject then
      JsonInto(Result, TJSONObject(AValue), [])
    else if AValue is TJSONString then
      Result.Text := TJSONString(AValue).Value
    else if not (AValue is TJSONNull) then
      Result.Text := AValue.Value;
  end;

begin
  for lPair in AObject do
  begin
    lSkip := False;
    for lSkipName in ASkip do
      if lPair.JsonString.Value = lSkipName then
        lSkip := True;
    if lSkip then
      Continue;
    if lPair.JsonString.Value.StartsWith(cAttributePrefix) then
      ANode.SetAttribute(Copy(lPair.JsonString.Value, 2, MaxInt), lPair.JsonValue.Value)
    else if lPair.JsonString.Value = cTextKey then
      ANode.Text := lPair.JsonValue.Value
    else if lPair.JsonValue is TJSONArray then
    begin
      for lItem in TJSONArray(lPair.JsonValue) do
        ANode.AddChild(JsonToElement(lPair.JsonString.Value, lItem));
    end
    else
      ANode.AddChild(JsonToElement(lPair.JsonString.Value, lPair.JsonValue));
  end;
end;

procedure ClearPasswordElement(ANode: TRdcXmlNode);
var
  lPassword: TRdcXmlNode;
begin
  lPassword := ANode.FindChild('password');
  if lPassword <> nil then
    lPassword.Text := '';
end;

class function TRdcJsonFormat.SectionToJson(ASection: TRdcSettingsGroup): TJSONObject;
var
  lNode: TRdcXmlNode;
begin
  Result := TJSONObject.Create;
  Result.AddPair('inherit', TJSONBool.Create(ASection.Inherit));
  lNode := ASection.Node.Clone;
  try
    ClearPasswordElement(lNode);
    AddAttributesTo(Result, lNode, 'inherit');
    AddChildrenTo(Result, lNode);
  finally
    lNode.Free;
  end;
end;

class procedure TRdcJsonFormat.JsonToSection(AObject: TJSONObject; ASection: TRdcSettingsGroup);
var
  lInherit: TJSONValue;
  lNode: TRdcXmlNode;
begin
  lNode := TRdcXmlNode.Create(ASection.XmlName);
  try
    lInherit := AObject.GetValue('inherit');
    ASection.Inherit := (lInherit is TJSONBool) and TJSONBool(lInherit).AsBoolean;
    if not ASection.Inherit then
      lNode.SetAttribute('inherit', cRdcInheritNone);
    JsonInto(lNode, AObject, ['inherit']);
    ClearPasswordElement(lNode);
  except
    lNode.Free;
    raise;
  end;
  ASection.ReplaceNode(lNode);
end;

class function TRdcJsonFormat.FormatJson(AValue: TJSONValue): string;
begin
  Result := AValue.Format(2);
end;

{ Schrijven }

class procedure TRdcJsonFormat.DefinitionsToJson(AFile: TRdcFile; ARoot: TJSONObject);
var
  lArray: TJSONArray;
  lGateway: TRdcGatewayDef;
  lObject: TJSONObject;
  lSshJump: TRdcSshJumpDef;
  lTailnet: TRdcTailnetDef;
  lWireGuard: TRdcWireGuardDef;
begin
  if AFile.Tailnets.Count > 0 then
  begin
    lArray := TJSONArray.Create;
    for lTailnet in AFile.Tailnets do
    begin
      lObject := TJSONObject.Create;
      lObject.AddPair('id', lTailnet.Id);
      lObject.AddPair('name', lTailnet.Name);
      lObject.AddPair('nodeHostName', lTailnet.NodeHostName);
      lObject.AddPair('ephemeral', TJSONBool.Create(lTailnet.Ephemeral));
      lObject.AddPair('controlUrl', lTailnet.ControlUrl);
      lObject.AddPair('localAddress', lTailnet.LocalAddress);
      lArray.AddElement(lObject);
    end;
    ARoot.AddPair('tailnets', lArray);
  end;
  if AFile.Gateways.Count > 0 then
  begin
    lArray := TJSONArray.Create;
    for lGateway in AFile.Gateways do
    begin
      lObject := TJSONObject.Create;
      lObject.AddPair('id', lGateway.Id);
      lObject.AddPair('name', lGateway.Name);
      lObject.AddPair('hostName', lGateway.HostName);
      lObject.AddPair('port', TJSONNumber.Create(lGateway.Port));
      lObject.AddPair('usage', cRdcGatewayUsageNames[lGateway.Usage]);
      lObject.AddPair('credsMode', cRdcGatewayCredsModeNames[lGateway.CredsMode]);
      lObject.AddPair('authMethod', cRdcGatewayLogonMethodNames[lGateway.AuthMethod]);
      lObject.AddPair('userName', lGateway.UserName);
      lObject.AddPair('domain', lGateway.Domain);
      lObject.AddPair('tailnetId', lGateway.TailnetId);
      lArray.AddElement(lObject);
    end;
    ARoot.AddPair('gateways', lArray);
  end;
  if AFile.WireGuards.Count > 0 then
  begin
    lArray := TJSONArray.Create;
    for lWireGuard in AFile.WireGuards do
    begin
      lObject := TJSONObject.Create;
      lObject.AddPair('id', lWireGuard.Id);
      lObject.AddPair('name', lWireGuard.Name);
      lObject.AddPair('endpoint', lWireGuard.Endpoint);
      lObject.AddPair('serverPublicKey', lWireGuard.ServerPublicKey);
      lObject.AddPair('addresses', lWireGuard.Addresses);
      lObject.AddPair('allowedIps', lWireGuard.AllowedIPs);
      lObject.AddPair('dns', lWireGuard.Dns);
      lObject.AddPair('keepAlive', TJSONNumber.Create(lWireGuard.KeepAlive));
      lObject.AddPair('mtu', TJSONNumber.Create(lWireGuard.Mtu));
      lObject.AddPair('localAddress', lWireGuard.LocalAddress);
      lArray.AddElement(lObject);
    end;
    ARoot.AddPair('wireguards', lArray);
  end;
  if AFile.SshJumps.Count > 0 then
  begin
    lArray := TJSONArray.Create;
    for lSshJump in AFile.SshJumps do
    begin
      lObject := TJSONObject.Create;
      lObject.AddPair('id', lSshJump.Id);
      lObject.AddPair('name', lSshJump.Name);
      lObject.AddPair('hostName', lSshJump.HostName);
      lObject.AddPair('port', TJSONNumber.Create(lSshJump.Port));
      lObject.AddPair('userName', lSshJump.UserName);
      lObject.AddPair('authMethod', cRdcSshJumpAuthNames[lSshJump.AuthMethod]);
      lObject.AddPair('keyFile', lSshJump.KeyFile);
      lObject.AddPair('keyPassphrase', TJSONBool.Create(lSshJump.KeyPassphrase));
      lObject.AddPair('localAddress', lSshJump.LocalAddress);
      lArray.AddElement(lObject);
    end;
    ARoot.AddPair('sshJumps', lArray);
  end;
end;

class procedure TRdcJsonFormat.JsonToDefinitions(ARoot: TJSONObject; AFile: TRdcFile);
var
  lGateway: TRdcGatewayDef;
  lItem: TJSONValue;
  lSshJump: TRdcSshJumpDef;
  lTailnet: TRdcTailnetDef;
  lValue: TJSONValue;
  lWireGuard: TRdcWireGuardDef;
begin
  AFile.Tailnets.Clear;
  AFile.Gateways.Clear;
  AFile.WireGuards.Clear;
  AFile.SshJumps.Clear;
  lValue := ARoot.GetValue('tailnets');
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if (lItem is TJSONObject) and (lItem.GetValue<string>('id', '') <> '') then
      begin
        lTailnet := TRdcTailnetDef.Create;
        lTailnet.Id := lItem.GetValue<string>('id', '');
        lTailnet.Name := lItem.GetValue<string>('name', '');
        lTailnet.NodeHostName := lItem.GetValue<string>('nodeHostName', '');
        lTailnet.Ephemeral := lItem.GetValue<Boolean>('ephemeral', True);
        lTailnet.ControlUrl := lItem.GetValue<string>('controlUrl', '');
        lTailnet.LocalAddress := lItem.GetValue<string>('localAddress', '');
        AFile.Tailnets.Add(lTailnet);
      end;
  lValue := ARoot.GetValue('gateways');
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if (lItem is TJSONObject) and (lItem.GetValue<string>('id', '') <> '') then
      begin
        lGateway := TRdcGatewayDef.Create;
        lGateway.Id := lItem.GetValue<string>('id', '');
        lGateway.Name := lItem.GetValue<string>('name', '');
        lGateway.HostName := lItem.GetValue<string>('hostName', '');
        lGateway.Port := lItem.GetValue<Integer>('port', 0);
        lGateway.Usage := TRdcGatewayUsage(RdcTextToEnum(lItem.GetValue<string>('usage', ''), cRdcGatewayUsageNames, Ord(guAlways)));
        lGateway.CredsMode := TRdcGatewayCredsMode(RdcTextToEnum(lItem.GetValue<string>('credsMode', ''), cRdcGatewayCredsModeNames, Ord(gcmSession)));
        lGateway.AuthMethod := TRdcGatewayLogonMethod(RdcTextToEnum(lItem.GetValue<string>('authMethod', ''), cRdcGatewayLogonMethodNames, Ord(glmNTLM)));
        lGateway.UserName := lItem.GetValue<string>('userName', '');
        lGateway.Domain := lItem.GetValue<string>('domain', '');
        lGateway.TailnetId := lItem.GetValue<string>('tailnetId', '');
        AFile.Gateways.Add(lGateway);
      end;
  lValue := ARoot.GetValue('wireguards');
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if (lItem is TJSONObject) and (lItem.GetValue<string>('id', '') <> '') then
      begin
        lWireGuard := TRdcWireGuardDef.Create;
        lWireGuard.Id := lItem.GetValue<string>('id', '');
        lWireGuard.Name := lItem.GetValue<string>('name', '');
        lWireGuard.Endpoint := lItem.GetValue<string>('endpoint', '');
        lWireGuard.ServerPublicKey := lItem.GetValue<string>('serverPublicKey', '');
        lWireGuard.Addresses := lItem.GetValue<string>('addresses', '');
        lWireGuard.AllowedIPs := lItem.GetValue<string>('allowedIps', '');
        lWireGuard.Dns := lItem.GetValue<string>('dns', '');
        lWireGuard.KeepAlive := lItem.GetValue<Integer>('keepAlive', 0);
        lWireGuard.Mtu := lItem.GetValue<Integer>('mtu', 0);
        lWireGuard.LocalAddress := lItem.GetValue<string>('localAddress', '');
        AFile.WireGuards.Add(lWireGuard);
      end;
  lValue := ARoot.GetValue('sshJumps');
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if (lItem is TJSONObject) and (lItem.GetValue<string>('id', '') <> '') then
      begin
        lSshJump := TRdcSshJumpDef.Create;
        lSshJump.Id := lItem.GetValue<string>('id', '');
        lSshJump.Name := lItem.GetValue<string>('name', '');
        lSshJump.HostName := lItem.GetValue<string>('hostName', '');
        lSshJump.Port := lItem.GetValue<Integer>('port', 0);
        lSshJump.UserName := lItem.GetValue<string>('userName', '');
        lSshJump.AuthMethod := TRdcSshJumpAuth(RdcTextToEnum(lItem.GetValue<string>('authMethod', ''), cRdcSshJumpAuthNames, Ord(sjaAgent)));
        lSshJump.KeyFile := lItem.GetValue<string>('keyFile', '');
        lSshJump.KeyPassphrase := lItem.GetValue<Boolean>('keyPassphrase', False);
        lSshJump.LocalAddress := lItem.GetValue<string>('localAddress', '');
        AFile.SshJumps.Add(lSshJump);
      end;
end;

function UnknownToJson(AUnknown: TObjectList<TRdcUnknownElement>; AParent: TRdcNode): TJSONArray;
var
  lAnchor: string;
  lItem: TJSONObject;
  lUnknown: TRdcUnknownElement;
begin
  Result := TJSONArray.Create;
  for lUnknown in AUnknown do
  begin
    if (lUnknown.AnchorNode <> nil) and (AParent is TRdcGroup) then
      lAnchor := 'child:' + IntToStr(TRdcGroup(AParent).IndexOf(lUnknown.AnchorNode))
    else
      lAnchor := lUnknown.AnchorName;
    lItem := TJSONObject.Create;
    lItem.AddPair('anchor', lAnchor);
    lItem.AddPair('xml', TRdcXmlWriter.CompactText(lUnknown.Element));
    Result.AddElement(lItem);
  end;
end;

function NodeToJson(ANode: TRdcNode): TJSONObject;
var
  lAttributes: TJSONObject;
  lChildren: TJSONArray;
  lIndex: Integer;
  lProperties: TJSONObject;
  lSection: TRdcSettingsGroup;
  lSettings: TJSONObject;
begin
  Result := TJSONObject.Create;
  if ANode is TRdcFile then
    Result.AddPair('type', 'file')
  else if ANode is TRdcGroup then
    Result.AddPair('type', 'group')
  else
    Result.AddPair('type', 'server');

  if ANode.ElementAttributes.Attributes.Count > 0 then
  begin
    lAttributes := TJSONObject.Create;
    AddAttributesTo(lAttributes, ANode.ElementAttributes);
    Result.AddPair('attributes', lAttributes);
  end;

  lProperties := TJSONObject.Create;
  AddAttributesTo(lProperties, ANode.Properties);
  AddChildrenTo(lProperties, ANode.Properties);
  Result.AddPair('properties', lProperties);

  lSettings := TJSONObject.Create;
  for lSection in ANode.Settings.Groups do
    if not lSection.Inherit then
      lSettings.AddPair(lSection.XmlName, TRdcJsonFormat.SectionToJson(lSection));
  Result.AddPair('settings', lSettings);

  if ANode is TRdcGroup then
  begin
    lChildren := TJSONArray.Create;
    for lIndex := 0 to TRdcGroup(ANode).Count - 1 do
      lChildren.AddElement(NodeToJson(TRdcGroup(ANode)[lIndex]));
    Result.AddPair('children', lChildren);
  end;

  if ANode.Unknown.Count > 0 then
    Result.AddPair('unknownXml', UnknownToJson(ANode.Unknown, ANode));
end;

function RefListToJson(AList: TRdcNodeRefList): TJSONArray;
var
  lIndex: Integer;
begin
  Result := TJSONArray.Create;
  for lIndex := 0 to AList.Count - 1 do
    Result.Add(AList.CurrentPath(lIndex));
end;

function LineBreakName(const ALineBreak: string): string;
begin
  if ALineBreak = #10 then
    Result := 'LF'
  else
    Result := 'CRLF';
end;

class function TRdcJsonFormat.Write(AFile: TRdcFile): TBytes;
var
  lFormat: TJSONObject;
  lOrphans: TJSONObject;
  lPair: TPair<string, string>;
  lProfile: TRdcCredentialProfile;
  lProfiles: TJSONArray;
  lProfilesObject: TJSONObject;
  lRdcman: TJSONObject;
  lRoot: TJSONObject;
  lAttributes: TJSONObject;
begin
  lRoot := TJSONObject.Create;
  try
    lRoot.AddPair('formatVersion', TJSONNumber.Create(cRdcxFormatVersion));

    lRdcman := TJSONObject.Create;
    AddAttributesTo(lRdcman, AFile.RootElement);
    lRoot.AddPair('rdcman', lRdcman);

    lFormat := TJSONObject.Create;
    lFormat.AddPair('bom', TJSONBool.Create(AFile.XmlFormat.HasBom));
    lFormat.AddPair('lineBreak', LineBreakName(AFile.XmlFormat.LineBreak));
    lFormat.AddPair('indent', AFile.XmlFormat.Indent);
    lFormat.AddPair('trailingLineBreak', TJSONBool.Create(AFile.XmlFormat.TrailingLineBreak));
    lFormat.AddPair('declaration', AFile.XmlFormat.Declaration);
    lRoot.AddPair('rdgFormat', lFormat);

    if (AFile.ProfilesElement <> nil) or (AFile.Profiles.Count > 0) then
    begin
      lProfilesObject := TJSONObject.Create;
      lAttributes := TJSONObject.Create;
      if AFile.ProfilesElement <> nil then
        AddAttributesTo(lAttributes, AFile.ProfilesElement);
      lProfilesObject.AddPair('attributes', lAttributes);
      lProfiles := TJSONArray.Create;
      for lProfile in AFile.Profiles do
        lProfiles.AddElement(TRdcJsonFormat.SectionToJson(lProfile));
      lProfilesObject.AddPair('profiles', lProfiles);
      lRoot.AddPair('credentialsProfiles', lProfilesObject);
    end;

    lRoot.AddPair('root', NodeToJson(AFile));

    if AFile.Connected.Present or (AFile.Connected.Count > 0) then
      lRoot.AddPair('connected', RefListToJson(AFile.Connected));
    if AFile.Favorites.Present or (AFile.Favorites.Count > 0) then
      lRoot.AddPair('favorites', RefListToJson(AFile.Favorites));
    if AFile.RecentlyUsed.Present or (AFile.RecentlyUsed.Count > 0) then
      lRoot.AddPair('recentlyUsed', RefListToJson(AFile.RecentlyUsed));
    if AFile.RootUnknown.Count > 0 then
      lRoot.AddPair('rootUnknownXml', UnknownToJson(AFile.RootUnknown, nil));

    if AFile.SidecarOrphans.Count > 0 then
    begin
      lOrphans := TJSONObject.Create;
      for lPair in AFile.SidecarOrphans do
        lOrphans.AddPair(lPair.Key, TJSONObject.ParseJSONValue(lPair.Value));
      lRoot.AddPair('sidecarOrphans', lOrphans);
    end;

    TRdcJsonFormat.DefinitionsToJson(AFile, lRoot);

    Result := TEncoding.UTF8.GetBytes(TRdcJsonFormat.FormatJson(lRoot));
  finally
    lRoot.Free;
  end;
end;

{ Lezen }

type
  TJsonReader = class
  private
    FFile: TRdcFile;
    FPending: TList<TPair<TRdcNodeRefList, string>>;
    procedure ReadNode(ANode: TRdcNode; AObject: TJSONObject);
    procedure ReadUnknown(ANode: TRdcNode; AArray: TJSONArray; ATarget: TObjectList<TRdcUnknownElement>);
    procedure ReadRefList(ARoot: TJSONObject; const AKey: string; AList: TRdcNodeRefList);
  public
    function Read(ARoot: TJSONObject; const AFileName: string): TRdcFile;
  end;

procedure TJsonReader.ReadUnknown(ANode: TRdcNode; AArray: TJSONArray; ATarget: TObjectList<TRdcUnknownElement>);
var
  lAnchor: string;
  lChildIndex: Integer;
  lItem: TJSONValue;
  lUnknown: TRdcUnknownElement;
begin
  for lItem in AArray do
  begin
    if not (lItem is TJSONObject) then
      Continue;
    lUnknown := TRdcUnknownElement.Create;
    lUnknown.Element := TRdcRdgFormat.ParseXmlText(TJSONObject(lItem).GetValue<string>('xml'));
    lAnchor := TJSONObject(lItem).GetValue<string>('anchor', '');
    if lAnchor.StartsWith('child:') and (ANode is TRdcGroup) and TryStrToInt(Copy(lAnchor, 7, MaxInt), lChildIndex) and (lChildIndex >= 0) and (lChildIndex < TRdcGroup(ANode).Count) then
      lUnknown.AnchorNode := TRdcGroup(ANode)[lChildIndex]
    else
      lUnknown.AnchorName := lAnchor;
    ATarget.Add(lUnknown);
  end;
end;

procedure TJsonReader.ReadNode(ANode: TRdcNode; AObject: TJSONObject);
var
  lChild: TRdcNode;
  lChildren: TJSONArray;
  lItem: TJSONValue;
  lPair: TJSONPair;
  lSection: TRdcSettingsGroup;
  lSettings: TJSONObject;
  lType: string;
  lValue: TJSONValue;
begin
  lValue := AObject.GetValue('attributes');
  if lValue is TJSONObject then
    for lPair in TJSONObject(lValue) do
      ANode.ElementAttributes.SetAttribute(Copy(lPair.JsonString.Value, 2, MaxInt), lPair.JsonValue.Value);

  ANode.Properties.Children.Clear;
  ANode.Properties.Attributes.Clear;
  lValue := AObject.GetValue('properties');
  if lValue is TJSONObject then
    JsonInto(ANode.Properties, TJSONObject(lValue), []);

  lSettings := AObject.GetValue('settings') as TJSONObject;
  if lSettings <> nil then
    for lPair in lSettings do
    begin
      lSection := ANode.Settings.FindByXmlName(lPair.JsonString.Value);
      if (lSection <> nil) and (lPair.JsonValue is TJSONObject) then
        TRdcJsonFormat.JsonToSection(TJSONObject(lPair.JsonValue), lSection)
      else
        FFile.Warnings.Add(Format(_('Onbekende instellingsgroep "%s" bij "%s" genegeerd.'), [lPair.JsonString.Value, ANode.Caption]));
    end;

  lChildren := AObject.GetValue('children') as TJSONArray;
  if (lChildren <> nil) and (ANode is TRdcGroup) then
    for lItem in lChildren do
    begin
      if not (lItem is TJSONObject) then
        Continue;
      lType := TJSONObject(lItem).GetValue<string>('type', 'server');
      if lType = 'group' then
        lChild := TRdcGroup.Create('')
      else
        lChild := TRdcServer.Create('');
      TRdcGroup(ANode).Add(lChild);
      ReadNode(lChild, TJSONObject(lItem));
    end;

  lValue := AObject.GetValue('unknownXml');
  if lValue is TJSONArray then
    ReadUnknown(ANode, TJSONArray(lValue), ANode.Unknown);
end;

procedure TJsonReader.ReadRefList(ARoot: TJSONObject; const AKey: string; AList: TRdcNodeRefList);
var
  lItem: TJSONValue;
  lValue: TJSONValue;
begin
  lValue := ARoot.GetValue(AKey);
  AList.Present := lValue is TJSONArray;
  if not AList.Present then
    Exit;
  for lItem in TJSONArray(lValue) do
    FPending.Add(TPair<TRdcNodeRefList, string>.Create(AList, lItem.Value));
end;

function TJsonReader.Read(ARoot: TJSONObject; const AFileName: string): TRdcFile;
var
  lFormat: TRdcXmlFormat;
  lItem: TJSONValue;
  lNode: TRdcNode;
  lPair: TJSONPair;
  lPending: TPair<TRdcNodeRefList, string>;
  lProfile: TRdcCredentialProfile;
  lProfilesObject: TJSONObject;
  lValue: TJSONValue;
  lVersion: Integer;
begin
  lVersion := ARoot.GetValue<Integer>('formatVersion', 0);
  if lVersion > cRdcxFormatVersion then
    raise ERdcFormatError.CreateFmt(_('%s is gemaakt met een nieuwere versie van RDCManX (formatVersion %d); deze versie ondersteunt t/m formatVersion %d.'), [AFileName, lVersion, cRdcxFormatVersion]);
  if lVersion < 1 then
    raise ERdcFormatError.CreateFmt(_('%s is geen geldig .rdcx-bestand (formatVersion ontbreekt).'), [AFileName]);
  // Migratie van oudere formatVersions komt hier zodra die er zijn.

  FFile := TRdcFile.Create('');
  FPending := TList<TPair<TRdcNodeRefList, string>>.Create;
  try
    try
      FFile.Format := ffRdcx;
      FFile.RootElement.Attributes.Clear;
      lValue := ARoot.GetValue('rdcman');
      if lValue is TJSONObject then
        for lPair in TJSONObject(lValue) do
          FFile.RootElement.SetAttribute(Copy(lPair.JsonString.Value, 2, MaxInt), lPair.JsonValue.Value);

      lFormat := TRdcXmlFormat.RdcmanDefault;
      lValue := ARoot.GetValue('rdgFormat');
      if lValue is TJSONObject then
      begin
        lFormat.HasBom := TJSONObject(lValue).GetValue<Boolean>('bom', True);
        if TJSONObject(lValue).GetValue<string>('lineBreak', 'CRLF') = 'LF' then
          lFormat.LineBreak := #10;
        lFormat.Indent := TJSONObject(lValue).GetValue<string>('indent', '  ');
        lFormat.TrailingLineBreak := TJSONObject(lValue).GetValue<Boolean>('trailingLineBreak', False);
        lFormat.Declaration := TJSONObject(lValue).GetValue<string>('declaration', lFormat.Declaration);
      end;
      FFile.XmlFormat := lFormat;

      lValue := ARoot.GetValue('credentialsProfiles');
      if lValue is TJSONObject then
      begin
        lProfilesObject := TJSONObject(lValue);
        FFile.ProfilesElement := TRdcXmlNode.Create('credentialsProfiles');
        lValue := lProfilesObject.GetValue('attributes');
        if lValue is TJSONObject then
          for lPair in TJSONObject(lValue) do
            FFile.ProfilesElement.SetAttribute(Copy(lPair.JsonString.Value, 2, MaxInt), lPair.JsonValue.Value);
        lValue := lProfilesObject.GetValue('profiles');
        if lValue is TJSONArray then
          for lItem in TJSONArray(lValue) do
            if lItem is TJSONObject then
            begin
              lProfile := TRdcCredentialProfile.Create;
              TRdcJsonFormat.JsonToSection(TJSONObject(lItem), lProfile);
              FFile.Profiles.Add(lProfile);
            end;
      end;

      lValue := ARoot.GetValue('root');
      if not (lValue is TJSONObject) then
        raise ERdcFormatError.CreateFmt(_('%s bevat geen "root".'), [AFileName]);
      ReadNode(FFile, TJSONObject(lValue));

      ReadRefList(ARoot, 'connected', FFile.Connected);
      ReadRefList(ARoot, 'favorites', FFile.Favorites);
      ReadRefList(ARoot, 'recentlyUsed', FFile.RecentlyUsed);
      for lPending in FPending do
      begin
        lNode := FFile.FindByPath(lPending.Value);
        if lNode = nil then
          FFile.Warnings.Add(Format(_('Pad "%s" verwijst niet naar een bestaande node; wordt ongewijzigd bewaard.'), [lPending.Value]));
        lPending.Key.AddPath(lPending.Value, lNode);
      end;

      lValue := ARoot.GetValue('rootUnknownXml');
      if lValue is TJSONArray then
        ReadUnknown(nil, TJSONArray(lValue), FFile.RootUnknown);

      lValue := ARoot.GetValue('sidecarOrphans');
      if lValue is TJSONObject then
        for lPair in TJSONObject(lValue) do
          FFile.SidecarOrphans.AddOrSetValue(lPair.JsonString.Value, lPair.JsonValue.ToJSON);

      TRdcJsonFormat.JsonToDefinitions(ARoot, FFile);

      FFile.Modified := False;
      Result := FFile;
    except
      FFile.Free;
      raise;
    end;
  finally
    FPending.Free;
  end;
end;

class function TRdcJsonFormat.Read(const ABytes: TBytes; const AFileName: string): TRdcFile;
var
  lReader: TJsonReader;
  lValue: TJSONValue;
begin
  lValue := TJSONObject.ParseJSONValue(ABytes, 0, True);
  if not (lValue is TJSONObject) then
  begin
    lValue.Free;
    raise ERdcFormatError.CreateFmt(_('%s is geen geldig JSON-object.'), [AFileName]);
  end;
  lReader := TJsonReader.Create;
  try
    Result := lReader.Read(TJSONObject(lValue), AFileName);
  finally
    lReader.Free;
    lValue.Free;
  end;
end;

end.
