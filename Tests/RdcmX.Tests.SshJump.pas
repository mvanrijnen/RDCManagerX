unit RdcmX.Tests.SshJump;

{
  SSH jump host route (issue #49): validation of the definitions, the bridge config, the vault targets, the host key
  answer of the bridge and storage. The SSH connection itself (host key check, password, key, agent, forwarding,
  reconnect) is tested in Go (Bridge\tsbridge\ssh_test.go) against an SSH server inside the test.
}

interface

uses
  System.JSON, System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Credentials, RdcmX.Model, RdcmX.SshJump, RdcmX.Storage.Json, RdcmX.Tailscale;

type
  [TestFixture]
  TSshJumpTests = class
  private
    function NewDef: TRdcSshJumpDef;
  public
    [Test]
    procedure CheckDefRefusesBadValues;
    [Test]
    procedure BuildsBridgeConfig;
    [Test]
    procedure SecretGoesToTheRightField;
    [Test]
    procedure NeedsSecretByMethod;
    [Test]
    procedure VaultTargetsBoundToHostAndUser;
    [Test]
    procedure HostKeyAnswerIsParsed;
    [Test]
    procedure DefinitionsRoundTrip;
    [Test]
    procedure RouteSettingsStoreJumpIdAndHost;
    [Test]
    procedure TargetHostValidation;
    [Test]
    procedure ProbeReportsUnreachableHost;
  end;

implementation

uses
  System.IOUtils,
  RdcmX.Terminal.Commands;

function TSshJumpTests.NewDef: TRdcSshJumpDef;
begin
  Result := TRdcSshJumpDef.Create;
  Result.Id := '{11111111-2222-3333-4444-555555555555}';
  Result.Name := 'Bastion';
  Result.HostName := 'bastion.example.org';
  Result.UserName := 'jumper';
  Result.AuthMethod := sjaPassword;
end;

procedure TSshJumpTests.CheckDefRefusesBadValues;
var
  lDef: TRdcSshJumpDef;
  lError: string;

  procedure ExpectFail(const AWhat: string);
  begin
    Assert.IsFalse(RdcSshJumpCheckDef(lDef, lError), AWhat + ' accepted');
    Assert.IsNotEmpty(lError, AWhat);
  end;

begin
  lDef := NewDef;
  try
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), lError);
    lDef.HostName := '-oProxyCommand=calc';
    ExpectFail('option as host');
    lDef.HostName := 'bastion.example.org:2222';
    ExpectFail('port in host');
    lDef.HostName := 'bastion example';
    ExpectFail('space in host');
    lDef.HostName := '';
    ExpectFail('empty host');
    lDef.HostName := '[fd00::1]';
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), 'bracketed IPv6: ' + lError);
    lDef.HostName := 'bastion.example.org';
    lDef.Port := 70000;
    ExpectFail('port out of range');
    lDef.Port := 2222;
    lDef.UserName := '';
    ExpectFail('empty user');
    lDef.UserName := '-l root';
    ExpectFail('option as user');
    lDef.UserName := 'jumper';
    lDef.AuthMethod := sjaKey;
    lDef.KeyFile := '';
    ExpectFail('key method without key file');
    lDef.KeyFile := '\\server\share\id_ed25519';
    ExpectFail('UNC key file');
    lDef.KeyFile := 'id_ed25519';
    ExpectFail('relative key file');
    lDef.KeyFile := '~\.ssh\id_ed25519';
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), lError);
    // A PuTTY key is read by the bridge itself (#54).
    lDef.KeyFile := 'C:\Keys\jump.ppk';
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), lError);
    lDef.AuthMethod := sjaAgent;
    lDef.KeyFile := '';
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), lError);
    lDef.AuthMethod := sjaPageant;
    Assert.IsTrue(RdcSshJumpCheckDef(lDef, lError), lError);
  finally
    lDef.Free;
  end;
end;

procedure TSshJumpTests.BuildsBridgeConfig;
var
  lConfig: TRdcTailnetConfig;
  lDef: TRdcSshJumpDef;
  lError: string;
  lJson: TJSONObject;
