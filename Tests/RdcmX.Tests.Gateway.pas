unit RdcmX.Tests.Gateway;

interface

uses
  System.Generics.Collections, System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Credentials, RdcmX.GatewayConfig, RdcmX.Model, RdcmX.RdpErrors;

type
  TGatewaySecrets = class(TInterfacedObject, IRdcSecretAccess)
  public
    Items: TDictionary<string, string>;
    constructor Create;
    destructor Destroy; override;
    function CanStoreSecrets: Boolean;
    function HasSecret(const ATarget: string): Boolean;
    function LoadSecret(const ATarget, AReason: string; out ASecret: string): Boolean;
    function SaveSecret(const ATarget, AAccount, ASecret, AReason: string): Boolean;
    procedure DeleteSecret(const ATarget: string);
    procedure DeleteSecretsWithPrefix(const APrefix: string);
  end;

  [TestFixture]
  TGatewayTests = class
  private
    function NewGateway: TRdcGatewayDef;
  public
    [Test]
    procedure SeparateCredentialsComeFromTheirOwnVaultItem;
    [Test]
    procedure SmartCardGatewayNeverGetsServerCredentials;
    [Test]
    procedure AutoDetectConnectsThroughTheGateway;
    [Test]
    procedure RdgSettingsOnlyForDirectAndInherit;
    [Test]
    procedure ServerDirectOverridesGroupGateway;
    [Test]
    procedure GatewayDisconnectReasonsAreClassified;
    [Test]
    procedure ConnectTimeoutIsClampedAndInherits;
  end;

implementation

const
  cServerPasswordTarget = 'RDCManagerX:account:corp\admin';

{ TGatewaySecrets }

constructor TGatewaySecrets.Create;
begin
  inherited Create;
  Items := TDictionary<string, string>.Create;
end;

destructor TGatewaySecrets.Destroy;
begin
  Items.Free;
  inherited Destroy;
end;

function TGatewaySecrets.CanStoreSecrets: Boolean;
begin
  Result := True;
end;

function TGatewaySecrets.HasSecret(const ATarget: string): Boolean;
begin
  Result := Items.ContainsKey(ATarget);
end;

function TGatewaySecrets.LoadSecret(const ATarget, AReason: string; out ASecret: string): Boolean;
begin
  Result := Items.TryGetValue(ATarget, ASecret);
end;

function TGatewaySecrets.SaveSecret(const ATarget, AAccount, ASecret, AReason: string): Boolean;
begin
  Items.AddOrSetValue(ATarget, ASecret);
  Result := True;
end;

procedure TGatewaySecrets.DeleteSecret(const ATarget: string);
begin
  Items.Remove(ATarget);
end;

procedure TGatewaySecrets.DeleteSecretsWithPrefix(const APrefix: string);
begin
end;

{ TGatewayTests }

function TGatewayTests.NewGateway: TRdcGatewayDef;
begin
  Result := TRdcGatewayDef.Create;
  Result.Id := '{AAAAAAAA-0000-0000-0000-000000000001}';
  Result.Name := 'Test gateway';
  Result.HostName := 'rdg.example.com';
  Result.Port := 0;
  Result.CredsMode := gcmSeparate;
  Result.AuthMethod := glmNTLM;
  Result.UserName := 'gwuser';
  Result.Domain := 'CORP';
end;

procedure TGatewayTests.SeparateCredentialsComeFromTheirOwnVaultItem;
var
  lConnect: TRdcGatewayConnect;
  lGateway: TRdcGatewayDef;
  lSecrets: TGatewaySecrets;
  lSecretsRef: IRdcSecretAccess;
