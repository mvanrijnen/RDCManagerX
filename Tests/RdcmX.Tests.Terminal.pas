unit RdcmX.Tests.Terminal;

{
  Tests for the local shells: the protocol section (default RDP, does not inherit, never in the .rdg, kept in the
  sidecar) and the pseudo console (runs cmd.exe and reads its output).
}

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  RdcmX.Model;

type
  [TestFixture]
  TTerminalTests = class
  private
    FOutput: TBytes;
    FExitCode: Cardinal;
    FExited: Boolean;
    procedure PtyOutput(aSender: TObject; const aData: TBytes);
    procedure PtyExit(aSender: TObject; aExitCode: Cardinal);
  public
    [Test]
    procedure ProtocolDefaultsToRdp;
    [Test]
    procedure ProtocolDoesNotInherit;
    [Test]
    procedure ProtocolOnlyInSidecar;
    [Test]
    procedure PseudoConsoleRunsCmd;
    [Test]
    procedure PseudoConsoleTakesInput;
    [Test]
    procedure SshCommandLine;
    [Test]
    procedure SshRejectsUnsafeValues;
    [Test]
    procedure SshSettingsInherit;
    [Test]
    procedure ShellStartCommandLine;
    [Test]
    procedure ShellStartFolderAndApproval;
    [Test]
    procedure ShellStartCommandRuns;
    [Test]
    procedure CloseWithExitQueued;
  end;

implementation

uses
  System.Classes, System.DateUtils, System.IOUtils, System.NetEncoding,
  RdcmX.ConPty, RdcmX.Storage.Rdg, RdcmX.Storage.Sidecar, RdcmX.Terminal.Commands;

procedure TTerminalTests.ProtocolDefaultsToRdp;
var
  lFile: TRdcFile;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('srv01')));
    Assert.IsTrue(lServer.Settings.Protocol.Inherit);
    Assert.AreEqual(cRdcProtocolRdp, lServer.Settings.Protocol.Protocol);
    Assert.IsFalse(lServer.Settings.Protocol.IsShell);
    Assert.AreEqual(cRdcShellPowerShell, lServer.Settings.Protocol.Shell);
    Assert.IsFalse(TRdcxProtocolSettings.InRdg);
    Assert.AreEqual('rdcmxProtocol', TRdcxProtocolSettings.XmlName);
  finally
    lFile.Free;
  end;
end;

procedure TTerminalTests.ProtocolDoesNotInherit;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Shells')));
    lGroup.Settings.Protocol.Protocol := cRdcProtocolShell;
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    // A server reads its own section only: the group's value does not make it a shell.
    Assert.IsFalse(lServer.Settings.Protocol.IsShell);
    lServer.Settings.Protocol.Protocol := cRdcProtocolShell;
    lServer.Settings.Protocol.Shell := cRdcShellCmd;
    Assert.IsTrue(lServer.Settings.Protocol.IsShell);
    Assert.AreEqual(cRdcShellCmd, lServer.Settings.Protocol.Shell);
  finally
    lFile.Free;
  end;
end;

procedure TTerminalTests.ProtocolOnlyInSidecar;
var
  lFile: TRdcFile;
  lReloaded: TRdcFile;
  lRdg: string;
  lServer: TRdcServer;
  lSidecar: string;
begin
  lFile := TRdcFile.Create('Test');
  try
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('PowerShell')));
    lServer.Settings.Protocol.Protocol := cRdcProtocolShell;
    lServer.Settings.Protocol.Shell := cRdcShellPwsh;
    lFile.Add(TRdcServer.Create('srv01'));
    lRdg := TEncoding.UTF8.GetString(TRdcRdgFormat.Write(lFile));
    Assert.DoesNotContain(lRdg, 'rdcmxProtocol');
    Assert.DoesNotContain(lRdg, 'pwsh');
    lSidecar := TRdcSidecar.Build(lFile);
    Assert.Contains(lSidecar, '"rdcmxProtocol"');
    Assert.Contains(lSidecar, '"pwsh"');

    lReloaded := TRdcRdgFormat.Read(TRdcRdgFormat.Write(lFile));
    try
      TRdcSidecar.Apply(lReloaded, lSidecar);
      Assert.AreEqual(0, lReloaded.Warnings.Count, 'no sidecar warnings');
      lServer := TRdcServer(lReloaded.FindByPath('Test\PowerShell'));
      Assert.IsNotNull(lServer);
      Assert.IsTrue(lServer.Settings.Protocol.IsShell);
      Assert.AreEqual(cRdcShellPwsh, lServer.Settings.Protocol.Shell);
      lServer := TRdcServer(lReloaded.FindByPath('Test\srv01'));
      Assert.IsNotNull(lServer);
      Assert.IsFalse(lServer.Settings.Protocol.IsShell);
    finally
      lReloaded.Free;
    end;
  finally
    lFile.Free;
  end;