begin
  lDef := NewDef;
  try
    lDef.HostName := '[fd00::1]';
    lDef.AuthMethod := sjaKey;
    lDef.KeyFile := '~\.ssh\id_ed25519';
    Assert.IsTrue(RdcBuildSshJumpConfig(lDef, lConfig, lError), lError);
    // The id carries a hash of the logon details: a changed definition gets a connection of its own.
    Assert.IsTrue(lConfig.Id.StartsWith('ssh:' + LowerCase(lDef.Id) + ':'), lConfig.Id);
    Assert.AreEqual(lConfig.Id, RdcSshJumpManagerId(lDef));
    lDef.HostName := 'bastion2.example.com';
    Assert.AreNotEqual(lConfig.Id, RdcSshJumpManagerId(lDef), 'host changed');
    lDef.HostName := '[fd00::1]';
    lDef.UserName := lDef.UserName + 'x';
    Assert.AreNotEqual(lConfig.Id, RdcSshJumpManagerId(lDef), 'user changed');
    Assert.AreEqual(cRdcTunnelSsh, lConfig.Kind);
    Assert.AreEqual('fd00::1', lConfig.SshHost);
    Assert.AreEqual(22, lConfig.SshPort);
    Assert.AreEqual('key', lConfig.SshAuth);
    Assert.AreEqual(TPath.Combine(GetEnvironmentVariable('USERPROFILE'), '.ssh\id_ed25519'), lConfig.SshKeyFile);
    lJson := TJSONObject.ParseJSONValue(lConfig.ToJson) as TJSONObject;
    try
      Assert.AreEqual('ssh', lJson.GetValue<string>('kind'));
      Assert.AreEqual('jumper', lJson.GetValue<string>('user'));
      Assert.AreEqual('', lJson.GetValue<string>('password'));
      Assert.AreEqual('', lJson.GetValue<string>('approvedHostKey'));
    finally
      lJson.Free;
    end;
    lDef.HostName := 'bad host';
    Assert.IsFalse(RdcBuildSshJumpConfig(lDef, lConfig, lError));
  finally
    lDef.Free;
  end;
end;

procedure TSshJumpTests.SecretGoesToTheRightField;
var
  lConfig: TRdcTailnetConfig;
  lDef: TRdcSshJumpDef;
  lError: string;
  lSecret: string;
begin
  lSecret := 'not' + '-a-real-' + 'secret';
  lDef := NewDef;
  try
    Assert.IsTrue(RdcBuildSshJumpConfig(lDef, lConfig, lError), lError);
    RdcSshJumpSetSecret(lDef, lConfig, lSecret);
    Assert.AreEqual(lSecret, lConfig.SshPassword);
    Assert.AreEqual('', lConfig.SshPassphrase);
    lConfig.Wipe;
    Assert.AreNotEqual(lSecret, lConfig.SshPassword, 'Wipe must clear the password');
    lDef.AuthMethod := sjaKey;
    lDef.KeyFile := 'C:\keys\id_ed25519';
    Assert.IsTrue(RdcBuildSshJumpConfig(lDef, lConfig, lError), lError);
    RdcSshJumpSetSecret(lDef, lConfig, lSecret);
    Assert.AreEqual(lSecret, lConfig.SshPassphrase);
    Assert.AreEqual('', lConfig.SshPassword);
    lConfig.Wipe;
    Assert.AreNotEqual(lSecret, lConfig.SshPassphrase, 'Wipe must clear the passphrase');
  finally
    lDef.Free;
  end;
end;

procedure TSshJumpTests.NeedsSecretByMethod;
var
  lDef: TRdcSshJumpDef;
begin
  lDef := NewDef;
  try
    Assert.IsTrue(RdcSshJumpNeedsSecret(lDef), 'password');
    lDef.AuthMethod := sjaKey;
    Assert.IsFalse(RdcSshJumpNeedsSecret(lDef), 'key without passphrase');
    lDef.KeyPassphrase := True;
    Assert.IsTrue(RdcSshJumpNeedsSecret(lDef), 'key with passphrase');
    lDef.AuthMethod := sjaAgent;
    Assert.IsFalse(RdcSshJumpNeedsSecret(lDef), 'agent');
    lDef.AuthMethod := sjaPageant;
    Assert.IsFalse(RdcSshJumpNeedsSecret(lDef), 'pageant');
  finally
    lDef.Free;
  end;
end;

procedure TSshJumpTests.VaultTargetsBoundToHostAndUser;
var
  lBase: string;
  lDef: TRdcSshJumpDef;