begin
  lSecrets := TGatewaySecrets.Create;
  lSecretsRef := lSecrets;
  lGateway := NewGateway;
  try
    // The server's password sits in the vault too: the gateway must only get its own item.
    lSecrets.Items.Add(cServerPasswordTarget, 'server' + '-secret');
    lSecrets.Items.Add(TRdcPasswordVault.GatewayTarget(lGateway.Id, lGateway.Address), 'gateway' + '-secret');
    lConnect := RdcGatewayFromDef(lGateway, lSecretsRef);
    Assert.IsTrue(lConnect.Enabled);
    Assert.IsFalse(lConnect.CredSharing, 'separate credentials are not shared');
    Assert.AreEqual('gwuser', lConnect.UserName);
    Assert.AreEqual('CORP', lConnect.Domain);
    Assert.AreEqual('gateway' + '-secret', lConnect.Password);
    lConnect.Wipe;
    Assert.AreEqual('', lConnect.Password);
    // Another host (a file that changed it) does not get the stored password; Windows asks instead.
    lGateway.HostName := 'rdg.attacker.example';
    lConnect := RdcGatewayFromDef(lGateway, lSecretsRef);
    Assert.AreEqual('', lConnect.Password);
    Assert.AreEqual('rdg.attacker.example', lConnect.HostName);
    // A port other than 443 goes into the host name.
    lGateway.Port := 4443;
    Assert.AreEqual('rdg.attacker.example:4443', RdcGatewayFromDef(lGateway, nil).HostName);
  finally
    lGateway.Free;
  end;
end;

procedure TGatewayTests.SmartCardGatewayNeverGetsServerCredentials;
var
  lConnect: TRdcGatewayConnect;
  lGateway: TRdcGatewayDef;
  lSecrets: TGatewaySecrets;
  lSecretsRef: IRdcSecretAccess;
begin
  lSecrets := TGatewaySecrets.Create;
  lSecretsRef := lSecrets;
  lGateway := NewGateway;
  try
    lSecrets.Items.Add(TRdcPasswordVault.GatewayTarget(lGateway.Id, lGateway.Address), 'gateway' + '-secret');
    lGateway.CredsMode := gcmSmartCard;
    lConnect := RdcGatewayFromDef(lGateway, lSecretsRef);
    Assert.IsFalse(lConnect.CredSharing);
    Assert.AreEqual(Cardinal(cRdcGatewayCredsSmartCard), lConnect.CredsSource);
    Assert.AreEqual('', lConnect.Password);
    // "Same as the session" with a smart-card logon method: still no sharing.
    lGateway.CredsMode := gcmSession;
    lGateway.AuthMethod := glmSmartCard;
    lConnect := RdcGatewayFromDef(lGateway, lSecretsRef);
    Assert.IsFalse(lConnect.CredSharing, 'smart card gateway with session credentials');
    // Separate credentials with a smart card: no password either.
    lGateway.CredsMode := gcmSeparate;
    lConnect := RdcGatewayFromDef(lGateway, lSecretsRef);
    Assert.AreEqual('', lConnect.Password);
    // Shared credentials with a password gateway.
    lGateway.CredsMode := gcmSession;
    lGateway.AuthMethod := glmNTLM;
    Assert.IsTrue(RdcGatewayFromDef(lGateway, lSecretsRef).CredSharing);
  finally
    lGateway.Free;
  end;
end;

procedure TGatewayTests.AutoDetectConnectsThroughTheGateway;
var
  lGateway: TRdcGatewayDef;
begin
  lGateway := NewGateway;
  try
    lGateway.Usage := guAutoDetect;
    Assert.IsTrue(RdcGatewayFromDef(lGateway, nil).Enabled);
    Assert.IsFalse(RdcGatewayFromDef(lGateway, nil).BypassLocal, 'an old AutoDetect value means Always');
    lGateway.Usage := guBypassLocal;
    Assert.IsTrue(RdcGatewayFromDef(lGateway, nil).BypassLocal);
    lGateway.HostName := '';
    Assert.IsFalse(RdcGatewayFromDef(lGateway, nil).Enabled, 'no host = no gateway');
  finally
    lGateway.Free;
  end;
end;