end;

procedure TTerminalTests.PtyOutput(aSender: TObject; const aData: TBytes);
begin
  FOutput := FOutput + aData;
end;

procedure TTerminalTests.PtyExit(aSender: TObject; aExitCode: Cardinal);
begin
  FExitCode := aExitCode;
  FExited := True;
end;

procedure TTerminalTests.PseudoConsoleRunsCmd;
var
  lCmd: string;
  lError: string;
  lPty: TRdcPseudoConsole;
  lUntil: TDateTime;
begin
  if not RdcConPtyAvailable then
  begin
    Assert.Pass('ConPTY not available on this Windows version');
    Exit;
  end;
  FOutput := nil;
  FExited := False;
  lCmd := TPath.Combine(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32'), 'cmd.exe');
  lPty := TRdcPseudoConsole.Create;
  try
    lPty.OnOutput := PtyOutput;
    lPty.OnExit := PtyExit;
    Assert.IsTrue(lPty.Start(lCmd, '"' + lCmd + '" /c echo rdcmx-conpty-test& exit 3', TPath.GetTempPath, 80, 25, lError), lError);
    // The events are queued to the main thread: pump them here.
    lUntil := IncSecond(Now, 15);
    while not FExited and (Now < lUntil) do
      CheckSynchronize(50);
    Assert.IsTrue(FExited, 'cmd.exe did not end');
    Assert.AreEqual(Cardinal(3), FExitCode);
    Assert.Contains(TEncoding.UTF8.GetString(FOutput), 'rdcmx-conpty-test');
    Assert.IsFalse(lPty.Running);
  finally
    lPty.Free;
  end;
end;

procedure TTerminalTests.PseudoConsoleTakesInput;
var
  lCmd: string;
  lError: string;
  lPty: TRdcPseudoConsole;
  lUntil: TDateTime;
begin
  if not RdcConPtyAvailable then
  begin
    Assert.Pass('ConPTY not available on this Windows version');
    Exit;
  end;
  FOutput := nil;
  FExited := False;
  lCmd := TPath.Combine(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32'), 'cmd.exe');
  lPty := TRdcPseudoConsole.Create;
  try
    lPty.OnOutput := PtyOutput;
    lPty.OnExit := PtyExit;
    // An interactive shell must keep running until it gets input (not read end-of-file from an empty stdin).
    Assert.IsTrue(lPty.Start(lCmd, '"' + lCmd + '" /k prompt rdcmx$G', TPath.GetTempPath, 80, 25, lError), lError);
    lUntil := IncSecond(Now, 2);
    while not FExited and (Now < lUntil) do
      CheckSynchronize(50);
    Assert.IsFalse(FExited, 'the shell ended without input');
    lPty.Write('exit 7'#13);
    lUntil := IncSecond(Now, 15);
    while not FExited and (Now < lUntil) do
      CheckSynchronize(50);
    Assert.IsTrue(FExited, 'the shell did not take the typed exit');
    Assert.AreEqual(Cardinal(7), FExitCode);
    Assert.Contains(TEncoding.UTF8.GetString(FOutput), 'rdcmx>');
  finally
    lPty.Free;
  end;
end;

function SshOptions(const aHost: string; aPort: Integer; const aUser, aIdentity, aJump: string): TRdcSshOptions;
begin
  Result.Host := aHost;
  Result.Port := aPort;
  Result.UserName := aUser;
  Result.IdentityFile := aIdentity;
  Result.JumpHost := aJump;
end;

procedure TTerminalTests.SshCommandLine;
var
  lError: string;
  lLine: string;
begin
  Assert.IsTrue(RdcSshCommandLine('C:\ssh.exe', SshOptions('srv01.example.com', 22, '', '', ''), lLine, lError), lError);
  Assert.AreEqual('"C:\ssh.exe" -p 22 -- srv01.example.com', lLine);
  Assert.IsTrue(RdcSshCommandLine('C:\ssh.exe', SshOptions(' 10.0.0.5 ', 2222, 'CONTOSO\admin', 'C:\Keys\my key', 'jump@bastion.example.com:2200'), lLine, lError), lError);
  Assert.AreEqual('"C:\ssh.exe" -p 2222 -l CONTOSO\admin -i "C:\Keys\my key" -J jump@bastion.example.com:2200 -- 10.0.0.5', lLine);
  Assert.IsTrue(RdcSshCommandLine('C:\ssh.exe', SshOptions('[fe80::1]', 22, 'root', '', ''), lLine, lError), lError);
  Assert.IsTrue(RdcSshIsValidIdentityPath('~\.ssh\id_ed25519'));
  Assert.AreEqual(TPath.Combine(GetEnvironmentVariable('USERPROFILE'), '.ssh\id_ed25519'), RdcSshExpandPath('~\.ssh\id_ed25519'));
end;

procedure TTerminalTests.SshRejectsUnsafeValues;
var
  lError: string;
  lLine: string;
begin
  // A shared file must not be able to pass ssh options or reach out over SMB.
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('-oProxyCommand=calc', 22, '', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01 -oProxyCommand=calc', 22, '', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '-oProxyCommand=calc', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, 'a b', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, 'user"x', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 0, '', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 70000, '', '', ''), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '\\evil\share\key', ''), lLine, lError), 'UNC path');
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '//evil/share/key', ''), lLine, lError), 'UNC path with slashes');
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', 'key\id_rsa', ''), lLine, lError), 'relative path');
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', 'C:\key" -oProxyCommand=calc', ''), lLine, lError), 'quote');
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '%TEMP%\key', ''), lLine, lError), 'environment variable');
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '', '-oProxyCommand=calc'), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '', 'bastion:99999'), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('srv01', 22, '', '', 'a b@bastion'), lLine, lError));
  Assert.IsFalse(RdcSshCommandLine('ssh.exe', SshOptions('', 22, '', '', ''), lLine, lError));
