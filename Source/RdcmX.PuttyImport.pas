unit RdcmX.PuttyImport;

{
  Import of PuTTY's saved sessions (HKCU\Software\SimonTatham\PuTTY\Sessions) as SSH servers (user request). No VCL,
  so the tests can check the conversion.
  - Only protocol ssh. Telnet, raw, serial etc. are listed as skipped.
  - Read: HostName (may be user@host), PortNumber, UserName, PublicKeyFile, ProxyMethod. Never passwords (PuTTY does not
    store them) and never the trusted host keys (SshHostKeys): which servers are trusted is not taken over silently;
    ssh asks for an unknown host key in the tab.
  - A .ppk key cannot be read by the OpenSSH client: it is taken over with agent Pageant (issue #54), so ssh gets the
    key from Pageant, where a PuTTY user usually has it loaded; the result says so. Other key paths only as a valid
    local path.
  - Values are validated like everything else from outside (RdcSshIsValid*); an invalid session is skipped.
  - A proxy setting is not taken over (reported): the connection would otherwise silently go another way.
}

interface

uses
  System.Generics.Collections,
  RdcmX.Model;

type
  TRdcPuttySession = record
    /// <summary>Session name as PuTTY shows it (decoded).</summary>
    Name: string;
    Host: string;
    Port: Integer;
    UserName: string;
    /// <summary>Key file to use; empty when none or not usable. A .ppk comes with Agent = Pageant.</summary>
    IdentityFile: string;
    /// <summary>rdcmxSsh/sshAgent; empty = the default.</summary>
    Agent: string;
    /// <summary>Why the session cannot be imported; empty = importable.</summary>
    SkipReason: string;
    /// <summary>What was not taken over (key, proxy); the session is still imported.</summary>
    Notes: string;
  end;

  /// <summary>Reads one value of a saved session; AFound False when the value is missing.</summary>
  TRdcPuttyValueReader = reference to function(const AName: string; out AFound: Boolean): string;

/// <summary>Session key name as stored by PuTTY (%XX escapes) to the name it shows.</summary>
function RdcPuttyDecodeName(const AKeyName: string): string;
/// <summary>Converts one saved session; ARead returns the registry values as text (DWORDs as decimal).</summary>
function RdcPuttySessionFrom(const AKeyName: string; const ARead: TRdcPuttyValueReader): TRdcPuttySession;
/// <summary>All saved sessions of the current user (without "Default Settings"), sorted by name.</summary>
function RdcReadPuttySessions: TArray<TRdcPuttySession>;
/// <summary>New SSH server for an importable session (caller owns it).</summary>
function RdcPuttyCreateServer(const ASession: TRdcPuttySession): TRdcServer;
/// <summary>True when AGroup already holds an SSH server for the same host, port and user (imported earlier).</summary>
function RdcPuttyAlreadyIn(AGroup: TRdcGroup; const ASession: TRdcPuttySession): Boolean;

implementation

uses
  Winapi.Windows,
  System.Classes, System.Generics.Defaults, System.StrUtils, System.SysUtils, System.Win.Registry,
  mvr.Core.Lang,
  RdcmX.Terminal.Commands;

const
  cPuttySessionsKey = 'Software\SimonTatham\PuTTY\Sessions';

function RdcPuttyDecodeName(const AKeyName: string): string;
var
  lCode: Integer;
  lIndex: Integer;
begin
  Result := '';
  lIndex := 1;
  while lIndex <= Length(AKeyName) do
  begin
    if (AKeyName[lIndex] = '%') and (lIndex + 2 <= Length(AKeyName)) and TryStrToInt('$' + Copy(AKeyName, lIndex + 1, 2), lCode) then
    begin
      Result := Result + Char(lCode);
      Inc(lIndex, 3);
    end
    else
    begin
      Result := Result + AKeyName[lIndex];
      Inc(lIndex);
    end;
  end;
end;

procedure AddNote(var ASession: TRdcPuttySession; const ANote: string);
begin
  if ASession.Notes <> '' then
    ASession.Notes := ASession.Notes + ' ';
  ASession.Notes := ASession.Notes + ANote;
end;

function RdcPuttySessionFrom(const AKeyName: string; const ARead: TRdcPuttyValueReader): TRdcPuttySession;
var
  lAt: Integer;
  lFound: Boolean;
  lKey: string;
  lProtocol: string;
  lProxy: string;
  lUser: string;
begin
  Result := Default(TRdcPuttySession);
  Result.Name := RdcPuttyDecodeName(AKeyName);
  lProtocol := LowerCase(Trim(ARead('Protocol', lFound)));
  if not lFound or (lProtocol = '') then
    lProtocol := 'ssh';
  if lProtocol <> 'ssh' then
  begin
    Result.SkipReason := Format(_('protocol %s (alleen SSH wordt geïmporteerd)'), [lProtocol]);
    Exit;
  end;
  Result.Host := Trim(ARead('HostName', lFound));
  lUser := Trim(ARead('UserName', lFound));
  // PuTTY accepts user@host in the host name field.
  lAt := LastDelimiter('@', Result.Host);
  if lAt > 0 then
  begin
    if lUser = '' then
      lUser := Copy(Result.Host, 1, lAt - 1);
    Result.Host := Copy(Result.Host, lAt + 1, MaxInt);
  end;
  if Result.Host = '' then
  begin
    Result.SkipReason := _('geen hostnaam');
    Exit;
  end;
  if not RdcSshIsValidHost(Result.Host) then
  begin
    Result.SkipReason := Format(_('ongeldige hostnaam "%s"'), [Result.Host]);
    Exit;
  end;
  Result.Port := StrToIntDef(Trim(ARead('PortNumber', lFound)), 22);
  if (Result.Port < 1) or (Result.Port > 65535) then
  begin
    Result.SkipReason := Format(_('ongeldige poort %d'), [Result.Port]);
    Exit;
  end;
  if (lUser <> '') and not RdcSshIsValidUser(lUser) then
  begin
    Result.SkipReason := Format(_('ongeldige gebruikersnaam "%s"'), [lUser]);
    Exit;
  end;
  Result.UserName := lUser;
  lKey := Trim(ARead('PublicKeyFile', lFound));
  if lKey <> '' then
  begin
    if not RdcSshIsValidIdentityPath(lKey) then
      AddNote(Result, Format(_('Sleutelpad %s is niet overgenomen (alleen een lokaal pad).'), [lKey]))
    else if EndsText('.ppk', lKey) then
    begin
      Result.IdentityFile := lKey;
      Result.Agent := cRdcSshAgentPageant;
      AddNote(Result, Format(_('Sleutel %s is een PuTTY-sleutel (.ppk): de server gebruikt agent Pageant. Laad de sleutel in Pageant voor je verbindt.'), [ExtractFileName(lKey)]));
    end
    else
      Result.IdentityFile := lKey;
  end;
  lProxy := Trim(ARead('ProxyMethod', lFound));
  if lFound and (lProxy <> '') and (lProxy <> '0') then
    AddNote(Result, _('De proxy-instelling is niet overgenomen.'));
end;

function RdcReadPuttySessions: TArray<TRdcPuttySession>;
var
  lList: TList<TRdcPuttySession>;
  lName: string;
  lNames: TStringList;
  lRegistry: TRegistry;
begin
  Result := [];
  lList := nil;
  lNames := TStringList.Create;
  lRegistry := TRegistry.Create(KEY_READ);
  try
    lList := TList<TRdcPuttySession>.Create;
    lRegistry.RootKey := HKEY_CURRENT_USER;
    if not lRegistry.OpenKeyReadOnly(cPuttySessionsKey) then
      Exit;
    lRegistry.GetKeyNames(lNames);
    lRegistry.CloseKey;
    for lName in lNames do
    begin
      if SameText(lName, 'Default%20Settings') then
        Continue;
      if not lRegistry.OpenKeyReadOnly(cPuttySessionsKey + '\' + lName) then
        Continue;
      try
        lList.Add(RdcPuttySessionFrom(lName,
          function(const AValue: string; out AFound: Boolean): string
          begin
            AFound := lRegistry.ValueExists(AValue);
            Result := '';
            if not AFound then
              Exit;
            case lRegistry.GetDataType(AValue) of
              rdInteger:
                Result := IntToStr(lRegistry.ReadInteger(AValue));
              rdString, rdExpandString:
                Result := lRegistry.ReadString(AValue);
            end;
          end));
      finally
        lRegistry.CloseKey;
      end;
    end;
    lList.Sort(TComparer<TRdcPuttySession>.Construct(
      function(const ALeft, ARight: TRdcPuttySession): Integer
      begin
        Result := CompareText(ALeft.Name, ARight.Name);
      end));
    Result := lList.ToArray;
  finally
    lRegistry.Free;
    lNames.Free;
    lList.Free;
  end;
end;

function RdcPuttyCreateServer(const ASession: TRdcPuttySession): TRdcServer;
begin
  Result := TRdcServer.Create(ASession.Host);
  try
    if not SameText(ASession.Name, ASession.Host) then
      Result.DisplayName := ASession.Name;
    Result.Settings.Protocol.Protocol := cRdcProtocolSsh;
    // Own SSH section: PuTTY stored these per session, so they must not come from the group.
    Result.Settings.Ssh.Inherit := False;
    Result.Settings.Ssh.Values['port'] := IntToStr(ASession.Port);
    if ASession.UserName <> '' then
      Result.Settings.Ssh.Values['userName'] := ASession.UserName;
    if ASession.IdentityFile <> '' then
      Result.Settings.Ssh.Values['identityFile'] := ASession.IdentityFile;
    if ASession.Agent <> '' then
      Result.Settings.Ssh.Values['sshAgent'] := ASession.Agent;
  except
    Result.Free;
    raise;
  end;
end;

function RdcPuttyAlreadyIn(AGroup: TRdcGroup; const ASession: TRdcPuttySession): Boolean;
var
  lIndex: Integer;
  lServer: TRdcServer;
begin
  for lIndex := 0 to AGroup.Count - 1 do
    if AGroup[lIndex] is TRdcServer then
    begin
      lServer := TRdcServer(AGroup[lIndex]);
      if lServer.Settings.Protocol.IsSsh and SameText(lServer.Name, ASession.Host) and (lServer.EffectiveSsh.Port = ASession.Port)
        and SameText(lServer.EffectiveSsh.UserName, ASession.UserName) then
        Exit(True);
    end;
  Result := False;
end;

end.
