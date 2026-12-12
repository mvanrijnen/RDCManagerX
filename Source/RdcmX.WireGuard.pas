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
function RdcWgSplitList(const aText: string): TArray<string>;
/// <summary>32 bytes of standard base64 (a WireGuard key).</summary>
function RdcWgIsValidKey(const aKey: string): Boolean;
/// <summary>host:port or [IPv6]:port; host from a safe character set, not starting with "-".</summary>
function RdcWgIsValidEndpoint(const aEndpoint: string): Boolean;
/// <summary>IPv4/IPv6 address, optionally with /prefix.</summary>
function RdcWgIsValidCidr(const aText: string; aNeedPrefix: Boolean): Boolean;
/// <summary>Checks a definition (not the secrets); False with a reason.</summary>
function RdcWgCheckDef(aDef: TRdcWireGuardDef; out aError: string): Boolean;
/// <summary>Reads a wg-quick .conf. Only the first [Peer] is used (a route needs one server); False with a reason.</summary>
function RdcWgParseConf(const aText: string; out aConf: TRdcWgConf; out aError: string): Boolean;
/// <summary>Id of the tunnel in TRdcTailnetManager (shared with the Tailscale networks, so prefixed).</summary>
function RdcWgManagerId(const aDefId: string): string;
/// <summary>The bridge config for aDef, with the keys from the vault; False with aError (no key, vault locked).</summary>
function RdcBuildWireGuardConfig(aDef: TRdcWireGuardDef; const aSecrets: IRdcSecretAccess; out aConfig: TRdcTailnetConfig; out aError: string): Boolean;
/// <summary>The loopback address of the forwards (a non-loopback value from the file is ignored).</summary>
function RdcWgLocalAddress(aDef: TRdcWireGuardDef): string;

implementation

uses
  System.IOUtils, System.NetEncoding, System.StrUtils, System.SysUtils,
  RdcmX.Lang, RdcmX.Log, RdcmX.NetSafety;

procedure TRdcWgConf.Wipe;
begin
  WipeString(PrivateKey);
  WipeString(PresharedKey);
end;

function RdcWgSplitList(const aText: string): TArray<string>;
var
  lPart: string;
