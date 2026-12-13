unit RdcmX.WireGuard;

{
  WireGuard route (issue #8): helpers without VCL, so the tests can check them.
  - The tunnel runs in tsbridge.dll (wireguard-go with a userspace network stack: no driver, no admin rights, no
    routes or DNS changes on this PC), behind the same handles as a Tailscale node (TRdcTailnetConfig.Kind).
  - The definition (endpoint, server public key, addresses, AllowedIPs, DNS) is in the file; the private key and the
    preshared key only in the vault, bound to id + endpoint + the server's public key.
  - Every value from a file is validated again before use: keys must be 32 bytes of base64, the endpoint host:port,
    addresses and ranges must parse.
  - RdcWgParseConf reads a wg-quick .conf ([Interface] + one [Peer]); the keys it finds go to the vault, never into the
    file.
}

interface

uses
  RdcmX.Credentials, RdcmX.Model, RdcmX.Tailscale;

type
  /// <summary>What a wg-quick .conf holds. PrivateKey and PresharedKey are secrets: wipe them after use.</summary>
  TRdcWgConf = record
    PrivateKey: string;
    PresharedKey: string;
    PublicKey: string;
    Endpoint: string;
    Addresses: string;
    AllowedIPs: string;
    Dns: string;
    KeepAlive: Integer;
    Mtu: Integer;
    procedure Wipe;
  end;

/// <summary>Comma or space separated list, trimmed, without empty entries.</summary>
function RdcWgSplitList(const AText: string): TArray<string>;
/// <summary>32 bytes of standard base64 (a WireGuard key).</summary>
function RdcWgIsValidKey(const AKey: string): Boolean;
/// <summary>host:port or [IPv6]:port; host from a safe character set, not starting with "-".</summary>
function RdcWgIsValidEndpoint(const AEndpoint: string): Boolean;
/// <summary>IPv4/IPv6 address, optionally with /prefix.</summary>
function RdcWgIsValidCidr(const AText: string; ANeedPrefix: Boolean): Boolean;
/// <summary>Checks a definition (not the secrets); False with a reason.</summary>
function RdcWgCheckDef(ADef: TRdcWireGuardDef; out AError: string): Boolean;
/// <summary>Reads a wg-quick .conf. Only the first [Peer] is used (a route needs one server); False with a reason.</summary>
function RdcWgParseConf(const AText: string; out AConf: TRdcWgConf; out AError: string): Boolean;
/// <summary>Id of the tunnel in TRdcTailnetManager (shared with the Tailscale networks, so prefixed).</summary>
function RdcWgManagerId(const ADefId: string): string;
/// <summary>The bridge config for ADef, with the keys from the vault; False with AError (no key, vault locked).</summary>
function RdcBuildWireGuardConfig(ADef: TRdcWireGuardDef; const ASecrets: IRdcSecretAccess; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;
/// <summary>The loopback address of the forwards (a non-loopback value from the file is ignored).</summary>
function RdcWgLocalAddress(ADef: TRdcWireGuardDef): string;

implementation

uses
  System.IOUtils, System.NetEncoding, System.StrUtils, System.SysUtils,
  mvr.Core.Lang,
  mvr.Core.Url,
  RdcmX.Log;

procedure TRdcWgConf.Wipe;
begin
  WipeString(PrivateKey);
  WipeString(PresharedKey);
end;

function RdcWgSplitList(const AText: string): TArray<string>;
var
  lPart: string;
begin
  Result := [];
  for lPart in AText.Split([',', ' ', ';', #9, #13, #10]) do
    if Trim(lPart) <> '' then
      Result := Result + [Trim(lPart)];
end;

function RdcWgIsValidKey(const AKey: string): Boolean;
var
  lBytes: TBytes;
  lChar: Char;
  lKey: string;
begin
  lKey := Trim(AKey);
  if Length(lKey) <> 44 then
    Exit(False);
  for lChar in lKey do
    if not CharInSet(lChar, ['A'..'Z', 'a'..'z', '0'..'9', '+', '/', '=']) then
      Exit(False);
  try
    lBytes := TNetEncoding.Base64.DecodeStringToBytes(lKey);
  except
    Exit(False);
  end;
  Result := Length(lBytes) = 32;
  if Length(lBytes) > 0 then
    FillChar(lBytes[0], Length(lBytes), 0);
end;

function IsHostChars(const AHost: string): Boolean;
var
  lChar: Char;
begin
  Result := AHost <> '';
  for lChar in AHost do
    if not CharInSet(lChar, ['A'..'Z', 'a'..'z', '0'..'9', '.', '-', '_', ':']) then
      Exit(False);
end;

function RdcWgIsValidEndpoint(const AEndpoint: string): Boolean;
var
  lColon: Integer;
  lHost: string;
  lPort: Integer;
  lText: string;
begin
  lText := Trim(AEndpoint);
  if lText.StartsWith('[') then
  begin
    lColon := Pos(']:', lText);
    if lColon = 0 then
      Exit(False);
    lHost := Copy(lText, 2, lColon - 2);
    lPort := StrToIntDef(Copy(lText, lColon + 2, MaxInt), 0);
  end
  else
  begin
    lColon := LastDelimiter(':', lText);
    if (lColon = 0) or (Pos(':', Copy(lText, 1, lColon - 1)) > 0) then
      Exit(False);
    lHost := Copy(lText, 1, lColon - 1);
    lPort := StrToIntDef(Copy(lText, lColon + 1, MaxInt), 0);
  end;
  Result := IsHostChars(lHost) and not lHost.StartsWith('-') and (lPort >= 1) and (lPort <= 65535);
end;

function IsIPv4(const AText: string): Boolean;
var
  lPart: string;
  lParts: TArray<string>;
  lValue: Integer;
begin
  lParts := AText.Split(['.']);
  if Length(lParts) <> 4 then
    Exit(False);
  for lPart in lParts do
  begin
    if (lPart = '') or (Length(lPart) > 3) then
      Exit(False);
    lValue := StrToIntDef(lPart, -1);
    if (lValue < 0) or (lValue > 255) then
      Exit(False);
  end;
  Result := True;
end;

function IsIPv6(const AText: string): Boolean;
var
  lChar: Char;
begin
  // Rough check (the bridge parses it exactly): hex digits and colons, at least two colons.
  Result := (AText <> '') and (Length(AText) <= 45) and (AText.CountChar(':') >= 2);
  for lChar in AText do
    if not CharInSet(lChar, ['0'..'9', 'a'..'f', 'A'..'F', ':', '.']) then
      Exit(False);
end;

function RdcWgIsValidCidr(const AText: string; ANeedPrefix: Boolean): Boolean;
var
  lAddress: string;
  lBits: Integer;
  lSlash: Integer;
  lText: string;
begin
  lText := Trim(AText);
  lSlash := Pos('/', lText);
  if lSlash = 0 then
  begin
    if ANeedPrefix then
      Exit(False);
    Exit(IsIPv4(lText) or IsIPv6(lText));
  end;
  lAddress := Copy(lText, 1, lSlash - 1);
  lBits := StrToIntDef(Copy(lText, lSlash + 1, MaxInt), -1);
  if IsIPv4(lAddress) then
    Result := (lBits >= 0) and (lBits <= 32)
  else if IsIPv6(lAddress) then
    Result := (lBits >= 0) and (lBits <= 128)
  else
    Result := False;
end;

function CheckList(const AText, AWhat: string; ANeedPrefix, ARequired: Boolean; out AError: string): Boolean;
var
  lItem: string;
  lItems: TArray<string>;
begin
  AError := '';
  lItems := RdcWgSplitList(AText);
  if ARequired and (Length(lItems) = 0) then
  begin
    AError := Format(_('Vul %s in.'), [AWhat]);
    Exit(False);
  end;
  for lItem in lItems do
    if not RdcWgIsValidCidr(lItem, ANeedPrefix) then
    begin
      AError := Format(_('"%s" is geen geldig adres of bereik (%s).'), [lItem, AWhat]);
      Exit(False);
    end;
  Result := True;
end;

function RdcWgCheckDef(ADef: TRdcWireGuardDef; out AError: string): Boolean;
begin
  Result := False;
  if not RdcWgIsValidEndpoint(ADef.Endpoint) then
  begin
    AError := Format(_('Endpoint "%s" is ongeldig: gebruik host:poort, bijv. vpn.example.com:51820.'), [ADef.Endpoint]);
    Exit;
  end;
  if not RdcWgIsValidKey(ADef.ServerPublicKey) then
  begin
    AError := _('De publieke sleutel van de server is ongeldig (44 tekens base64).');
    Exit;
  end;
  if not CheckList(ADef.Addresses, _('het eigen tunneladres'), False, True, AError) then
    Exit;
  if not CheckList(ADef.AllowedIPs, _('AllowedIPs'), True, True, AError) then
    Exit;
  if not CheckList(ADef.Dns, _('de DNS-server'), False, False, AError) then
    Exit;
  if (ADef.KeepAlive < 0) or (ADef.KeepAlive > 3600) then
  begin
    AError := _('Keepalive moet tussen 0 en 3600 seconden liggen.');
    Exit;
  end;
  if (ADef.Mtu <> 0) and ((ADef.Mtu < 1280) or (ADef.Mtu > 9000)) then
  begin
    AError := _('MTU moet 0 (standaard) of tussen 1280 en 9000 zijn.');
    Exit;
  end;
  AError := '';
  Result := True;
end;

function RdcWgParseConf(const AText: string; out AConf: TRdcWgConf; out AError: string): Boolean;
var
  lEqual: Integer;
  lKey: string;
  lLine: string;
  lPeers: Integer;
  lSection: string;
  lValue: string;

  procedure Append(var AList: string; const AItem: string);
  begin
    if AList = '' then
      AList := AItem
    else
      AList := AList + ', ' + AItem;
  end;

  procedure AppendDns(const AItems: string);
  var
    lItem: string;
  begin
    // wg-quick also allows search domains in DNS: only the addresses are used.
    for lItem in RdcWgSplitList(AItems) do
      if RdcWgIsValidCidr(lItem, False) then
        Append(AConf.Dns, lItem);
  end;

begin
  AConf := Default(TRdcWgConf);
  AError := '';
  lSection := '';
  lPeers := 0;
  for lLine in AText.Split([#10]) do
  begin
    lValue := Trim(lLine);
    if (lValue = '') or lValue.StartsWith('#') or lValue.StartsWith(';') then
      Continue;
    if lValue.StartsWith('[') then
    begin
      lSection := LowerCase(lValue);
      if lSection = '[peer]' then
        Inc(lPeers);
      Continue;
    end;
    lEqual := Pos('=', lValue);
    if lEqual = 0 then
      Continue;
    lKey := LowerCase(Trim(Copy(lValue, 1, lEqual - 1)));
    lValue := Trim(Copy(lValue, lEqual + 1, MaxInt));
    if lSection = '[interface]' then
    begin
      if lKey = 'privatekey' then
        AConf.PrivateKey := lValue
      else if lKey = 'address' then
        Append(AConf.Addresses, lValue)
      else if lKey = 'dns' then
        AppendDns(lValue)
      else if lKey = 'mtu' then
        AConf.Mtu := StrToIntDef(lValue, 0);
    end
    else if (lSection = '[peer]') and (lPeers = 1) then
    begin
      if lKey = 'publickey' then
        AConf.PublicKey := lValue
      else if lKey = 'presharedkey' then
        AConf.PresharedKey := lValue
      else if lKey = 'endpoint' then
        AConf.Endpoint := lValue
      else if lKey = 'allowedips' then
        Append(AConf.AllowedIPs, lValue)
      else if lKey = 'persistentkeepalive' then
        AConf.KeepAlive := StrToIntDef(lValue, 0);
    end;
  end;
  if lPeers = 0 then
    AError := _('Het bestand bevat geen [Peer]-sectie.')
  else if not RdcWgIsValidKey(AConf.PrivateKey) then
    AError := _('Het bestand bevat geen geldige PrivateKey in [Interface].')
  else if not RdcWgIsValidKey(AConf.PublicKey) then
    AError := _('Het bestand bevat geen geldige PublicKey in [Peer].')
  else if (AConf.PresharedKey <> '') and not RdcWgIsValidKey(AConf.PresharedKey) then
    AError := _('De PresharedKey in het bestand is ongeldig.')
  else if AConf.Endpoint = '' then
    AError := _('Het bestand bevat geen Endpoint in [Peer]; zonder endpoint kan RDCManagerX de server niet bereiken.');
  Result := AError = '';
  if not Result then
    AConf.Wipe;
end;

function RdcWgManagerId(const ADefId: string): string;
begin
  Result := 'wg:' + LowerCase(Trim(ADefId));
end;

function RdcWgLocalAddress(ADef: TRdcWireGuardDef): string;
begin
  Result := Trim(ADef.LocalAddress);
  if (Result <> '') and not TUrl.IsLoopbackIPv4(Result) then
  begin
    TRdcLog.Write(Format('WireGuard-tunnel "%s": lokaal adres "%s" is geen loopback-adres; %s gebruikt', [ADef.Name, Result, cTsDefaultLocalAddress]));
    Result := '';
  end;
  if Result = '' then
    Result := cTsDefaultLocalAddress;
end;

function RdcBuildWireGuardConfig(ADef: TRdcWireGuardDef; const ASecrets: IRdcSecretAccess; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;
var
  lPskTarget: string;
  lReason: string;
  lTarget: string;
begin
  AConfig := Default(TRdcTailnetConfig);
  if not RdcWgCheckDef(ADef, AError) then
    Exit(False);
  AConfig.Id := RdcWgManagerId(ADef.Id);
  AConfig.Kind := cRdcTunnelWireGuard;
  AConfig.WgPeerPublicKey := Trim(ADef.ServerPublicKey);
  AConfig.WgEndpoint := Trim(ADef.Endpoint);
  AConfig.WgAddresses := RdcWgSplitList(ADef.Addresses);
  AConfig.WgAllowedIPs := RdcWgSplitList(ADef.AllowedIPs);
  AConfig.WgDns := RdcWgSplitList(ADef.Dns);
  AConfig.WgKeepAlive := ADef.KeepAlive;
  AConfig.WgMtu := ADef.Mtu;
  if TRdcLog.Enabled then
    AConfig.LogFile := TPath.Combine(ExtractFilePath(TRdcLog.FileName), Format('wireguard-%s.log', [ExtractFileName(RdcTailnetDir(ADef.Id))]));
  lReason := Format(_('WireGuard-tunnel "%s" gebruikt de sleutel uit de wachtwoordkluis.'), [ADef.Name]);
  lTarget := TRdcPasswordVault.WireGuardKeyTarget(ADef.Id, ADef.Endpoint, ADef.ServerPublicKey);
  if not ASecrets.HasSecret(lTarget) then
  begin
    AError := Format(_('WireGuard-tunnel "%s" heeft op deze pc nog geen private sleutel (of het endpoint of de publieke sleutel van de server is veranderd). Maak of importeer er een via Bestand > WireGuard-tunnels.'), [ADef.Name]);
    Exit(False);
  end;
  if not ASecrets.LoadSecret(lTarget, lReason, AConfig.WgPrivateKey) then
  begin
    AError := _('De private sleutel in de wachtwoordkluis kon niet worden gelezen: het hoofdwachtwoord is niet ingevoerd, of "Wachtwoorden onthouden" staat uit (Bestand > Opties).');
    Exit(False);
  end;
  lPskTarget := TRdcPasswordVault.WireGuardPskTarget(ADef.Id, ADef.Endpoint, ADef.ServerPublicKey);
  if ASecrets.HasSecret(lPskTarget) and not ASecrets.LoadSecret(lPskTarget, lReason, AConfig.WgPresharedKey) then
  begin
    AConfig.Wipe;
    AError := _('De preshared key in de wachtwoordkluis kon niet worden gelezen.');
    Exit(False);
  end;
  Result := True;
end;

end.
