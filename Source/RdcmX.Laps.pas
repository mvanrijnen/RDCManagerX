unit RdcmX.Laps;

(*
  Windows LAPS / legacy LAPS (issue #55): the local administrator password of a computer, read from Active Directory
  just in time for an RDP connection. No VCL, so the tests can check the parsing and the choice of attribute.

  - Order: msLAPS-EncryptedPassword (Windows LAPS, DPAPI-NG; NCryptUnprotectSecret decrypts it only for members of
    the "authorized password decryptors" of that computer), msLAPS-Password (Windows LAPS, plain JSON
    {"n": account, "t": time, "p": password}), ms-Mcs-AdmPwd (legacy LAPS, password only; the account name is a
    setting, default Administrator).
  - AD hands a confidential attribute only to accounts with read rights, and simply leaves it out otherwise. When the
    computer object has a LAPS expiration time but no readable password, the error says the account may not read it.
  - Read with the current Windows account, or with another account (LogonUser LOGON32_LOGON_NEW_CREDENTIALS +
    impersonation in the worker thread, like runas /netonly); the LDAP bind is always Kerberos/Negotiate with signing
    and sealing (as RdcmX.AdLdap).
  - The password is never stored or logged; the caller hands it to the RDP control and wipes it.
  - Call RdcLapsFetch from a background thread: it initialises COM for that thread itself.

  ONZEKER: the 16-byte header of msLAPS-EncryptedPassword (timestamp, size, flags) is taken from the protocol
  documentation; decrypting under an impersonated NEW_CREDENTIALS token is expected to work like runas /netonly.
  Not tested against a real domain yet.
*)

interface

uses
  System.SysUtils;

type
  TRdcLapsAttributes = record
    Found: Boolean;
    /// <summary>More than one computer object matched.</summary>
    Ambiguous: Boolean;
    SamAccountName: string;
    Encrypted: TBytes;
    PlainJson: string;
    LegacyPassword: string;
    /// <summary>The object has a Windows LAPS or legacy LAPS expiration time: LAPS manages it.</summary>
    HasExpiry: Boolean;
  end;

  TRdcLapsResult = record
    UserName: string;
    /// <summary>The computer's NetBIOS name (local account).</summary>
    Domain: string;
    Password: string;
    /// <summary>Which attribute the password came from (for the log; never the password).</summary>
    Source: string;
    procedure Wipe;
  end;

  TRdcLapsOptions = record
    /// <summary>The server's host name as in the file.</summary>
    Host: string;
    /// <summary>Domain or DC to query; empty = automatic.</summary>
    Server: string;
    LegacyAccount: string;
    /// <summary>Allow a target outside this PC's domain tree (the user saw it in the password prompt).</summary>
    AllowForeign: Boolean;
    /// <summary>DOMAIN\user or user@domain; empty = the current Windows account.</summary>
    UserName: string;
    Password: string;
  end;

  TRdcLapsDecrypt = reference to function(const AProtected: TBytes; out AJson, AError: string): Boolean;

/// <summary>Account and password from a Windows LAPS JSON object.</summary>
function RdcLapsParseJson(const AJson: string; out AAccount, APassword: string): Boolean;
/// <summary>The DPAPI-NG blob inside msLAPS-EncryptedPassword (after its 16-byte header).</summary>
function RdcLapsUnwrapEncrypted(const ABlob: TBytes; out AProtected: TBytes; out AError: string): Boolean;
/// <summary>Picks the password from the attributes in the documented order; AError explains why there is none.</summary>
function RdcLapsChoose(const AAttributes: TRdcLapsAttributes; const ALegacyAccount: string; const ADecrypt: TRdcLapsDecrypt; out AResult: TRdcLapsResult; out AError: string): Boolean;
/// <summary>The LDAP search: ADsPath of the domain, the filter for the computer object of AHost and the target
/// (domain or DC) that RDCManagerX authenticates to. Without AAllowForeign the target must be in this PC's domain tree:
/// a file must not make RDCManagerX authenticate to a foreign LDAP server, where Negotiate could fall back to NTLM.
/// The domain tree is this PC's domain with its child domains, plus the domains under this PC's forest root (never a
/// bare top-level domain). A short host name with a server set: the base DN comes from that server's RootDSE (ABase
/// then ends with '/').</summary>
function RdcLapsSearch(const AHost, AServer, APcDomain, APcForest: string; AAllowForeign: Boolean; out ABase, AFilter, ATarget, AError: string): Boolean;
/// <summary>NCryptUnprotectSecret on the blob; the result is the JSON text.</summary>
function RdcLapsDecryptBlob(const AProtected: TBytes; out AJson, AError: string): Boolean;
/// <summary>The DNS name of this PC's forest root (empty when not domain joined); local, no network.</summary>
function RdcThisPcForest: string;
/// <summary>Reads AD and returns the password. Background thread only.</summary>
function RdcLapsFetch(const AOptions: TRdcLapsOptions; out AResult: TRdcLapsResult; out AError: string): Boolean;

implementation

{$WARN SYMBOL_PLATFORM OFF}

uses
  Winapi.ActiveX, Winapi.Windows,
  System.JSON, System.StrUtils, System.Variants, System.Win.ComObj,
  mvr.Core.Lang,
  RdcmX.AdLdap, RdcmX.Credentials;

const
  cNCrypt = 'ncrypt.dll';
  NCRYPT_SILENT_FLAG = $40;
  LOGON32_LOGON_NEW_CREDENTIALS = 9;
  LOGON32_PROVIDER_WINNT50 = 3;
  ADS_SECURE_AUTHENTICATION = $1;
  ADS_USE_SIGNING = $40;
  ADS_USE_SEALING = $80;
  cTimeoutSeconds = 30;
  cAttrEncrypted = 'msLAPS-EncryptedPassword';
  cAttrPlain = 'msLAPS-Password';
  cAttrLegacy = 'ms-Mcs-AdmPwd';
  cAttrExpiry = 'msLAPS-PasswordExpirationTime';
  cAttrLegacyExpiry = 'ms-Mcs-AdmPwdExpirationTime';

// Not a KnownDLL: delayed, so it is only loaded (from System32, mvr.Win.DllSearch) when a password is decrypted.
function NCryptUnprotectSecret(phDescriptor: Pointer; dwFlags: DWORD; pbProtectedBlob: PByte; cbProtectedBlob: ULONG; pMemPara: Pointer; hWnd: HWND; out ppbData: PByte; out pcbData: ULONG): Integer; stdcall; external cNCrypt name 'NCryptUnprotectSecret' delayed;

{ TRdcLapsResult }

procedure TRdcLapsResult.Wipe;
begin
  WipeString(Password);
  Password := '';
end;

function RdcLapsParseJson(const AJson: string; out AAccount, APassword: string): Boolean;
var
  lValue: TJSONValue;
begin
  AAccount := '';
  APassword := '';
  lValue := TJSONObject.ParseJSONValue(AJson);
  try
    Result := (lValue is TJSONObject) and TJSONObject(lValue).TryGetValue<string>('p', APassword) and (APassword <> '');
    if Result then
      AAccount := Trim(TJSONObject(lValue).GetValue<string>('n', ''));
  finally
    lValue.Free;
  end;
end;

function RdcLapsUnwrapEncrypted(const ABlob: TBytes; out AProtected: TBytes; out AError: string): Boolean;
var
  lSize: Cardinal;
begin
  // Header: 8 bytes update timestamp, 4 bytes size of the encrypted buffer (little endian), 4 bytes flags.
  AProtected := nil;
  AError := '';
  if Length(ABlob) <= 16 then
  begin
    AError := _('het versleutelde LAPS-wachtwoord is te kort');
    Exit(False);
  end;
  lSize := PCardinal(@ABlob[8])^;
  if (lSize = 0) or (lSize > Cardinal(Length(ABlob) - 16)) then
  begin
    AError := _('het versleutelde LAPS-wachtwoord heeft een onbekend formaat');
    Exit(False);
  end;
  AProtected := Copy(ABlob, 16, lSize);
  Result := True;
end;

function LocalAccountName(const AName: string): string;
begin
  Result := Trim(AName);
  if StartsText('.\', Result) then
    Result := Copy(Result, 3, MaxInt);
end;

function RdcLapsChoose(const AAttributes: TRdcLapsAttributes; const ALegacyAccount: string; const ADecrypt: TRdcLapsDecrypt; out AResult: TRdcLapsResult; out AError: string): Boolean;
var
  lAccount: string;
  lDecryptError: string;
  lJson: string;
  lProtected: TBytes;
begin
  AResult := Default(TRdcLapsResult);
  AError := '';
  Result := False;
  if AAttributes.Ambiguous then
  begin
    AError := _('meer dan een computerobject in Active Directory heeft deze naam');
    Exit;
  end;
  if not AAttributes.Found then
  begin
    AError := _('de computer is niet gevonden in Active Directory (klopt de naam, en het domein in de LAPS-instellingen?)');
    Exit;
  end;
  AResult.Domain := UpperCase(AAttributes.SamAccountName);
  if EndsStr('$', AResult.Domain) then
    SetLength(AResult.Domain, Length(AResult.Domain) - 1);
  lDecryptError := '';
  if Length(AAttributes.Encrypted) > 0 then
  begin
    if not RdcLapsUnwrapEncrypted(AAttributes.Encrypted, lProtected, lDecryptError) then
      // Fall through to the other attributes; the error is reported if none works.
    else if ADecrypt(lProtected, lJson, lDecryptError) then
    try
      if RdcLapsParseJson(lJson, lAccount, AResult.Password) then
      begin
        AResult.UserName := LocalAccountName(lAccount);
        if AResult.UserName <> '' then
        begin
          AResult.Source := cAttrEncrypted;
          Exit(True);
        end;
        AResult.Wipe;
      end;
      lDecryptError := _('het ontsleutelde LAPS-wachtwoord heeft een onbekend formaat');
    finally
      WipeString(lJson);
    end;
  end;
  if AAttributes.PlainJson <> '' then
  begin
    if RdcLapsParseJson(AAttributes.PlainJson, lAccount, AResult.Password) and (lAccount <> '') then
    begin
      AResult.UserName := LocalAccountName(lAccount);
      AResult.Source := cAttrPlain;
      Exit(True);
    end;
    WipeString(AResult.Password);
    AResult.Password := '';
  end;
  if AAttributes.LegacyPassword <> '' then
  begin
    AResult.UserName := LocalAccountName(ALegacyAccount);
    if AResult.UserName = '' then
      AResult.UserName := 'Administrator';
    AResult.Password := AAttributes.LegacyPassword;
    AResult.Source := cAttrLegacy;
    Exit(True);
  end;
  if lDecryptError <> '' then
    AError := Format(_('het LAPS-wachtwoord is versleuteld en kon niet worden ontsleuteld: %s. Alleen accounts die het mogen ontsleutelen (instelling "ADPasswordEncryptionPrincipal", standaard Domain Admins) kunnen het lezen.'), [lDecryptError])
  else if AAttributes.HasExpiry then
    AError := _('LAPS beheert deze computer, maar je account mag het wachtwoord niet lezen (leesrecht op msLAPS-Password/msLAPS-EncryptedPassword of ms-Mcs-AdmPwd nodig).')
  else
    AError := _('Active Directory heeft geen LAPS-wachtwoord voor deze computer (niet door LAPS beheerd, of geen leesrecht).');
end;

function IsHostChars(const AText: string): Boolean;
var
  lChar: Char;
begin
  Result := AText <> '';
  for lChar in AText do
    if not CharInSet(lChar, ['a'..'z', 'A'..'Z', '0'..'9', '-', '.']) then
      Exit(False);
end;

function DnOfDomain(const ADomain: string): string;
var
  lPart: string;
begin
  Result := '';
  for lPart in ADomain.Split(['.']) do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + 'DC=' + lPart;
  end;
end;

function InDomainTree(const AName, APcDomain, APcForest: string): Boolean;
begin
  // This PC's domain and its children, and everything under the forest root. A parent of this PC's domain only counts
  // when it is the forest root or below it, so "com" (or another public suffix) never does.
  Result := (AName <> '') and (
    ((APcDomain <> '') and (SameText(AName, APcDomain) or EndsText('.' + APcDomain, AName))) or
    ((APcForest <> '') and APcForest.Contains('.') and (SameText(AName, APcForest) or EndsText('.' + APcForest, AName))));
end;

function RdcLapsSearch(const AHost, AServer, APcDomain, APcForest: string; AAllowForeign: Boolean; out ABase, AFilter, ATarget, AError: string): Boolean;
var
  lDomain: string;
  lDot: Integer;
  lHost: string;
  lServer: string;
  lShort: string;
begin
  ABase := '';
  AFilter := '';
  ATarget := '';
  AError := '';
  lServer := LowerCase(Trim(AServer));
  Result := False;
  lHost := LowerCase(Trim(AHost));
  if (lHost <> '') and (lHost[1] = '[') or lHost.Contains(':') or ((lHost <> '') and CharInSet(lHost[Length(lHost)], ['0'..'9']) and (lHost.CountChar('.') = 3)) then
  begin
    AError := _('LAPS heeft de computernaam nodig, geen IP-adres');
    Exit;
  end;
  if not IsHostChars(lHost) or lHost.StartsWith('-') or lHost.StartsWith('.') or lHost.EndsWith('.') then
  begin
    AError := Format(_('"%s" is geen geldige computernaam voor LAPS'), [AHost]);
    Exit;
  end;
  lDot := Pos('.', lHost);
  if lDot > 0 then
  begin
    lShort := Copy(lHost, 1, lDot - 1);
    lDomain := Copy(lHost, lDot + 1, MaxInt);
  end
  else
  begin
    lShort := lHost;
    lDomain := LowerCase(Trim(APcDomain));
  end;
  if (Length(lShort) > 15) or (lShort = '') then
  begin
    AError := Format(_('"%s" is geen geldige computernaam voor LAPS (de NetBIOS-naam is hoogstens 15 tekens)'), [AHost]);
    Exit;
  end;
  if (lServer <> '') and (not IsHostChars(lServer) or lServer.StartsWith('-') or lServer.StartsWith('.') or lServer.EndsWith('.')) then
  begin
    AError := Format(_('"%s" is geen geldig domein of geldige domeincontroller'), [AServer]);
    Exit;
  end;
  if (lDot = 0) and (lServer <> '') then
  begin
    // Short name with a domain or DC in the settings: search that server's own domain (RootDSE at fetch time).
    if not AAllowForeign and not InDomainTree(lServer, APcDomain, APcForest) then
    begin
      AError := Format(_('LAPS werkt alleen voor computers in het domein van deze pc (%s), niet voor %s. Vul bij de LAPS-instellingen een account in om een ander domein te lezen.'), [APcDomain, lServer]);
      Exit;
    end;
    ATarget := lServer;
    ABase := 'LDAP://' + ATarget + '/';
    AFilter := '(&(objectCategory=computer)(|(sAMAccountName=' + lShort + '$)))';
    Exit(True);
  end;
  if (lDomain = '') or not IsHostChars(lDomain) then
  begin
    AError := _('het domein van de computer is onbekend: vul in de LAPS-instellingen het domein in, of gebruik de volledige naam (FQDN)');
    Exit;
  end;
  // The domain to search is the server's DNS domain; a DC in the settings must belong to it.
  if (lServer <> '') and not SameText(lServer, lDomain) and not EndsText('.' + lDomain, lServer) then
  begin
    AError := Format(_('domeincontroller "%s" hoort niet bij het domein %s van de computer'), [AServer, lDomain]);
    Exit;
  end;
  if not AAllowForeign and not InDomainTree(lDomain, APcDomain, APcForest) then
  begin
    AError := Format(_('LAPS werkt alleen voor computers in het domein van deze pc (%s), niet voor %s. Vul bij de LAPS-instellingen een account in om een ander domein te lezen.'), [APcDomain, lDomain]);
    Exit;
  end;
  if lServer <> '' then
    ATarget := lServer
  else
    ATarget := lDomain;
  ABase := 'LDAP://' + ATarget + '/' + DnOfDomain(lDomain);
  // Only host name characters are left, so nothing needs LDAP filter escaping.
  AFilter := '(&(objectCategory=computer)(|(sAMAccountName=' + lShort + '$)';
  if lDot > 0 then
    AFilter := AFilter + '(dNSHostName=' + lHost + ')';
  AFilter := AFilter + '))';
  Result := True;
end;

function RdcLapsDecryptBlob(const AProtected: TBytes; out AJson, AError: string): Boolean;
var
  lData: PByte;
  lSize: ULONG;
  lStatus: Integer;
begin
  AJson := '';
  AError := '';
  lData := nil;
  lSize := 0;
  try
    lStatus := NCryptUnprotectSecret(nil, NCRYPT_SILENT_FLAG, PByte(AProtected), Length(AProtected), nil, 0, lData, lSize);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Exit(False);
    end;
  end;
  if lStatus <> 0 then
  begin
    AError := Format(_('Windows meldt fout $%.8x'), [Cardinal(lStatus)]);
    Exit(False);
  end;
  try
    SetString(AJson, PChar(lData), lSize div SizeOf(Char));
    while (AJson <> '') and (AJson[Length(AJson)] = #0) do
      SetLength(AJson, Length(AJson) - 1);
  finally
    FillChar(lData^, lSize, 0);
    LocalFree(HLOCAL(lData));
  end;
  Result := True;
end;

function FieldValue(const ARecords: OleVariant; const AName: string): OleVariant;
begin
  try
    Result := ARecords.Fields[AName].Value;
  except
    Result := Null;
  end;
end;

function VarText(const AValue: OleVariant): string;
begin
  if VarIsNull(AValue) or VarIsEmpty(AValue) then
    Result := ''
  else if VarIsArray(AValue) and ((VarType(AValue) and varTypeMask) <> varByte) then
    Result := VarToStr(AValue[VarArrayLowBound(AValue, 1)])
  else
    Result := VarToStr(AValue);
end;

function VarBytes(const AValue: OleVariant): TBytes;
var
  lData: Pointer;
  lInner: OleVariant;
  lLength: Integer;
begin
  Result := nil;
  if VarIsNull(AValue) or VarIsEmpty(AValue) or not VarIsArray(AValue) then
    Exit;
  if (VarType(AValue) and varTypeMask) <> varByte then
  begin
    // A multi-valued answer: the first value.
    lInner := AValue[VarArrayLowBound(AValue, 1)];
    Exit(VarBytes(lInner));
  end;
  lLength := VarArrayHighBound(AValue, 1) - VarArrayLowBound(AValue, 1) + 1;
  SetLength(Result, lLength);
  lData := VarArrayLock(AValue);
  try
    Move(lData^, Result[0], lLength);
  finally
    VarArrayUnlock(AValue);
  end;
end;

procedure WipeAttributes(var AAttributes: TRdcLapsAttributes);
begin
  WipeString(AAttributes.PlainJson);
  WipeString(AAttributes.LegacyPassword);
  if Length(AAttributes.Encrypted) > 0 then
    FillChar(AAttributes.Encrypted[0], Length(AAttributes.Encrypted), 0);
  AAttributes := Default(TRdcLapsAttributes);
end;

type
  DSROLE_PRIMARY_DOMAIN_INFO_BASIC = record
    MachineRole: DWORD;
    Flags: ULONG;
    DomainNameFlat: PWideChar;
    DomainNameDns: PWideChar;
    DomainForestName: PWideChar;
    DomainGuid: TGUID;
  end;
  PDSROLE_PRIMARY_DOMAIN_INFO_BASIC = ^DSROLE_PRIMARY_DOMAIN_INFO_BASIC;

const
  DsRolePrimaryDomainInfoBasic = 1;

function DsRoleGetPrimaryDomainInformation(lpServer: PWideChar; InfoLevel: DWORD; out Buffer: Pointer): DWORD; stdcall; external 'netapi32.dll' delayed;
procedure DsRoleFreeMemory(Buffer: Pointer); stdcall; external 'netapi32.dll' delayed;

function RdcThisPcForest: string;
var
  lBuffer: Pointer;
  lInfo: PDSROLE_PRIMARY_DOMAIN_INFO_BASIC;
begin
  Result := '';
  lBuffer := nil;
  try
    if DsRoleGetPrimaryDomainInformation(nil, DsRolePrimaryDomainInfoBasic, lBuffer) <> ERROR_SUCCESS then
      Exit;
    try
      lInfo := lBuffer;
      // Only domain joined machines have a DNS domain; a workgroup reports its workgroup name as the flat name.
      if (lInfo.DomainNameDns <> nil) and (lInfo.DomainForestName <> nil) then
        Result := LowerCase(string(lInfo.DomainForestName)).TrimRight(['.']);
    finally
      DsRoleFreeMemory(lBuffer);
    end;
  except
    Result := '';
  end;
end;

function IsDomainDn(const ADn: string): Boolean;
var
  lPart: string;
begin
  // Only DC=label,DC=label: the value goes into an ADsPath.
  Result := ADn <> '';
  for lPart in ADn.Split([',']) do
    if not StartsText('DC=', lPart) or not IsHostChars(Copy(lPart, 4, MaxInt)) or (Copy(lPart, 4, MaxInt).Contains('.')) then
      Exit(False);
end;

function DefaultNamingContext(const AConnection: OleVariant; const AServerPath: string; out ADn, AError: string): Boolean;
var
  lCommand: OleVariant;
  lRecords: OleVariant;
begin
  ADn := '';
  AError := '';
  lCommand := CreateOleObject('ADODB.Command');
  lCommand.ActiveConnection := AConnection;
  lCommand.Properties.Item['Timeout'].Value := cTimeoutSeconds;
  lCommand.CommandTimeout := cTimeoutSeconds;
  lCommand.CommandText := Format('<%sRootDSE>;(objectClass=*);defaultNamingContext;base', [AServerPath]);
  lRecords := lCommand.Execute;
  if not lRecords.EOF then
    ADn := VarText(FieldValue(lRecords, 'defaultNamingContext'));
  lRecords.Close;
  Result := IsDomainDn(ADn);
  if not Result then
    AError := Format(_('Active Directory kon niet worden gelezen: %s'), [_('de domeincontroller gaf geen geldig domein terug')]);
end;

function QueryAttributes(const ABase, AFilter, AHost: string; out AAttributes: TRdcLapsAttributes; out AError: string): Boolean;
var
  lBase: string;
  lDn: string;
  lCandidate: TRdcLapsAttributes;
  lCommand: OleVariant;
  lConnection: OleVariant;
  lCount: Integer;
  lExact: Integer;
  lExactMatch: Boolean;
  lFlags: Integer;
  lRecords: OleVariant;
begin
  AAttributes := Default(TRdcLapsAttributes);
  AError := '';
  lCount := 0;
  lExact := 0;
  try
    lConnection := CreateOleObject('ADODB.Connection');
    lConnection.Provider := 'ADsDSOObject';
    lFlags := ADS_SECURE_AUTHENTICATION or ADS_USE_SIGNING or ADS_USE_SEALING;
    lConnection.Properties.Item['ADSI Flag'].Value := VarAsType(lFlags, varInteger);
    lConnection.Open('Active Directory Provider');
    try
      lBase := ABase;
      if lBase.EndsWith('/') then
      begin
        if not DefaultNamingContext(lConnection, lBase, lDn, AError) then
          Exit(False);
        lBase := lBase + lDn;
      end;
      lCommand := CreateOleObject('ADODB.Command');
      lCommand.ActiveConnection := lConnection;
      lCommand.Properties.Item['Time Limit'].Value := cTimeoutSeconds;
      lCommand.Properties.Item['Timeout'].Value := cTimeoutSeconds;
      lCommand.CommandTimeout := cTimeoutSeconds;
      lCommand.CommandText := Format('<%s>;%s;sAMAccountName,dNSHostName,%s,%s,%s,%s,%s;subtree',
        [lBase, AFilter, cAttrEncrypted, cAttrPlain, cAttrLegacy, cAttrExpiry, cAttrLegacyExpiry]);
      lRecords := lCommand.Execute;
      while not lRecords.EOF do
      begin
        Inc(lCount);
        lCandidate := Default(TRdcLapsAttributes);
        lCandidate.Found := True;
        lCandidate.SamAccountName := VarText(FieldValue(lRecords, 'sAMAccountName'));
        lCandidate.Encrypted := VarBytes(FieldValue(lRecords, cAttrEncrypted));
        lCandidate.PlainJson := VarText(FieldValue(lRecords, cAttrPlain));
        lCandidate.LegacyPassword := VarText(FieldValue(lRecords, cAttrLegacy));
        lCandidate.HasExpiry := not VarIsNull(FieldValue(lRecords, cAttrExpiry)) or not VarIsNull(FieldValue(lRecords, cAttrLegacyExpiry));
        // The filter matches the short name or the DNS name; with two objects only the exact DNS name counts.
        lExactMatch := SameText(VarText(FieldValue(lRecords, 'dNSHostName')), AHost);
        if lExactMatch then
          Inc(lExact);
        if (lCount = 1) or (lExactMatch and (lExact = 1)) then
        begin
          WipeAttributes(AAttributes);
          AAttributes := lCandidate;
        end
        else
          WipeAttributes(lCandidate);
        lRecords.MoveNext;
      end;
      lRecords.Close;
    finally
      lConnection.Close;
    end;
    if (lCount > 1) and (lExact <> 1) then
    begin
      WipeAttributes(AAttributes);
      AAttributes.Ambiguous := True;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      WipeAttributes(AAttributes);
      AError := Format(_('Active Directory kon niet worden gelezen: %s'), [E.Message]);
      Result := False;
    end;
  end;
  lRecords := Unassigned;
  lCommand := Unassigned;
  lConnection := Unassigned;
end;

function SplitAccount(const AUserName: string; out AUser, ADomain: string): Boolean;
var
  lPos: Integer;
begin
  lPos := Pos('\', AUserName);
  if lPos > 0 then
  begin
    ADomain := Copy(AUserName, 1, lPos - 1);
    AUser := Copy(AUserName, lPos + 1, MaxInt);
  end
  else
  begin
    // user@domain (UPN) or a bare name: LogonUser takes the UPN with an empty domain.
    ADomain := '';
    AUser := AUserName;
  end;
  Result := (AUser <> '') and (Pos('\', AUser) = 0);
end;

function RdcLapsFetch(const AOptions: TRdcLapsOptions; out AResult: TRdcLapsResult; out AError: string): Boolean;
var
  lAttributes: TRdcLapsAttributes;
  lBase: string;
  lDomain: string;
  lFilter: string;
  lImpersonating: Boolean;
  lTarget: string;
  lToken: THandle;
  lUser: string;
begin
  AResult := Default(TRdcLapsResult);
  Result := False;
  if not RdcLapsSearch(AOptions.Host, AOptions.Server, RdcThisPcDomain, RdcThisPcForest, AOptions.AllowForeign, lBase, lFilter, lTarget, AError) then
    Exit;
  lToken := 0;
  lImpersonating := False;
  if AOptions.UserName <> '' then
  begin
    if not SplitAccount(AOptions.UserName, lUser, lDomain) then
    begin
      AError := Format(_('"%s" is geen geldige gebruikersnaam voor Active Directory'), [AOptions.UserName]);
      Exit;
    end;
    // NEW_CREDENTIALS: the local identity stays, network access (LDAP, the DPAPI-NG key from the DC) uses this account.
    if not LogonUser(PChar(lUser), PChar(lDomain), PChar(AOptions.Password), LOGON32_LOGON_NEW_CREDENTIALS, LOGON32_PROVIDER_WINNT50, lToken) then
    begin
      AError := Format(_('aanmelden met %s lukte niet: %s'), [AOptions.UserName, SysErrorMessage(GetLastError)]);
      Exit;
    end;
    if not ImpersonateLoggedOnUser(lToken) then
    begin
      AError := Format(_('aanmelden met %s lukte niet: %s'), [AOptions.UserName, SysErrorMessage(GetLastError)]);
      CloseHandle(lToken);
      Exit;
    end;
    lImpersonating := True;
  end;
  try
    CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
    try
      if QueryAttributes(lBase, lFilter, LowerCase(Trim(AOptions.Host)), lAttributes, AError) then
      try
        Result := RdcLapsChoose(lAttributes, AOptions.LegacyAccount,
          function(const AProtected: TBytes; out AJson, ADecryptError: string): Boolean
          begin
            Result := RdcLapsDecryptBlob(AProtected, AJson, ADecryptError);
          end, AResult, AError);
      finally
        WipeAttributes(lAttributes);
      end;
    finally
      CoUninitialize;
    end;
  finally
    if lImpersonating then
    begin
      RevertToSelf;
      CloseHandle(lToken);
    end;
  end;
end;

end.