procedure TGatewayTests.RdgSettingsOnlyForDirectAndInherit;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
  lConnect: TRdcGatewayConnect;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Servers')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    Assert.IsFalse(RdcGatewayFromRdg(lServer).Enabled, 'no gatewaySettings');
    // .rdg gatewaySettings on the group: the server inherits them (route Direct).
    lGroup.Settings.Gateway.Inherit := False;
    lGroup.Settings.Gateway.Values['enabled'] := cRdcTrue;
    lGroup.Settings.Gateway.Values['hostName'] := ' rdg-rdcman.example.com ';
    lGroup.Settings.Gateway.Values['logonMethod'] := 'NTLM';
    lGroup.Settings.Gateway.Values['credSharing'] := cRdcTrue;
    lConnect := RdcGatewayFromRdg(lServer);
    Assert.IsTrue(lConnect.Enabled);
    Assert.AreEqual('rdg-rdcman.example.com', lConnect.HostName);
    Assert.IsTrue(lConnect.CredSharing);
    Assert.AreEqual('', lConnect.Password, 'route Direct never passes a gateway password');
    // Smart card in the .rdg: never shared.
    lGroup.Settings.Gateway.Values['logonMethod'] := 'SmartCard';
    Assert.IsFalse(RdcGatewayFromRdg(lServer).CredSharing);
    // Enabled without a host: no gateway.
    lGroup.Settings.Gateway.Values['hostName'] := '';
    Assert.IsFalse(RdcGatewayFromRdg(lServer).Enabled);
  finally
    lFile.Free;
  end;
end;

procedure TGatewayTests.ServerDirectOverridesGroupGateway;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Servers')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    lGroup.Settings.Route.Inherit := False;
    lGroup.Settings.Route.RouteId := cRdcRouteGateway;
    lGroup.Settings.Route.GatewayId := '{AAAAAAAA-0000-0000-0000-000000000001}';
    Assert.AreEqual(cRdcRouteGateway, lServer.EffectiveRoute.RouteId, 'inherited from the group');
    lServer.Settings.Route.Inherit := False;
    lServer.Settings.Route.RouteId := cRdcRouteDirect;
    Assert.AreEqual(cRdcRouteDirect, lServer.EffectiveRoute.RouteId, 'own route wins');
    Assert.IsFalse(TRdcxRouteSettings.InRdg, 'the route never goes into the .rdg');
  finally
    lFile.Free;
  end;
end;

procedure TGatewayTests.GatewayDisconnectReasonsAreClassified;
var
  lText: string;
begin
  Assert.AreEqual(Ord(gekUnreachable), Ord(RdcGatewayErrorKind(50331660)), 'address unreachable');
  Assert.AreEqual(Ord(gekCertificate), Ord(RdcGatewayErrorKind(50331654)), 'certificate name mismatch');
  Assert.AreEqual(Ord(gekDenied), Ord(RdcGatewayErrorKind(50331675)), 'not in the CAP');
  Assert.AreEqual(Ord(gekDenied), Ord(RdcGatewayErrorKind(50331676)), 'RAP');
  Assert.AreEqual(Ord(gekEnded), Ord(RdcGatewayErrorKind(50331673)), 'ended by the administrator');
  Assert.AreEqual(Ord(gekNone), Ord(RdcGatewayErrorKind(50331649)), 'invalid password is not a gateway reason');
  Assert.AreEqual(Ord(gekNone), Ord(RdcGatewayErrorKind(3)), 'server disconnect');
  Assert.AreEqual(Ord(gekNone), Ord(RdcGatewayErrorKind(2055)), 'logon failure');
  lText := RdcGatewayErrorText(gekDenied, 'rdg.example.com', 'Beschrijving', 50331675, 0);
  Assert.Contains(lText, 'rdg.example.com');
  Assert.Contains(lText, 'Beschrijving');
  Assert.Contains(lText, '50331675');
end;

procedure TGatewayTests.ConnectTimeoutIsClampedAndInherits;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Servers')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    Assert.AreEqual(0, lServer.EffectiveExperience.ConnectTimeout, 'default = the control''s own');
    lGroup.Settings.Experience.Inherit := False;
    lGroup.Settings.Experience.Values['connectTimeout'] := '45';
    Assert.AreEqual(45, lServer.EffectiveExperience.ConnectTimeout);
    lGroup.Settings.Experience.Values['connectTimeout'] := '9999';
    Assert.AreEqual(cRdcMaxConnectTimeout, lServer.EffectiveExperience.ConnectTimeout);
    lGroup.Settings.Experience.Values['connectTimeout'] := '-5';
    Assert.AreEqual(0, lServer.EffectiveExperience.ConnectTimeout);
  finally
    lFile.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TGatewayTests);

end.
