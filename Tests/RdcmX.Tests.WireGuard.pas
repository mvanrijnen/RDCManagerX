unit RdcmX.Tests.WireGuard;

{
  WireGuard route (issue #8): parsing a wg-quick .conf, validation of keys, endpoints and address ranges, the vault
  targets and the ssh options for a route's forward. The tunnel itself is tested in Go (Bridge\tsbridge\wg_test.go).
}

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Credentials, RdcmX.Model, RdcmX.Terminal.Commands, RdcmX.WireGuard;

type
  [TestFixture]
  TWireGuardTests = class
  private
    function SampleKey(AFill: Char): string;
    function SampleConf: string;
  public
    [Test]
    procedure ParsesWgQuickConf;
    [Test]
    procedure ConfNeedsPeerKeysAndEndpoint;
    [Test]
    procedure ValidatesKeys;
    [Test]
    procedure ValidatesEndpoints;
    [Test]
    procedure ValidatesCidrs;
    [Test]
    procedure CheckDefRefusesBadValues;
    [Test]
    procedure VaultTargetsBoundToServer;
    [Test]
    procedure SshThroughForwardKeepsRealHostKey;
  end;

implementation

function TWireGuardTests.SampleKey(AFill: Char): string;
begin
  // 32 bytes of base64 = 43 characters + '='; built from pieces so it never looks like a real key.
  Result := StringOfChar(AFill, 42) + 'A' + '=';
end;

function TWireGuardTests.SampleConf: string;
begin
  Result :=
    '# example' + #13#10 +
    '[Interface]' + #13#10 +
    'PrivateKey = ' + SampleKey('a') + #13#10 +
    'Address = 10.8.0.2/32' + #13#10 +
    'DNS = 10.8.0.1, example.lan' + #13#10 +
    'MTU = 1380' + #13#10 +
    #13#10 +
    '[Peer]' + #13#10 +
    'PublicKey = ' + SampleKey('b') + #13#10 +
    'PresharedKey = ' + SampleKey('c') + #13#10 +
    'Endpoint = vpn.example.com:51820' + #13#10 +
    'AllowedIPs = 10.8.0.0/24, 192.168.10.0/24' + #13#10 +
    'PersistentKeepalive = 30' + #13#10 +
    #13#10 +
    '[Peer]' + #13#10 +
    'PublicKey = ' + SampleKey('d') + #13#10 +
    'Endpoint = other.example.com:51820' + #13#10;
end;

procedure TWireGuardTests.ParsesWgQuickConf;
var
  lConf: TRdcWgConf;
  lError: string;
begin
  Assert.IsTrue(RdcWgParseConf(SampleConf, lConf, lError), lError);
  Assert.AreEqual(SampleKey('a'), lConf.PrivateKey);
  Assert.AreEqual(SampleKey('b'), lConf.PublicKey, 'first peer only');
  Assert.AreEqual(SampleKey('c'), lConf.PresharedKey);
  Assert.AreEqual('vpn.example.com:51820', lConf.Endpoint);
  Assert.AreEqual('10.8.0.2/32', lConf.Addresses);
  Assert.AreEqual('10.8.0.0/24, 192.168.10.0/24', lConf.AllowedIPs);
  Assert.AreEqual('10.8.0.1', lConf.Dns, 'search domains are dropped');
  Assert.AreEqual(1380, lConf.Mtu);
  Assert.AreEqual(30, lConf.KeepAlive);
  lConf.Wipe;
end;

procedure TWireGuardTests.ConfNeedsPeerKeysAndEndpoint;
var
  lConf: TRdcWgConf;
  lError: string;
begin
  Assert.IsFalse(RdcWgParseConf('[Interface]' + #10 + 'PrivateKey = ' + SampleKey('a'), lConf, lError), 'no peer');
  Assert.IsFalse(RdcWgParseConf(SampleConf.Replace('PrivateKey = ' + SampleKey('a'), 'PrivateKey = short'), lConf, lError), 'bad private key');
  Assert.IsFalse(RdcWgParseConf(SampleConf.Replace('Endpoint = vpn.example.com:51820', ''), lConf, lError), 'no endpoint');
  Assert.AreEqual('', lConf.PrivateKey, 'wiped on failure');
end;

procedure TWireGuardTests.ValidatesKeys;
begin
  Assert.IsTrue(RdcWgIsValidKey(SampleKey('a')));
  Assert.IsFalse(RdcWgIsValidKey(''));
  Assert.IsFalse(RdcWgIsValidKey(StringOfChar('a', 44)), 'not 32 bytes');
  Assert.IsFalse(RdcWgIsValidKey(StringOfChar('a', 42) + '-A='), 'url-safe alphabet');
end;

procedure TWireGuardTests.ValidatesEndpoints;
begin
  Assert.IsTrue(RdcWgIsValidEndpoint('vpn.example.com:51820'));
  Assert.IsTrue(RdcWgIsValidEndpoint('203.0.113.5:51820'));
  Assert.IsTrue(RdcWgIsValidEndpoint('[2001:db8::1]:51820'));
  Assert.IsFalse(RdcWgIsValidEndpoint('vpn.example.com'), 'port required');
  Assert.IsFalse(RdcWgIsValidEndpoint('vpn.example.com:0'));
  Assert.IsFalse(RdcWgIsValidEndpoint('vpn.example.com:70000'));
  Assert.IsFalse(RdcWgIsValidEndpoint('-oProxy:51820'), 'never an option');
  Assert.IsFalse(RdcWgIsValidEndpoint('vpn example:51820'));
end;

procedure TWireGuardTests.ValidatesCidrs;
begin
  Assert.IsTrue(RdcWgIsValidCidr('10.8.0.0/24', True));
  Assert.IsTrue(RdcWgIsValidCidr('0.0.0.0/0', True));
  Assert.IsTrue(RdcWgIsValidCidr('10.8.0.1', False));
  Assert.IsTrue(RdcWgIsValidCidr('fd00::/64', True));
  Assert.IsFalse(RdcWgIsValidCidr('10.8.0.1', True), 'prefix required');
  Assert.IsFalse(RdcWgIsValidCidr('10.8.0.0/33', True));
  Assert.IsFalse(RdcWgIsValidCidr('10.8.0.256', False));
  Assert.IsFalse(RdcWgIsValidCidr('example.lan', False));
end;

procedure TWireGuardTests.CheckDefRefusesBadValues;
var
  lDef: TRdcWireGuardDef;
  lError: string;
begin
  lDef := TRdcWireGuardDef.Create;
  try
    lDef.Id := '{11111111-2222-3333-4444-555555555555}';
    lDef.Name := 'Test';
    lDef.Endpoint := 'vpn.example.com:51820';
    lDef.ServerPublicKey := SampleKey('b');
    lDef.Addresses := '10.8.0.2/32';
    lDef.AllowedIPs := '10.8.0.0/24';
    Assert.IsTrue(RdcWgCheckDef(lDef, lError), lError);
    lDef.AllowedIPs := '10.8.0.1';
    Assert.IsFalse(RdcWgCheckDef(lDef, lError), 'AllowedIPs need a prefix');
    lDef.AllowedIPs := '10.8.0.0/24';
    lDef.Dns := 'example.lan';
    Assert.IsFalse(RdcWgCheckDef(lDef, lError), 'DNS by address only');
    lDef.Dns := '';
    lDef.Mtu := 100;
    Assert.IsFalse(RdcWgCheckDef(lDef, lError));
    lDef.Mtu := 0;
    lDef.Addresses := '';
    Assert.IsFalse(RdcWgCheckDef(lDef, lError), 'own address required');
  finally
    lDef.Free;
  end;
end;

procedure TWireGuardTests.VaultTargetsBoundToServer;
var
  lTarget: string;
begin
  lTarget := TRdcPasswordVault.WireGuardKeyTarget('{AA}', 'vpn.example.com:51820', SampleKey('b'));
  Assert.StartsWith(TRdcPasswordVault.WireGuardTargetPrefix('{AA}'), lTarget);
  Assert.EndsWith(':privatekey', lTarget);
  Assert.AreNotEqual(lTarget, TRdcPasswordVault.WireGuardKeyTarget('{AA}', 'evil.example.com:51820', SampleKey('b')), 'other endpoint');
  Assert.AreNotEqual(lTarget, TRdcPasswordVault.WireGuardKeyTarget('{AA}', 'vpn.example.com:51820', SampleKey('d')), 'other server key');
  Assert.AreEqual(lTarget, TRdcPasswordVault.WireGuardKeyTarget('{aa}', 'VPN.example.com:51820', SampleKey('b')), 'case of id and host');
  Assert.AreNotEqual(lTarget, TRdcPasswordVault.WireGuardPskTarget('{AA}', 'vpn.example.com:51820', SampleKey('b')));
  Assert.AreNotEqual(TRdcPasswordVault.WireGuardHostKey(SampleKey('b'), '10.8.0.5'), TRdcPasswordVault.WireGuardHostKey(SampleKey('d'), '10.8.0.5'));
end;

procedure TWireGuardTests.SshThroughForwardKeepsRealHostKey;
var
  lCommandLine: string;
  lError: string;
  lOptions: TRdcSshOptions;
begin
  Assert.AreEqual('srv01.example.lan', RdcSshHostKeyAlias('SRV01.example.lan', 22));
  Assert.AreEqual('[srv01.example.lan]:2222', RdcSshHostKeyAlias('srv01.example.lan', 2222));
  Assert.IsTrue(RdcSshIsValidHostKeyAlias('[srv01]:2222'));
  Assert.IsFalse(RdcSshIsValidHostKeyAlias('-oProxyCommand=x'));
  Assert.IsFalse(RdcSshIsValidHostKeyAlias('[srv01]:0'));

  lOptions := Default(TRdcSshOptions);
  lOptions.Host := '127.0.0.2';
  lOptions.Port := 50123;
  lOptions.UserName := 'admin';
  lOptions.HostKeyAlias := RdcSshHostKeyAlias('srv01.example.lan', 22);
  Assert.IsTrue(RdcSshCommandLine('C:\Windows\System32\OpenSSH\ssh.exe', lOptions, lCommandLine, lError), lError);
  Assert.Contains(lCommandLine, '-o HostKeyAlias=srv01.example.lan');
  Assert.Contains(lCommandLine, '-o CheckHostIP=no');
  Assert.DoesNotContain(lCommandLine, 'StrictHostKeyChecking', 'never loosened');
  Assert.DoesNotContain(lCommandLine, 'ClearAllForwardings', 'only when asked');
  lOptions.NoForwardings := True;
  Assert.IsTrue(RdcSshCommandLine('C:\Windows\System32\OpenSSH\ssh.exe', lOptions, lCommandLine, lError), lError);
  Assert.Contains(lCommandLine, '-o ClearAllForwardings=yes');
  Assert.IsTrue(Pos('ClearAllForwardings', lCommandLine) < Pos(' -- ', lCommandLine), 'an option, before the destination');
  Assert.Contains(lCommandLine, '127.0.0.2');

  lOptions.HostKeyAlias := '-oProxyCommand=calc';
  Assert.IsFalse(RdcSshCommandLine('C:\Windows\System32\OpenSSH\ssh.exe', lOptions, lCommandLine, lError));
end;

end.
