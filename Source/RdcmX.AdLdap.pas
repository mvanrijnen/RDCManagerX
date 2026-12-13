unit RdcmX.AdLdap;

{
  Reads the OUs and computers below an OU from Active Directory, for RdcmX.AdSync. Uses ADSI through the ADO
  provider ADsDSOObject (late bound, no type library), with the current Windows account. The bind is authenticated
  (ADS_SECURE_AUTHENTICATION: Kerberos/Negotiate) with explicit signing and sealing, never without them (no
  fallback an attacker could force). ADS_SERVER_BIND with a server. Errors name the step that failed.
  Read only. Call from a background thread: it initialises COM for that thread itself.

  The OU and server come from the file. They are validated (no characters that change the query), and the caller
  asks the user once per server + OU before the first query (a foreign file could name an attacker's LDAP server,
  to which Windows might authenticate with NTLM).
}

interface

uses
  RdcmX.AdSync;

/// <summary>False with AError on an invalid OU/server or a failed query (message from ADSI).</summary>
function RdcAdQuery(const AServer, AOuDn: string; out AEntries: TArray<TRdcAdEntry>; out AError: string): Boolean;
type
  /// <summary>Where a query goes and what deserves a warning (ConfirmAdQuery).</summary>
  TRdcAdTarget = record
    /// <summary>The server Windows will authenticate to: the domain controller from the settings, or (empty) the
    /// domain of the DC= parts of the OU, which ADSI locates through DNS - not necessarily the domain of this PC.</summary>
    Target: string;
    ServerGiven: Boolean;
    IsIpAddress: Boolean;
    /// <summary>Target is not this PC's domain or below it (or this PC is in no domain).</summary>
    OutsidePcDomain: Boolean;
  end;

/// <summary>"OU=x,DC=contoso,DC=com" -> "contoso.com" (lower case; '' without DC= parts).</summary>
function RdcAdDomainOfDn(const ADn: string): string;
/// <summary>DNS domain of this PC ('' when not in a domain).</summary>
function RdcThisPcDomain: string;
function RdcAdTargetOf(const AServer, AOuDn, APcDomain: string): TRdcAdTarget;

/// <summary>OU and server usable in an ADsPath (no &lt; &gt; ; or line breaks; server without / or spaces).</summary>
function RdcAdIsValidPath(const AServer, AOuDn: string; out AError: string): Boolean;

implementation

uses
  Winapi.ActiveX, Winapi.Windows,
  System.Generics.Collections, System.SysUtils, System.Variants, System.Win.ComObj,
  mvr.Core.Lang;

const
  ADS_SECURE_AUTHENTICATION = $1;
  ADS_USE_SIGNING = $40;
  ADS_USE_SEALING = $80;
  ADS_SERVER_BIND = $200;
  ADS_UF_ACCOUNTDISABLE = $2;
  cPageSize = 1000;
  cSearchScopeSubtree = 2;
  /// <summary>More entries than this: refused with a message (narrow the OU or use the name filter).</summary>
  cMaxEntries = 5000;
  /// <summary>Seconds; a hanging server must not block the refresh of this group forever.</summary>
  cTimeoutSeconds = 60;

function RdcAdDomainOfDn(const ADn: string): string;
var
  lPart: string;
begin
  Result := '';
  for lPart in RdcAdNormalizeDn(ADn).Split([',']) do
    if lPart.StartsWith('dc=') then
    begin
      if Result <> '' then
        Result := Result + '.';
      Result := Result + Copy(lPart, 4, MaxInt);
    end;
end;

function RdcThisPcDomain: string;
var
  lBuffer: array[0..255] of Char;
  lSize: DWORD;
begin
  lSize := Length(lBuffer);
  if GetComputerNameEx(ComputerNameDnsDomain, lBuffer, lSize) then
    Result := LowerCase(string(lBuffer))
  else
    Result := '';
end;

function IsIpAddress(const AHost: string): Boolean;
var
  lChar: Char;
begin
  if AHost.Contains(':') then
    Exit(True); // IPv6
  Result := AHost <> '';
  for lChar in AHost do
    if not CharInSet(lChar, ['0'..'9', '.']) then
      Exit(False);
end;

function RdcAdTargetOf(const AServer, AOuDn, APcDomain: string): TRdcAdTarget;
var
  lPcDomain: string;
begin
  Result := Default(TRdcAdTarget);
  Result.ServerGiven := Trim(AServer) <> '';
  if Result.ServerGiven then
    Result.Target := LowerCase(Trim(AServer))
  else
    Result.Target := RdcAdDomainOfDn(AOuDn);
  Result.IsIpAddress := IsIpAddress(Result.Target);
  lPcDomain := LowerCase(Trim(APcDomain));
  Result.OutsidePcDomain := (lPcDomain = '') or Result.IsIpAddress or
    not (SameText(Result.Target, lPcDomain) or Result.Target.EndsWith('.' + lPcDomain));
end;

function RdcAdIsValidPath(const AServer, AOuDn: string; out AError: string): Boolean;
var
  lChar: Char;