begin
  lDef := NewDef;
  try
    lBase := RdcSshJumpSecretTarget(lDef);
    Assert.StartsWith(TRdcPasswordVault.SshJumpTargetPrefix(lDef.Id), lBase);
    lDef.HostName := 'other.example.org';
    Assert.AreNotEqual(lBase, RdcSshJumpSecretTarget(lDef), 'another host must not get the password');
    lDef.HostName := 'bastion.example.org';
    lDef.Port := 2222;
    Assert.AreNotEqual(lBase, RdcSshJumpSecretTarget(lDef), 'another port must not get the password');
    lDef.Port := 22;
    Assert.AreEqual(lBase, RdcSshJumpSecretTarget(lDef), 'port 22 is the default');
    lDef.UserName := 'root';
    Assert.AreNotEqual(lBase, RdcSshJumpSecretTarget(lDef), 'another user must not get the password');
    lDef.UserName := 'jumper';
    lDef.AuthMethod := sjaKey;
    Assert.AreNotEqual(lBase, RdcSshJumpSecretTarget(lDef), 'a passphrase is not the password');
  finally
    lDef.Free;
  end;
  Assert.AreNotEqual(TRdcPasswordVault.SshJumpHostKey('SHA256:aaaa', 'srv1:3389'), TRdcPasswordVault.SshJumpHostKey('SHA256:bbbb', 'srv1:3389'), 'another jump host key');
  Assert.AreNotEqual(TRdcPasswordVault.SshJumpHostKey('SHA256:aaaa', 'srv1:3389'), TRdcPasswordVault.SshJumpHostKey('SHA256:aaaa', 'srv2:3389'), 'another target');
  Assert.AreNotEqual(TRdcPasswordVault.SshJumpHostKey('SHA256:aaaa', 'srv1:3389'), TRdcPasswordVault.SshJumpHostKey('SHA256:AAAA', 'srv1:3389'), 'fingerprints are case-sensitive');
end;

procedure TSshJumpTests.HostKeyAnswerIsParsed;
var
  lInfo: TRdcSshHostKeyInfo;
begin
  lInfo := TRdcSshHostKeyInfo.FromJson('{"status":"unknown","fingerprint":"SHA256:abc","keyType":"ssh-ed25519","error":""}');
  Assert.AreEqual(Ord(shkUnknown), Ord(lInfo.Status));
  Assert.AreEqual('SHA256:abc', lInfo.Fingerprint);
  Assert.AreEqual('ssh-ed25519', lInfo.KeyType);
  Assert.AreEqual(Ord(shkKnown), Ord(TRdcSshHostKeyInfo.FromJson('{"status":"known","fingerprint":"SHA256:abc"}').Status));
  Assert.AreEqual(Ord(shkChanged), Ord(TRdcSshHostKeyInfo.FromJson('{"status":"changed","fingerprint":"SHA256:abc"}').Status));
  lInfo := TRdcSshHostKeyInfo.FromJson('{"status":"error","error":"unreachable"}');
  Assert.AreEqual(Ord(shkError), Ord(lInfo.Status));
  Assert.AreEqual('unreachable', lInfo.Error);
  // A key status without a usable fingerprint can never be approved.
  Assert.AreEqual(Ord(shkError), Ord(TRdcSshHostKeyInfo.FromJson('{"status":"unknown","fingerprint":""}').Status));
  Assert.AreEqual(Ord(shkError), Ord(TRdcSshHostKeyInfo.FromJson('not json').Status));
end;

procedure TSshJumpTests.DefinitionsRoundTrip;
var
  lDef: TRdcSshJumpDef;
  lFile: TRdcFile;
  lRead: TRdcFile;
  lRoot: TJSONObject;