end;

procedure TTerminalTests.SshSettingsInherit;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Linux')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('web01')));
    Assert.AreEqual(22, lServer.EffectiveSsh.Port);
    Assert.AreEqual('', lServer.EffectiveSsh.UserName);
    lGroup.Settings.Ssh.Inherit := False;
    lGroup.Settings.Ssh.Values['userName'] := 'deploy';
    lGroup.Settings.Ssh.Values['port'] := '2222';
    Assert.AreEqual('deploy', lServer.EffectiveSsh.UserName, 'from the group');
    Assert.AreEqual(2222, lServer.EffectiveSsh.Port);
    Assert.IsFalse(TRdcxSshSettings.InRdg);
    Assert.AreEqual('rdcmxSsh', TRdcxSshSettings.XmlName);
  finally
    lFile.Free;
  end;
end;

procedure TTerminalTests.ShellStartCommandLine;
var
  lEncoded: string;
  lLine: string;
begin
  Assert.AreEqual('"C:\cmd.exe"', RdcShellCommandLine(cRdcShellCmd, 'C:\cmd.exe', ''));
  Assert.AreEqual('"C:\cmd.exe" /s /k "dir "C:\A B""', RdcShellCommandLine(cRdcShellCmd, 'C:\cmd.exe', 'dir "C:\A B"'));
  Assert.AreEqual('"C:\pwsh.exe" -NoLogo', RdcShellCommandLine(cRdcShellPwsh, 'C:\pwsh.exe', ''));
  lLine := RdcShellCommandLine(cRdcShellPwsh, 'C:\pwsh.exe', 'claude --continue; echo "done"');
  Assert.StartsWith('"C:\pwsh.exe" -NoLogo -NoExit -EncodedCommand ', lLine);
  lEncoded := Copy(lLine, Length('"C:\pwsh.exe" -NoLogo -NoExit -EncodedCommand ') + 1, MaxInt);
  Assert.DoesNotContain(lEncoded, ' ');
  Assert.AreEqual('claude --continue; echo "done"', TEncoding.Unicode.GetString(TNetEncoding.Base64String.DecodeStringToBytes(lEncoded)));
  Assert.IsTrue(RdcShellIsValidCommand('claude'));
  Assert.IsFalse(RdcShellIsValidCommand('claude'#13#10'del *'));
end;

procedure TTerminalTests.ShellStartFolderAndApproval;
begin
  Assert.IsTrue(RdcShellIsValidFolder('C:\Projects'));
  Assert.IsTrue(RdcShellIsValidFolder('W:\RDCManagerX'));
  Assert.IsTrue(RdcShellIsValidFolder('~\Documents'));
  Assert.IsTrue(RdcShellIsValidFolder('%USERPROFILE%\Documents'));
  Assert.AreEqual(TPath.Combine(GetEnvironmentVariable('USERPROFILE'), 'Documents'), RdcShellExpandFolder('~\Documents'));
  Assert.IsFalse(RdcShellIsValidFolder('\\server\share'), 'UNC path');
  Assert.IsFalse(RdcShellIsValidFolder('//server/share'), 'UNC path with slashes');
  Assert.IsFalse(RdcShellIsValidFolder('Projects'), 'relative path');
  Assert.IsFalse(RdcShellIsValidFolder('C:\A"B'), 'quote');
  // The key covers shell, command and folder: another folder or command needs a new approval.
  Assert.AreEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\A'), RdcShellApprovalKey('PWSH', ' claude ', 'C:\A'));
  Assert.AreNotEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\A'), RdcShellApprovalKey('pwsh', 'claude', 'C:\B'));
  Assert.AreNotEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\A'), RdcShellApprovalKey('cmd', 'claude', 'C:\A'));
  Assert.AreNotEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\A'), RdcShellApprovalKey('pwsh', 'claude --x', 'C:\A'));
end;

procedure TTerminalTests.ShellStartCommandRuns;
var
  lError: string;
  lLaunch: TRdcTerminalLaunch;
  lPty: TRdcPseudoConsole;
  lUntil: TDateTime;
begin
  if not RdcConPtyAvailable then
  begin
    Assert.Pass('ConPTY not available on this Windows version');
    Exit;
  end;
  // Start folder and an encoded command with quotes: PowerShell prints the folder, then exits with our code.
  Assert.IsTrue(RdcShellLaunch(cRdcShellPowerShell, 'Write-Output "pwd=$((Get-Location).Path)"; exit 4', '%SystemRoot%', lLaunch, lError), lError);
  Assert.AreEqual(GetEnvironmentVariable('SystemRoot'), lLaunch.Directory);
  FOutput := nil;
  FExited := False;
  lPty := TRdcPseudoConsole.Create;
  try
    lPty.OnOutput := PtyOutput;
    lPty.OnExit := PtyExit;
    Assert.IsTrue(lPty.Start(lLaunch.Application, lLaunch.CommandLine, lLaunch.Directory, 200, 25, lError), lError);
    lUntil := IncSecond(Now, 30);
    while not FExited and (Now < lUntil) do
      CheckSynchronize(50);
    Assert.IsTrue(FExited, 'PowerShell did not end');
    Assert.AreEqual(Cardinal(4), FExitCode);
    Assert.Contains(TEncoding.UTF8.GetString(FOutput), 'pwd=' + GetEnvironmentVariable('SystemRoot'), True);
  finally
    lPty.Free;
  end;
  Assert.IsFalse(RdcShellLaunch(cRdcShellCmd, '', 'C:\does-not-exist-rdcmx', lLaunch, lError));
  Assert.IsFalse(RdcShellLaunch(cRdcShellCmd, 'a'#10'b', '', lLaunch, lError));
end;

procedure TTerminalTests.CloseWithExitQueued;
var
  lError: string;
  lPty: TRdcPseudoConsole;
begin
  if not RdcConPtyAvailable then
  begin
    Assert.Pass('ConPTY not available on this Windows version');
    Exit;
  end;
  // Regression (closing the app with an open tab): the program ended and its exit call is queued; Close processes
  // queued calls while it waits for the threads. That call must not close a second time (EThread "handle invalid").
  FExited := False;
  lPty := TRdcPseudoConsole.Create;
  try
    lPty.OnOutput := PtyOutput;
    lPty.OnExit := PtyExit;
    Assert.IsTrue(lPty.Start(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32\cmd.exe'), 'cmd.exe /c exit 3', GetEnvironmentVariable('SystemRoot'), 80, 25, lError), lError);
    Sleep(2000); // no CheckSynchronize: the waiter queues DeliverExit, nothing runs it
    lPty.Close;
    Assert.IsFalse(FExited, 'no events after Close');
    lPty.Close;
  finally
    lPty.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTerminalTests);

end.