begin
  AError := '';
  Result := False;
  if Trim(AOuDn) = '' then
  begin
    AError := _('Geen OU opgegeven.');
    Exit;
  end;
  for lChar in AOuDn do
    if CharInSet(lChar, ['<', '>', ';', #10, #13]) then
    begin
      AError := Format(_('De OU "%s" bevat een ongeldig teken.'), [AOuDn]);
      Exit;
    end;
  if not AOuDn.Contains('=') then
  begin
    AError := Format(_('"%s" is geen distinguished name (bijv. OU=Computers,DC=contoso,DC=com).'), [AOuDn]);
    Exit;
  end;
  for lChar in AServer do
    if CharInSet(lChar, ['<', '>', ';', '/', '\', ' ', #10, #13]) then
    begin
      AError := Format(_('De domeincontroller "%s" bevat een ongeldig teken.'), [AServer]);
      Exit;
    end;
  Result := True;
end;

function FieldText(const ARecordSet: OleVariant; const AName: string): string;
var
  lValue: OleVariant;
begin
  lValue := ARecordSet.Fields[AName].Value;
  if VarIsNull(lValue) or VarIsEmpty(lValue) then
    Result := ''
  else if VarIsArray(lValue) then
    Result := VarToStr(lValue[VarArrayLowBound(lValue, 1)])
  else
    Result := VarToStr(lValue);
end;

function QueryWithFlags(const ABase: string; AFlags: Integer; out AEntries: TArray<TRdcAdEntry>; out AError: string): Boolean;
var
  lCommand: OleVariant;
  lConnection: OleVariant;
  lList: TList<TRdcAdEntry>;
  lRecords: OleVariant;
  lStep: string;
  lUac: Integer;

  procedure AddEntry(const AEntry: TRdcAdEntry);
  begin
    if lList.Count >= cMaxEntries then
      raise Exception.CreateFmt(_('Meer dan %d objecten in deze OU; kies een kleinere OU of gebruik het naamfilter.'), [cMaxEntries]);
    lList.Add(AEntry);
  end;

  procedure Run(const AFilter, AAttributes: string);
  begin
    lCommand.CommandText := Format('<%s>;%s;%s;subtree', [ABase, AFilter, AAttributes]);
    lRecords := lCommand.Execute;
  end;

begin
  AEntries := [];
  AError := '';
  lList := TList<TRdcAdEntry>.Create;
  try
    lList.Capacity := cPageSize;
    lStep := 'connect';
    lConnection := CreateOleObject('ADODB.Connection');
    lConnection.Provider := 'ADsDSOObject';
    // A variable goes by reference (VT_BYREF) in a late-bound call, which ADO refuses for Property.Value ("the
    // property value is not valid"): pass a value.
    lConnection.Properties.Item['ADSI Flag'].Value := VarAsType(AFlags, varInteger);
    lConnection.Open('Active Directory Provider');
    try
      lCommand := CreateOleObject('ADODB.Command');
      lCommand.ActiveConnection := lConnection;
      lCommand.Properties.Item['Page Size'].Value := cPageSize;
      lCommand.Properties.Item['Searchscope'].Value := cSearchScopeSubtree;
      // Server-side time limit and client-side timeout (seconds).
      lCommand.Properties.Item['Time Limit'].Value := cTimeoutSeconds;
      lCommand.Properties.Item['Timeout'].Value := cTimeoutSeconds;
      lCommand.CommandTimeout := cTimeoutSeconds;

      lStep := 'OUs';
      Run('(objectCategory=organizationalUnit)', 'distinguishedName,name');
      while not lRecords.EOF do
      begin
        AddEntry(TRdcAdEntry.Ou(FieldText(lRecords, 'distinguishedName'), FieldText(lRecords, 'name')));
        lRecords.MoveNext;
      end;
      lRecords.Close;

      lStep := 'computers';
      Run('(objectCategory=computer)', 'distinguishedName,name,dNSHostName,userAccountControl');
      while not lRecords.EOF do
      begin
        lUac := StrToIntDef(FieldText(lRecords, 'userAccountControl'), 0);
        AddEntry(TRdcAdEntry.Computer(FieldText(lRecords, 'distinguishedName'), FieldText(lRecords, 'name'), FieldText(lRecords, 'dNSHostName'), (lUac and ADS_UF_ACCOUNTDISABLE) <> 0));
        lRecords.MoveNext;
      end;
      lRecords.Close;
    finally
      lConnection.Close;
    end;
    AEntries := lList.ToArray;
    Result := True;
  except
    on E: Exception do
    begin
      AError := Format('%s (%s, ADSI flags $%x)', [E.Message, lStep, AFlags]);
      AEntries := [];
      Result := False;
    end;
  end;
  lList.Free;
  lRecords := Unassigned;
  lCommand := Unassigned;
  lConnection := Unassigned;
end;

function RdcAdQuery(const AServer, AOuDn: string; out AEntries: TArray<TRdcAdEntry>; out AError: string): Boolean;
var
  lBase: string;
  lFlags: Integer;
begin
  AEntries := [];
  AError := '';
  if not RdcAdIsValidPath(AServer, AOuDn, AError) then
    Exit(False);
  // ADsPath: LDAP://[server/]DN; a '/' inside the DN must be escaped.
  lBase := 'LDAP://';
  if AServer <> '' then
    lBase := lBase + AServer + '/';
  lBase := lBase + StringReplace(Trim(AOuDn), '/', '\/', [rfReplaceAll]);
  lFlags := ADS_SECURE_AUTHENTICATION;
  if AServer <> '' then
    lFlags := lFlags or ADS_SERVER_BIND;

  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    // Always signed and sealed; no retry without them: an attacker in between could force that fallback unseen
    // (third security review).
    Result := QueryWithFlags(lBase, lFlags or ADS_USE_SIGNING or ADS_USE_SEALING, AEntries, AError);
  finally
    CoUninitialize;
  end;
end;

end.