begin
  lFile := TRdcFile.Create('Test');
  lRead := TRdcFile.Create('Test');
  lRoot := TJSONObject.Create;
  try
    lDef := NewDef;
    lDef.Port := 2222;
    lDef.AuthMethod := sjaKey;
    lDef.KeyFile := '~\.ssh\id_ed25519';
    lDef.KeyPassphrase := True;
    lDef.LocalAddress := '127.0.0.3';
    lFile.SshJumps.Add(lDef);
    lDef := NewDef;
    lDef.Id := '{99999999-2222-3333-4444-555555555555}';
    lDef.AuthMethod := sjaPageant;
    lFile.SshJumps.Add(lDef);
    TRdcJsonFormat.DefinitionsToJson(lFile, lRoot);
    Assert.IsNotNull(lRoot.GetValue('sshJumps'));
    Assert.IsFalse(lRoot.ToJSON.Contains('password'), 'no secret in the file');
    TRdcJsonFormat.JsonToDefinitions(lRoot, lRead);
    Assert.AreEqual(2, Integer(lRead.SshJumps.Count));
    Assert.AreEqual(Ord(sjaPageant), Ord(lRead.FindSshJump('{99999999-2222-3333-4444-555555555555}').AuthMethod));
    lDef := lRead.FindSshJump('{11111111-2222-3333-4444-555555555555}');
    Assert.IsNotNull(lDef);
    Assert.AreEqual('Bastion', lDef.Name);
    Assert.AreEqual('bastion.example.org', lDef.HostName);
    Assert.AreEqual(2222, lDef.Port);
    Assert.AreEqual('jumper', lDef.UserName);
    Assert.AreEqual(Ord(sjaKey), Ord(lDef.AuthMethod));
    Assert.AreEqual('~\.ssh\id_ed25519', lDef.KeyFile);
    Assert.IsTrue(lDef.KeyPassphrase);
    Assert.AreEqual('127.0.0.3', lDef.LocalAddress);
    Assert.AreEqual('bastion.example.org:2222', lDef.Address);
  finally
    lRoot.Free;
    lRead.Free;
    lFile.Free;
  end;
end;

procedure TSshJumpTests.RouteSettingsStoreJumpIdAndHost;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Group')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv1')));
    lFile.SshJumps.Add(NewDef);
    lGroup.Settings.Route.Inherit := False;
    lGroup.Settings.Route.RouteId := cRdcRouteSshJump;
    lGroup.Settings.Route.SshJumpId := lFile.SshJumps[0].Id;
    lGroup.Settings.Route.SshJumpHost := '10.0.0.5';
    // The server inherits the group's route.
    Assert.AreEqual(cRdcRouteSshJump, lServer.EffectiveRoute.RouteId);
    Assert.AreEqual(lFile.SshJumps[0].Id, lServer.EffectiveRoute.SshJumpId);
    Assert.AreEqual('10.0.0.5', lServer.EffectiveRoute.SshJumpHost);
    Assert.AreEqual(1, lFile.SshJumpUsageCount(lFile.SshJumps[0].Id));
    Assert.AreEqual(0, lFile.SshJumpUsageCount('{other}'));
  finally
    lFile.Free;
  end;
end;

procedure TSshJumpTests.TargetHostValidation;
begin
  Assert.IsTrue(RdcSshIsValidTargetHost('srv1'));
  Assert.IsTrue(RdcSshIsValidTargetHost('srv1.corp.example'));
  Assert.IsTrue(RdcSshIsValidTargetHost('10.0.0.5'));
  Assert.IsTrue(RdcSshIsValidTargetHost('[fd00::5]'));
  Assert.IsFalse(RdcSshIsValidTargetHost(''));
  Assert.IsFalse(RdcSshIsValidTargetHost('-oProxyCommand=calc'));
  Assert.IsFalse(RdcSshIsValidTargetHost('srv 1'));
  Assert.IsFalse(RdcSshIsValidTargetHost('fe80::1%eth0'));
end;

procedure TSshJumpTests.ProbeReportsUnreachableHost;
var
  lConfig: TRdcTailnetConfig;
  lInfo: TRdcSshHostKeyInfo;
begin
  // Only localhost: port 1 has no SSH server, so the bridge must answer "error" (never a key status).
  Assert.IsTrue(TRdcTsBridge.HasSshJump, TRdcTsBridge.LoadError);
  lConfig := Default(TRdcTailnetConfig);
  lConfig.SshHost := '127.0.0.1';
  lConfig.SshPort := 1;
  lConfig.SshUser := 'probe';
  lInfo := TRdcSshHostKeyInfo.FromJson(TRdcTsBridge.SshProbeHostKey(lConfig));
  Assert.AreEqual(Ord(shkError), Ord(lInfo.Status));
  Assert.IsNotEmpty(lInfo.Error);
end;

initialization
  TDUnitX.RegisterTestFixture(TSshJumpTests);

end.
