unit RdcmX.Tests.Laps;

{
  Windows LAPS / legacy LAPS (issue #55): the parts that need no Active Directory: the JSON, the header of the
  encrypted attribute, the order of the attributes, the error texts for missing rights, the LDAP search and the
  settings. The AD query and DPAPI-NG decryption are tested by the user against a real domain.
}

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Laps, RdcmX.Model;

type
  [TestFixture]
  TLapsTests = class
  public
    [Test]
    procedure ParsesWindowsLapsJson;
    [Test]
    procedure UnwrapsEncryptedHeader;
    [Test]
    procedure ChoosesInDocumentedOrder;
    [Test]
    procedure ExplainsMissingRights;
    [Test]
    procedure SearchFilterAndTarget;
    [Test]
    procedure SearchRefusesForeignDomainsAndBadNames;
    [Test]
    procedure EncryptedWithoutAccountFails;
    [Test]
    procedure SettingsInheritAndStayOutOfRdg;
  end;

implementation

const
  cPassword = 'not-a-' + 'real-' + 'password';

function Blob(const AProtected: TBytes): TBytes;
var
  lSize: Cardinal;
begin
  SetLength(Result, 16 + Length(AProtected));
  FillChar(Result[0], 16, $11);
  lSize := Length(AProtected);
  Move(lSize, Result[8], 4);
  if Length(AProtected) > 0 then
    Move(AProtected[0], Result[16], Length(AProtected));
end;

function FakeDecrypt(const AJson: string; AOk: Boolean): TRdcLapsDecrypt;
begin
  Result :=
    function(const AProtected: TBytes; out AResultJson, AError: string): Boolean
    begin
      Result := AOk;
      if AOk then
        AResultJson := AJson
      else
        AError := 'access denied';
    end;
end;

procedure TLapsTests.ParsesWindowsLapsJson;
var
  lAccount: string;
  lPassword: string;
begin
  Assert.IsTrue(RdcLapsParseJson('{"n":"LapsAdmin","t":"1d8f00000000000","p":"' + cPassword + '"}', lAccount, lPassword));
  Assert.AreEqual('LapsAdmin', lAccount);
  Assert.AreEqual(cPassword, lPassword);
  Assert.IsFalse(RdcLapsParseJson('{"n":"LapsAdmin"}', lAccount, lPassword), 'no password');
  Assert.IsFalse(RdcLapsParseJson('{"n":"x","p":""}', lAccount, lPassword), 'empty password');
  Assert.IsFalse(RdcLapsParseJson('not json', lAccount, lPassword));
end;

procedure TLapsTests.UnwrapsEncryptedHeader;
var
  lBlob: TBytes;
  lError: string;
  lProtected: TBytes;
begin
  Assert.IsTrue(RdcLapsUnwrapEncrypted(Blob([1, 2, 3, 4]), lProtected, lError), lError);
  Assert.AreEqual(4, Integer(Length(lProtected)));
  Assert.AreEqual(Byte(1), lProtected[0]);
  Assert.IsFalse(RdcLapsUnwrapEncrypted([1, 2, 3], lProtected, lError), 'too short');
  lBlob := Blob([1, 2, 3, 4]);
  lBlob[8] := 200;
  Assert.IsFalse(RdcLapsUnwrapEncrypted(lBlob, lProtected, lError), 'size beyond the data');
end;

procedure TLapsTests.ChoosesInDocumentedOrder;
var
  lAttributes: TRdcLapsAttributes;
  lError: string;
  lResult: TRdcLapsResult;
begin
  lAttributes := Default(TRdcLapsAttributes);
  lAttributes.Found := True;
  lAttributes.SamAccountName := 'srv01$';
  lAttributes.Encrypted := Blob([9, 9]);
  lAttributes.PlainJson := '{"n":"PlainAdmin","p":"plain"}';
  lAttributes.LegacyPassword := 'legacy';
  // 1. Encrypted, when it can be decrypted.
  Assert.IsTrue(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('{"n":"EncAdmin","p":"' + cPassword + '"}', True), lResult, lError), lError);
  Assert.AreEqual('EncAdmin', lResult.UserName);
  Assert.AreEqual('SRV01', lResult.Domain, 'local account: the NetBIOS name');
  Assert.AreEqual(cPassword, lResult.Password);
  Assert.AreEqual('msLAPS-EncryptedPassword', lResult.Source);
  lResult.Wipe;
  Assert.AreEqual('', lResult.Password);
  // 2. Plain Windows LAPS when decrypting fails.
  Assert.IsTrue(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError), lError);
  Assert.AreEqual('PlainAdmin', lResult.UserName);
  Assert.AreEqual('msLAPS-Password', lResult.Source);
  // 3. Legacy LAPS with the configured account (".\" stripped).
  lAttributes.PlainJson := '';
  Assert.IsTrue(RdcLapsChoose(lAttributes, '.\LocalAdmin', FakeDecrypt('', False), lResult, lError), lError);
  Assert.AreEqual('LocalAdmin', lResult.UserName);
  Assert.AreEqual('legacy', lResult.Password);
  Assert.AreEqual('ms-Mcs-AdmPwd', lResult.Source);
