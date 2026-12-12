unit RdcmX.PuttyImport;

{
  Import of PuTTY's saved sessions (HKCU\Software\SimonTatham\PuTTY\Sessions) as SSH servers (user request). No VCL,
  so the tests can check the conversion.
  - Only protocol ssh. Telnet, raw, serial etc. are listed as skipped.
  - Read: HostName (may be user@host), PortNumber, UserName, PublicKeyFile, ProxyMethod. Never passwords (PuTTY does not
    store them) and never the trusted host keys (SshHostKeys): which servers are trusted is not taken over silently;
    ssh asks for an unknown host key in the tab.
  - A .ppk key cannot be used by the OpenSSH client: the server is imported without it and the result says so
    (convert with PuTTYgen, Conversions > Export OpenSSH key). Other key paths only as a valid local path.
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
    /// <summary>OpenSSH key file to use; empty when none or not usable.</summary>
    IdentityFile: string;
    /// <summary>Why the session cannot be imported; empty = importable.</summary>
    SkipReason: string;
    /// <summary>What was not taken over (key, proxy); the session is still imported.</summary>
    Notes: string;
  end;

  /// <summary>Reads one value of a saved session; aFound False when the value is missing.</summary>
  TRdcPuttyValueReader = reference to function(const aName: string; out aFound: Boolean): string;

/// <summary>Session key name as stored by PuTTY (%XX escapes) to the name it shows.</summary>
function RdcPuttyDecodeName(const aKeyName: string): string;
/// <summary>Converts one saved session; aRead returns the registry values as text (DWORDs as decimal).</summary>
function RdcPuttySessionFrom(const aKeyName: string; const aRead: TRdcPuttyValueReader): TRdcPuttySession;
/// <summary>All saved sessions of the current user (without "Default Settings"), sorted by name.</summary>
function RdcReadPuttySessions: TArray<TRdcPuttySession>;
/// <summary>New SSH server for an importable session (caller owns it).</summary>
function RdcPuttyCreateServer(const aSession: TRdcPuttySession): TRdcServer;
/// <summary>True when aGroup already holds an SSH server for the same host, port and user (imported earlier).</summary>
function RdcPuttyAlreadyIn(aGroup: TRdcGroup; const aSession: TRdcPuttySession): Boolean;

implementation

uses
  Winapi.Windows,
  System.Classes, System.Generics.Defaults, System.StrUtils, System.SysUtils, System.Win.Registry,
  mvr.Core.Lang,
  RdcmX.Terminal.Commands;

const
  cPuttySessionsKey = 'Software\SimonTatham\PuTTY\Sessions';

function RdcPuttyDecodeName(const aKeyName: string): string;
var
  lCode: Integer;
  lIndex: Integer;
begin
  Result := '';
  lIndex := 1;
  while lIndex <= Length(aKeyName) do
  begin
    if (aKeyName[lIndex] = '%') and (lIndex + 2 <= Length(aKeyName)) and TryStrToInt('$' + Copy(aKeyName, lIndex + 1, 2), lCode) then
    begin
      Result := Result + Char(lCode);
      Inc(lIndex, 3);
    end
    else
    begin
      Result := Result + aKeyName[lIndex];
      Inc(lIndex);
    end;
  end;
end;

procedure AddNote(var aSession: TRdcPuttySession; const aNote: string);
begin
  if aSession.Notes <> '' then
    aSession.Notes := aSession.Notes + ' ';
  aSession.Notes := aSession.Notes + aNote;
end;

function RdcPuttySessionFrom(const aKeyName: string; const aRead: TRdcPuttyValueReader): TRdcPuttySession;
var
  lAt: Integer;
  lFound: Boolean;
  lKey: string;
  lProtocol: string;
  lProxy: string;
  lUser: string;
begin
  Result := Default(TRdcPuttySession);
  Result.Name := RdcPuttyDecodeName(aKeyName);
  lProtocol := LowerCase(Trim(aRead('Protocol', lFound)));
  if not lFound or (lProtocol = '') then
    lProtocol := 'ssh';
  if lProtocol <> 'ssh' then
  begin
    Result.SkipReason := Format(_('protocol %s (alleen SSH wordt geïmporteerd)'), [lProtocol]);
    Exit;
  end;
  Result.Host := Trim(aRead('HostName', lFound));
  lUser := Trim(aRead('UserName', lFound));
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
  Result.Port := StrToIntDef(Trim(aRead('PortNumber', lFound)), 22);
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
  lKey := Trim(aRead('PublicKeyFile', lFound));
  if lKey <> '' then
  begin
    if EndsText('.ppk', lKey) then
      AddNote(Result, Format(_('Sleutel %s is een PuTTY-sleutel (.ppk) en niet overgenomen: exporteer hem met PuTTYgen (Conversions > Export OpenSSH key (force new file format)) naar bijv. ~\.ssh\<naam> en kies dat bestand daarna op het tabblad SSH van de server.'), [ExtractFileName(lKey)]))
    else if RdcSshIsValidIdentityPath(lKey) then
      Result.IdentityFile := lKey
    else
      AddNote(Result, Format(_('Sleutelpad %s is niet overgenomen (alleen een lokaal pad).'), [lKey]));
  end;
  lProxy := Trim(aRead('ProxyMethod', lFound));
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
          function(const aValue: string; out aFound: Boolean): string
          begin
            aFound := lRegistry.ValueExists(aValue);
            Result := '';
            if not aFound then
              Exit;
            case lRegistry.GetDataType(aValue) of
              rdInteger:
                Result := IntToStr(lRegistry.ReadInteger(aValue));
              rdString, rdExpandString:
                Result := lRegistry.ReadString(aValue);
            end;
          end));
      finally
        lRegistry.CloseKey;
      end;
    end;
    lList.Sort(TComparer<TRdcPuttySession>.Construct(
      function(const aLeft, aRight: TRdcPuttySession): Integer
      begin
        Result := CompareText(aLeft.Name, aRight.Name);
      end));
    Result := lList.ToArray;
  finally
    lRegistry.Free;
    lNames.Free;
    lList.Free;
  end;
end;

function RdcPuttyCreateServer(const aSession: TRdcPuttySession): TRdcServer;
begin
  Result := TRdcServer.Create(aSession.Host);
  try
    if not SameText(aSession.Name, aSession.Host) then
      Result.DisplayName := aSession.Name;
    Result.Settings.Protocol.Protocol := cRdcProtocolSsh;
    // Own SSH section: PuTTY stored these per session, so they must not come from the group.
    Result.Settings.Ssh.Inherit := False;
    Result.Settings.Ssh.Values['port'] := IntToStr(aSession.Port);
    if aSession.UserName <> '' then
      Result.Settings.Ssh.Values['userName'] := aSession.UserName;
    if aSession.IdentityFile <> '' then
      Result.Settings.Ssh.Values['identityFile'] := aSession.IdentityFile;
  except
    Result.Free;
    raise;
  end;
end;

function RdcPuttyAlreadyIn(aGroup: TRdcGroup; const aSession: TRdcPuttySession): Boolean;
var
  lIndex: Integer;
  lServer: TRdcServer;
begin
  for lIndex := 0 to aGroup.Count - 1 do
    if aGroup[lIndex] is TRdcServer then
    begin
      lServer := TRdcServer(aGroup[lIndex]);
      if lServer.Settings.Protocol.IsSsh and SameText(lServer.Name, aSession.Host) and (lServer.EffectiveSsh.Port = aSession.Port)
        and SameText(lServer.EffectiveSsh.UserName, aSession.UserName) then
        Exit(True);
    end;
  Result := False;
end;

end.
