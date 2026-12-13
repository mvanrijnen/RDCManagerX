unit RdcmX.Tests.LocalProfiles;

{
  Personal values in shared files (issue #4): local credential profiles (RDCMan scope="Local", defined per user
  outside the file) and %USERNAME%/%USERDOMAIN% in user names.
}

interface

uses
  System.Classes, System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Model;

type
  [TestFixture]
  TLocalProfileTests = class
  public
    [Test]
    procedure ExpandsOnlyUserVariables;
    [Test]
    procedure CustomLogonExpandsVariables;
    [Test]
    procedure LocalProfileResolvesFromThisPc;
  end;

implementation

type
  TFakeLocalProfiles = class(TInterfacedObject, IRdcLocalProfiles)
  private
    FList: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    function Find(const AName: string; out ALogon: string): Boolean;
    procedure Store(const AName, ALogon: string);
    function Names: TArray<string>;
  end;

constructor TFakeLocalProfiles.Create;
begin
  inherited Create;
  FList := TStringList.Create;
  FList.CaseSensitive := False;
end;

destructor TFakeLocalProfiles.Destroy;
begin
  FList.Free;
  inherited Destroy;
end;

function TFakeLocalProfiles.Find(const AName: string; out ALogon: string): Boolean;
begin
  Result := FList.IndexOfName(AName) >= 0;
  ALogon := FList.Values[AName];
end;

procedure TFakeLocalProfiles.Store(const AName, ALogon: string);
begin
  FList.Values[AName] := ALogon;
end;

function TFakeLocalProfiles.Names: TArray<string>;
var
  lIndex: Integer;
begin
  Result := [];
  for lIndex := 0 to FList.Count - 1 do
    Result := Result + [FList.Names[lIndex]];
end;

{ TLocalProfileTests }

procedure TLocalProfileTests.ExpandsOnlyUserVariables;
begin
  Assert.AreEqual(GetEnvironmentVariable('USERNAME'), RdcExpandUserVariables('%username%'));
  Assert.AreEqual(GetEnvironmentVariable('USERDOMAIN') + '\' + GetEnvironmentVariable('USERNAME'), RdcExpandUserVariables('%USERDOMAIN%\%USERNAME%'));
  // A file must not pull other environment values into a user name.
  Assert.AreEqual('%APPDATA%', RdcExpandUserVariables('%APPDATA%'));
  Assert.AreEqual('admin', RdcExpandUserVariables('admin'));
  Assert.AreEqual('CONTOSO\admin', RdcJoinLogon('admin', 'CONTOSO'));
  Assert.AreEqual('admin', RdcJoinLogon('admin', ''));
end;

procedure TLocalProfileTests.CustomLogonExpandsVariables;
var
  lDomain: string;
  lFile: TRdcFile;
  lServer: TRdcServer;
  lUser: string;
begin
  lFile := TRdcFile.Create('Test');
  try
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('srv01')));
    lServer.Settings.Logon.Inherit := False;
    lServer.Settings.Logon.FillDefaults;
    lServer.Settings.Logon.UserName := 'adm-%USERNAME%';
    lServer.Settings.Logon.Domain := 'CONTOSO';
    Assert.IsTrue(lServer.ResolveLogon(lDomain, lUser));
    Assert.AreEqual('adm-' + GetEnvironmentVariable('USERNAME'), lUser);
    Assert.AreEqual('CONTOSO', lDomain);
    // The file keeps the variable.
    Assert.AreEqual('adm-%USERNAME%', lServer.Settings.Logon.UserName);
  finally
    lFile.Free;
  end;
end;

procedure TLocalProfileTests.LocalProfileResolvesFromThisPc;
var
  lDomain: string;
  lFile: TRdcFile;
  lOld: IRdcLocalProfiles;
  lServer: TRdcServer;
  lUser: string;
begin
  lOld := RdcLocalProfiles;
  lFile := TRdcFile.Create('Test');
  try
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('srv01')));
    lServer.Settings.Logon.Inherit := False;
    lServer.Settings.Logon.FillDefaults;
    lServer.Settings.Logon.ProfileName := 'Beheer';
    lServer.Settings.Logon.ProfileScope := psLocal;
    Assert.IsTrue(lServer.Settings.Logon.IsExternalProfile);
    // Not defined on this PC: the prompt asks.
    RdcLocalProfiles := nil;
    Assert.IsFalse(lServer.ResolveLogon(lDomain, lUser));
    RdcLocalProfiles := TFakeLocalProfiles.Create;
    Assert.IsFalse(lServer.ResolveLogon(lDomain, lUser));
    RdcLocalProfiles.Store('beheer', 'CONTOSO\adm-jdoe');
    Assert.IsTrue(lServer.ResolveLogon(lDomain, lUser));
    Assert.AreEqual('CONTOSO', lDomain);
    Assert.AreEqual('adm-jdoe', lUser);
    // The file only names the profile.
    Assert.AreEqual('', lServer.Settings.Logon.UserName);
  finally
    lFile.Free;
    RdcLocalProfiles := lOld;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLocalProfileTests);

end.