end;

procedure TLapsTests.ExplainsMissingRights;
var
  lAttributes: TRdcLapsAttributes;
  lError: string;
  lResult: TRdcLapsResult;
begin
  lAttributes := Default(TRdcLapsAttributes);
  Assert.IsFalse(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError));
  Assert.Contains(lError, 'niet gevonden');
  lAttributes.Found := True;
  lAttributes.SamAccountName := 'srv01$';
  Assert.IsFalse(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError));
  Assert.Contains(lError, 'geen LAPS-wachtwoord');
  // LAPS manages it (expiration time readable) but the password attributes were left out: no read rights.
  lAttributes.HasExpiry := True;
  Assert.IsFalse(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError));
  Assert.Contains(lError, 'niet lezen');
  // Encrypted but not allowed to decrypt.
  lAttributes.Encrypted := Blob([9, 9]);
  Assert.IsFalse(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError));
  Assert.Contains(lError, 'ontsleuteld');
  Assert.Contains(lError, 'access denied');
  lAttributes.Ambiguous := True;
  Assert.IsFalse(RdcLapsChoose(lAttributes, 'Administrator', FakeDecrypt('', False), lResult, lError));
  Assert.Contains(lError, 'meer dan een');
end;

procedure TLapsTests.SearchFilterAndTarget;
var
  lBase: string;
  lError: string;
  lFilter: string;
  lTarget: string;
begin
  Assert.IsTrue(RdcLapsSearch('srv01.corp.example.com', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), lError);
  Assert.AreEqual('LDAP://corp.example.com/DC=corp,DC=example,DC=com', lBase);
  Assert.AreEqual('(&(objectCategory=computer)(|(sAMAccountName=srv01$)(dNSHostName=srv01.corp.example.com)))', lFilter);
  Assert.AreEqual('corp.example.com', lTarget);
  // Short name: this PC's domain; a DC of that domain as target.
  Assert.IsTrue(RdcLapsSearch('SRV02', 'dc01.corp.example.com', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), lError);
  // Short name with a server: the base DN comes from that server's RootDSE (it may be a DC of a child domain).
  Assert.AreEqual('LDAP://dc01.corp.example.com/', lBase);
  Assert.AreEqual('(&(objectCategory=computer)(|(sAMAccountName=srv02$)))', lFilter);
  // A child domain of this PC's domain tree is fine.
  Assert.IsTrue(RdcLapsSearch('srv03.eu.corp.example.com', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), lError);
  // A sibling domain under the forest root too.
  Assert.IsTrue(RdcLapsSearch('srv04.us.example.com', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), lError);
  // A workgroup PC with an account: a short name is searched in the domain from the settings.
  Assert.IsTrue(RdcLapsSearch('srv05', 'example.com', '', '', True, lBase, lFilter, lTarget, lError), lError);
  Assert.AreEqual('example.com', lTarget);
