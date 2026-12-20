unit RdcmX.SshJump;

{
  SSH jump host route (issue #49): helpers without VCL, so the tests can check them.
  - The SSH connection runs in tsbridge.dll (golang.org/x/crypto/ssh), behind the same handles as a Tailscale node
    (TRdcTailnetConfig.Kind = cRdcTunnelSsh). Every forward opens a direct-tcpip channel to its target; no ssh.exe -L,
    which would open a port for every local process (#44).
  - The definition (host, port, user, method, key file) is in the file; the password or key passphrase only in the
    vault, bound to id + host:port + user (TRdcPasswordVault.SshJumpSecretTarget).
  - The jump host's key is checked by the bridge against the user's known_hosts; an unknown key is only accepted after
    the user approved its fingerprint (RdcmX.Route.SshJump), a changed key never.
  - Every value from a file is validated again before use (the bridge checks it too).
}

interface

uses
  RdcmX.Model, RdcmX.Tailscale;

type
  /// <summary>What TsSshProbeHostKey reports about a jump host's key.</summary>
  TRdcSshHostKeyStatus = (shkError, shkKnown, shkUnknown, shkChanged);

  TRdcSshHostKeyInfo = record
    Status: TRdcSshHostKeyStatus;
    Fingerprint: string;
    KeyType: string;
    Error: string;
    class function FromJson(const AJson: string): TRdcSshHostKeyInfo; static;
  end;

/// <summary>Id of the connection in TRdcTailnetManager (shared with the tunnels, so prefixed).</summary>
/// <summary>The manager id of a jump host connection: the definition id plus a hash of where and how it logs on, so a
/// changed definition gets a connection of its own while sessions on the old one keep it.</summary>
function RdcSshJumpManagerId(ADef: TRdcSshJumpDef): string;
/// <summary>The loopback address of the forwards (a non-loopback value from the file is ignored).</summary>
function RdcSshJumpLocalAddress(ADef: TRdcSshJumpDef): string;
/// <summary>Checks a definition (not the secret); False with a reason.</summary>
function RdcSshJumpCheckDef(ADef: TRdcSshJumpDef; out AError: string): Boolean;
/// <summary>The definition needs a secret: the password, or the key passphrase.</summary>
function RdcSshJumpNeedsSecret(ADef: TRdcSshJumpDef): Boolean;
/// <summary>The vault target of that secret.</summary>
function RdcSshJumpSecretTarget(ADef: TRdcSshJumpDef): string;
/// <summary>The bridge config for ADef without the secret and without an approved host key; False with AError.</summary>
function RdcBuildSshJumpConfig(ADef: TRdcSshJumpDef; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;
/// <summary>Puts the secret into the config (password or passphrase, by method).</summary>
procedure RdcSshJumpSetSecret(ADef: TRdcSshJumpDef; var AConfig: TRdcTailnetConfig; const ASecret: string);
/// <summary>A target host as the jump host reaches it: a host name or IP address (IPv6 with or without brackets).</summary>
function RdcSshIsValidTargetHost(const AHost: string): Boolean;
/// <summary>Caption of a method for lists and messages, in the active language.</summary>
function RdcSshJumpAuthCaption(AAuth: TRdcSshJumpAuth): string;

implementation

uses
  System.Hash, System.IOUtils, System.JSON, System.SysUtils,
  mvr.Core.Lang,
  mvr.Core.Url,
  RdcmX.Credentials, RdcmX.Log, RdcmX.Terminal.Commands;

class function TRdcSshHostKeyInfo.FromJson(const AJson: string): TRdcSshHostKeyInfo;
var
  lStatus: string;
  lValue: TJSONValue;
begin
  Result := Default(TRdcSshHostKeyInfo);
  lValue := TJSONObject.ParseJSONValue(AJson);
  try
    if not (lValue is TJSONObject) then
    begin
      Result.Error := _('onverwacht antwoord van de bridge');
      Exit;
    end;
    lStatus := lValue.GetValue<string>('status', '');
    if lStatus = 'known' then
      Result.Status := shkKnown
    else if lStatus = 'unknown' then
      Result.Status := shkUnknown
    else if lStatus = 'changed' then
      Result.Status := shkChanged
    else
      Result.Status := shkError;
    Result.Fingerprint := lValue.GetValue<string>('fingerprint', '');
    Result.KeyType := lValue.GetValue<string>('keyType', '');
    Result.Error := lValue.GetValue<string>('error', '');
    // A key status without a fingerprint cannot be approved or checked.
    if (Result.Status <> shkError) and not Result.Fingerprint.StartsWith('SHA256:') then
    begin
      Result.Status := shkError;
      Result.Error := _('onverwacht antwoord van de bridge');
    end;
  finally
    lValue.Free;
  end;
end;

function RdcSshJumpManagerId(ADef: TRdcSshJumpDef): string;
var
  lConfig: string;
begin
  lConfig := LowerCase(Trim(ADef.HostName)) + '|' + IntToStr(ADef.Port) + '|' + Trim(ADef.UserName) + '|' +
    cRdcSshJumpAuthNames[ADef.AuthMethod] + '|' + LowerCase(Trim(ADef.KeyFile));
  Result := 'ssh:' + LowerCase(Trim(ADef.Id)) + ':' + Copy(THashSHA2.GetHashString(lConfig), 1, 16);
end;

function RdcSshJumpLocalAddress(ADef: TRdcSshJumpDef): string;
begin
  Result := Trim(ADef.LocalAddress);
  if (Result <> '') and not TUrl.IsLoopbackIPv4(Result) then
  begin
    TRdcLog.Write(Format('SSH-jumphost "%s": lokaal adres "%s" is geen loopback-adres; %s gebruikt', [ADef.Name, Result, cTsDefaultLocalAddress]));
    Result := '';
  end;
  if Result = '' then
    Result := cTsDefaultLocalAddress;
end;

function BareHost(const AHost: string): string;
begin
  Result := Trim(AHost);
  if Result.StartsWith('[') and Result.EndsWith(']') then
    Result := Copy(Result, 2, Length(Result) - 2);
end;

function RdcSshIsValidTargetHost(const AHost: string): Boolean;
var
  lHost: string;
begin
  lHost := BareHost(AHost);
  // A single colon would be host:port, which the jump host would not resolve.
  Result := RdcSshIsValidHost(lHost) and (Pos('[', lHost) = 0) and (Pos(']', lHost) = 0) and (Pos('%', lHost) = 0) and (lHost.CountChar(':') <> 1);
end;

function RdcSshJumpCheckDef(ADef: TRdcSshJumpDef; out AError: string): Boolean;
var
  lHost: string;
begin
  AError := '';
  lHost := BareHost(ADef.HostName);
  if lHost = '' then
    AError := _('Vul de jumphost in.')
  else if not RdcSshIsValidTargetHost(lHost) then
    AError := Format(_('"%s" is geen geldige hostnaam of IP-adres (de poort heeft een eigen veld).'), [ADef.HostName])
  else if (ADef.Port < 0) or (ADef.Port > 65535) then
    AError := _('De poort moet tussen 1 en 65535 liggen (leeg = 22).')
  else if Trim(ADef.UserName) = '' then
    AError := _('Vul de gebruikersnaam voor de jumphost in.')
  else if not RdcSshIsValidUser(Trim(ADef.UserName)) then
    AError := Format(_('"%s" is geen geldige gebruikersnaam.'), [ADef.UserName])
  else if (ADef.AuthMethod = sjaKey) and (Trim(ADef.KeyFile) = '') then
    AError := _('Kies het sleutelbestand (private key) voor de jumphost.')
  else if (ADef.AuthMethod = sjaKey) and not RdcSshIsValidIdentityPath(Trim(ADef.KeyFile)) then
    AError := _('Het sleutelbestand moet een lokaal, volledig pad zijn (bijv. ~\.ssh\id_ed25519); geen netwerkpad.');
  Result := AError = '';
end;

function RdcSshJumpNeedsSecret(ADef: TRdcSshJumpDef): Boolean;
begin
  Result := (ADef.AuthMethod = sjaPassword) or ((ADef.AuthMethod = sjaKey) and ADef.KeyPassphrase);
end;

function RdcSshJumpSecretTarget(ADef: TRdcSshJumpDef): string;
begin
  Result := TRdcPasswordVault.SshJumpSecretTarget(ADef.Id, ADef.Address, ADef.UserName, ADef.AuthMethod = sjaKey);
end;

function RdcBuildSshJumpConfig(ADef: TRdcSshJumpDef; out AConfig: TRdcTailnetConfig; out AError: string): Boolean;
begin
  AConfig := Default(TRdcTailnetConfig);
  if not RdcSshJumpCheckDef(ADef, AError) then
    Exit(False);
  AConfig.Id := RdcSshJumpManagerId(ADef);
  AConfig.Kind := cRdcTunnelSsh;
  AConfig.SshHost := BareHost(ADef.HostName);
  AConfig.SshPort := ADef.Port;
  if AConfig.SshPort = 0 then
    AConfig.SshPort := 22;
  AConfig.SshUser := Trim(ADef.UserName);
  AConfig.SshAuth := cRdcSshJumpAuthNames[ADef.AuthMethod];
  if ADef.AuthMethod = sjaKey then
    AConfig.SshKeyFile := RdcSshExpandPath(Trim(ADef.KeyFile));
  if TRdcLog.Enabled then
    AConfig.LogFile := TPath.Combine(ExtractFilePath(TRdcLog.FileName), Format('sshjump-%s.log', [ExtractFileName(RdcTailnetDir(ADef.Id))]));
  Result := True;
end;

procedure RdcSshJumpSetSecret(ADef: TRdcSshJumpDef; var AConfig: TRdcTailnetConfig; const ASecret: string);
begin
  if ADef.AuthMethod = sjaKey then
    AConfig.SshPassphrase := ASecret
  else
    AConfig.SshPassword := ASecret;
end;

function RdcSshJumpAuthCaption(AAuth: TRdcSshJumpAuth): string;
begin
  case AAuth of
    sjaPassword: Result := _('Wachtwoord');
    sjaKey: Result := _('Sleutelbestand');
    sjaPageant: Result := 'Pageant';
  else
    Result := _('OpenSSH-agent');
  end;
end;

end.