begin
  Result := [];
  for lPart in aText.Split([',', ' ', ';', #9, #13, #10]) do
    if Trim(lPart) <> '' then
      Result := Result + [Trim(lPart)];
end;

function RdcWgIsValidKey(const aKey: string): Boolean;
var
  lBytes: TBytes;
  lChar: Char;
  lKey: string;
begin
  lKey := Trim(aKey);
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

function IsHostChars(const aHost: string): Boolean;
var
  lChar: Char;
begin
  Result := aHost <> '';
  for lChar in aHost do
    if not CharInSet(lChar, ['A'..'Z', 'a'..'z', '0'..'9', '.', '-', '_', ':']) then
      Exit(False);
end;

function RdcWgIsValidEndpoint(const aEndpoint: string): Boolean;
var
  lColon: Integer;
  lHost: string;
  lPort: Integer;
  lText: string;
begin
  lText := Trim(aEndpoint);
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

function IsIPv4(const aText: string): Boolean;
var
  lPart: string;
  lParts: TArray<string>;
  lValue: Integer;
begin
  lParts := aText.Split(['.']);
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

function IsIPv6(const aText: string): Boolean;
var
  lChar: Char;
begin
  // Rough check (the bridge parses it exactly): hex digits and colons, at least two colons.
  Result := (aText <> '') and (Length(aText) <= 45) and (aText.CountChar(':') >= 2);
  for lChar in aText do
    if not CharInSet(lChar, ['0'..'9', 'a'..'f', 'A'..'F', ':', '.']) then
      Exit(False);
end;

function RdcWgIsValidCidr(const aText: string; aNeedPrefix: Boolean): Boolean;
var
  lAddress: string;
  lBits: Integer;
  lSlash: Integer;
  lText: string;
begin
  lText := Trim(aText);
  lSlash := Pos('/', lText);
  if lSlash = 0 then
  begin
    if aNeedPrefix then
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

function CheckList(const aText, aWhat: string; aNeedPrefix, aRequired: Boolean; out aError: string): Boolean;
var
  lItem: string;
  lItems: TArray<string>;
begin
  aError := '';
  lItems := RdcWgSplitList(aText);
  if aRequired and (Length(lItems) = 0) then
  begin
    aError := Format(_('Vul %s in.'), [aWhat]);
    Exit(False);
  end;
  for lItem in lItems do
    if not RdcWgIsValidCidr(lItem, aNeedPrefix) then
    begin
      aError := Format(_('"%s" is geen geldig adres of bereik (%s).'), [lItem, aWhat]);
      Exit(False);
    end;
  Result := True;
end;

function RdcWgCheckDef(aDef: TRdcWireGuardDef; out aError: string): Boolean;
begin
  Result := False;
  if not RdcWgIsValidEndpoint(aDef.Endpoint) then
  begin
    aError := Format(_('Endpoint "%s" is ongeldig: gebruik host:poort, bijv. vpn.example.com:51820.'), [aDef.Endpoint]);
    Exit;
  end;
  if not RdcWgIsValidKey(aDef.ServerPublicKey) then
  begin
    aError := _('De publieke sleutel van de server is ongeldig (44 tekens base64).');
    Exit;
  end;
  if not CheckList(aDef.Addresses, _('het eigen tunneladres'), False, True, aError) then
    Exit;
  if not CheckList(aDef.AllowedIPs, _('AllowedIPs'), True, True, aError) then
    Exit;
  if not CheckList(aDef.Dns, _('de DNS-server'), False, False, aError) then
    Exit;
  if (aDef.KeepAlive < 0) or (aDef.KeepAlive > 3600) then
  begin
    aError := _('Keepalive moet tussen 0 en 3600 seconden liggen.');
    Exit;
  end;
  if (aDef.Mtu <> 0) and ((aDef.Mtu < 1280) or (aDef.Mtu > 9000)) then
  begin
    aError := _('MTU moet 0 (standaard) of tussen 1280 en 9000 zijn.');
    Exit;
  end;
  aError := '';
  Result := True;
end;

function RdcWgParseConf(const aText: string; out aConf: TRdcWgConf; out aError: string): Boolean;
var
  lEqual: Integer;
  lKey: string;
  lLine: string;
  lPeers: Integer;
  lSection: string;
  lValue: string;

  procedure Append(var aList: string; const aItem: string);
  begin
    if aList = '' then
      aList := aItem
    else
      aList := aList + ', ' + aItem;
  end;

  procedure AppendDns(const aItems: string);
  var
    lItem: string;
  begin
    // wg-quick also allows search domains in DNS: only the addresses are used.
    for lItem in RdcWgSplitList(aItems) do
      if RdcWgIsValidCidr(lItem, False) then
        Append(aConf.Dns, lItem);
  end;

begin
  aConf := Default(TRdcWgConf);
  aError := '';
  lSection := '';
  lPeers := 0;
  for lLine in aText.Split([#10]) do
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
        aConf.PrivateKey := lValue
      else if lKey = 'address' then
        Append(aConf.Addresses, lValue)
      else if lKey = 'dns' then
        AppendDns(lValue)
      else if lKey = 'mtu' then
        aConf.Mtu := StrToIntDef(lValue, 0);
    end
    else if (lSection = '[peer]') and (lPeers = 1) then
    begin
      if lKey = 'publickey' then
        aConf.PublicKey := lValue
      else if lKey = 'presharedkey' then
        aConf.PresharedKey := lValue
      else if lKey = 'endpoint' then
        aConf.Endpoint := lValue
      else if lKey = 'allowedips' then
        Append(aConf.AllowedIPs, lValue)
      else if lKey = 'persistentkeepalive' then
        aConf.KeepAlive := StrToIntDef(lValue, 0);
    end;
  end;
  if lPeers = 0 then
    aError := _('Het bestand bevat geen [Peer]-sectie.')
  else if not RdcWgIsValidKey(aConf.PrivateKey) then
    aError := _('Het bestand bevat geen geldige PrivateKey in [Interface].')
  else if not RdcWgIsValidKey(aConf.PublicKey) then
    aError := _('Het bestand bevat geen geldige PublicKey in [Peer].')
  else if (aConf.PresharedKey <> '') and not RdcWgIsValidKey(aConf.PresharedKey) then
    aError := _('De PresharedKey in het bestand is ongeldig.')
  else if aConf.Endpoint = '' then
    aError := _('Het bestand bevat geen Endpoint in [Peer]; zonder endpoint kan RDCManagerX de server niet bereiken.');
  Result := aError = '';
  if not Result then
    aConf.Wipe;
end;

function RdcWgManagerId(const aDefId: string): string;
begin
  Result := 'wg:' + LowerCase(Trim(aDefId));
end;

function RdcWgLocalAddress(aDef: TRdcWireGuardDef): string;
begin
  Result := Trim(aDef.LocalAddress);
  if (Result <> '') and not RdcIsValidLoopbackAddress(Result) then
  begin
    TRdcLog.Write(Format('WireGuard-tunnel "%s": lokaal adres "%s" is geen loopback-adres; %s gebruikt', [aDef.Name, Result, cTsDefaultLocalAddress]));
    Result := '';
  end;
  if Result = '' then
    Result := cTsDefaultLocalAddress;
end;

function RdcBuildWireGuardConfig(aDef: TRdcWireGuardDef; const aSecrets: IRdcSecretAccess; out aConfig: TRdcTailnetConfig; out aError: string): Boolean;
var
  lPskTarget: string;
  lReason: string;
  lTarget: string;
begin
  aConfig := Default(TRdcTailnetConfig);
  if not RdcWgCheckDef(aDef, aError) then
    Exit(False);
  aConfig.Id := RdcWgManagerId(aDef.Id);
  aConfig.Kind := cRdcTunnelWireGuard;
  aConfig.WgPeerPublicKey := Trim(aDef.ServerPublicKey);
  aConfig.WgEndpoint := Trim(aDef.Endpoint);
  aConfig.WgAddresses := RdcWgSplitList(aDef.Addresses);
  aConfig.WgAllowedIPs := RdcWgSplitList(aDef.AllowedIPs);
  aConfig.WgDns := RdcWgSplitList(aDef.Dns);
  aConfig.WgKeepAlive := aDef.KeepAlive;
  aConfig.WgMtu := aDef.Mtu;
  if TRdcLog.Enabled then
    aConfig.LogFile := TPath.Combine(ExtractFilePath(TRdcLog.FileName), Format('wireguard-%s.log', [ExtractFileName(RdcTailnetDir(aDef.Id))]));
  lReason := Format(_('WireGuard-tunnel "%s" gebruikt de sleutel uit de wachtwoordkluis.'), [aDef.Name]);
  lTarget := TRdcPasswordVault.WireGuardKeyTarget(aDef.Id, aDef.Endpoint, aDef.ServerPublicKey);
  if not aSecrets.HasSecret(lTarget) then
  begin
    aError := Format(_('WireGuard-tunnel "%s" heeft op deze pc nog geen private sleutel (of het endpoint of de publieke sleutel van de server is veranderd). Maak of importeer er een via Bestand > WireGuard-tunnels.'), [aDef.Name]);
    Exit(False);
  end;
  if not aSecrets.LoadSecret(lTarget, lReason, aConfig.WgPrivateKey) then
  begin
    aError := _('De private sleutel in de wachtwoordkluis kon niet worden gelezen: het hoofdwachtwoord is niet ingevoerd, of "Wachtwoorden onthouden" staat uit (Bestand > Opties).');
    Exit(False);
  end;
  lPskTarget := TRdcPasswordVault.WireGuardPskTarget(aDef.Id, aDef.Endpoint, aDef.ServerPublicKey);
  if aSecrets.HasSecret(lPskTarget) and not aSecrets.LoadSecret(lPskTarget, lReason, aConfig.WgPresharedKey) then
  begin
    aConfig.Wipe;
    aError := _('De preshared key in de wachtwoordkluis kon niet worden gelezen.');
    Exit(False);
  end;
  Result := True;
end;

end.