end;

procedure TLapsTests.SearchRefusesForeignDomainsAndBadNames;
var
  lBase: string;
  lError: string;
  lFilter: string;
  lTarget: string;
begin
  // A file must not make RDCManagerX authenticate to another domain's LDAP server...
  Assert.IsFalse(RdcLapsSearch('srv01.attacker.example', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError));
  Assert.Contains(lError, 'attacker.example');
  // ...unless an account is set (its password prompt shows the target).
  Assert.IsTrue(RdcLapsSearch('srv01.other.example', '', 'corp.example.com', 'example.com', True, lBase, lFilter, lTarget, lError), lError);
  Assert.AreEqual('other.example', lTarget);
  // A DC outside the server's domain.
  Assert.IsFalse(RdcLapsSearch('srv01.corp.example.com', 'ldap.attacker.example', 'corp.example.com', 'example.com', True, lBase, lFilter, lTarget, lError));
  Assert.IsFalse(RdcLapsSearch('10.0.0.5', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'IP address');
  Assert.IsFalse(RdcLapsSearch('[fd00::1]', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'IPv6');
  Assert.IsFalse(RdcLapsSearch('srv*)(cn=*', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'filter injection');
  Assert.IsFalse(RdcLapsSearch('averyveryverylongname', '', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'NetBIOS name too long');
  // A top-level domain is never part of this PC's domain tree (a parent of corp.example.com, but above the forest root).
  Assert.IsFalse(RdcLapsSearch('pc.com', 'attacker.com', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'TLD');
  Assert.IsFalse(RdcLapsSearch('pc', 'attacker.com', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'foreign server for a short name');
  Assert.IsFalse(RdcLapsSearch('pc.com', '', 'corp.example.com', '', False, lBase, lFilter, lTarget, lError), 'TLD without forest');
  Assert.IsFalse(RdcLapsSearch('srv01', '', '', '', False, lBase, lFilter, lTarget, lError), 'no domain known');
  Assert.IsFalse(RdcLapsSearch('srv01.corp.example.com', 'dc01/evil', 'corp.example.com', 'example.com', False, lBase, lFilter, lTarget, lError), 'bad DC');
end;

procedure TLapsTests.EncryptedWithoutAccountFails;
var
  lAttributes: TRdcLapsAttributes;
  lError: string;
  lResult: TRdcLapsResult;
begin
  lAttributes := Default(TRdcLapsAttributes);
  lAttributes.Found := True;
  lAttributes.SamAccountName := 'SRV01$';
  SetLength(lAttributes.Encrypted, 20);
  PCardinal(@lAttributes.Encrypted[8])^ := 4;
  Assert.IsFalse(RdcLapsChoose(lAttributes, '',
    function(const AProtected: TBytes; out AJson, AError: string): Boolean
    begin
      AJson := '{"p":"x' + 'y"}';
      AError := '';
      Result := True;
    end, lResult, lError));
  Assert.AreNotEqual('', lError);
  Assert.AreEqual('', lResult.Password);
end;

procedure TLapsTests.SettingsInheritAndStayOutOfRdg;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  Assert.IsFalse(TRdcxLapsSettings.InRdg, 'never in the .rdg');
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Servers')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    Assert.IsFalse(lServer.EffectiveLaps.Enabled, 'off by default');
    Assert.AreEqual('Administrator', lServer.EffectiveLaps.LegacyAccount);
    lGroup.Settings.Laps.Inherit := False;
    lGroup.Settings.Laps.Values['lapsEnabled'] := cRdcTrue;
    lGroup.Settings.Laps.Values['lapsServer'] := 'corp.example.com';
    Assert.IsTrue(lServer.EffectiveLaps.Enabled, 'inherited from the group');
    Assert.AreEqual('corp.example.com', lServer.EffectiveLaps.Server);
  finally
    lFile.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLapsTests);

end.
