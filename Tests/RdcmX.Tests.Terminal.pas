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
    procedure PtyOutput(ASender: TObject; const AData: TBytes);
    procedure PtyExit(ASender: TObject; AExitCode: Cardinal);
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
    procedure SshExitCodes;
    [Test]
    procedure SshFailureHints;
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
    [Test]
    procedure PinnedDllNextToExe;
    [Test]
    procedure PsRemotingSettings;
    [Test]
    procedure PsRemotingScript;
    [Test]
    procedure PsRemotingRejectsUnsafeValues;
    [Test]
    procedure PuttySessionConversion;
    [Test]
    procedure PuttyCreateServer;
    [Test]
    procedure AdminShellArgumentRoundTrip;
    [Test]
    procedure AdminShellApproval;
    [Test]
    procedure CloseEndsRunningProgramAtOnce;
    [Test]
    procedure DuplicateServerCopiesSettings;
    [Test]
    procedure WindowsTerminalArguments;
  end;

implementation

uses
  Winapi.Windows,
  System.Classes, System.DateUtils, System.Hash, System.IOUtils, System.NetEncoding, System.StrUtils,
  mvr.Win.PinnedDll,
  RdcmX.AdminShell, RdcmX.ConPty, RdcmX.PuttyImport, RdcmX.Storage.Rdg, RdcmX.Storage.Sidecar, RdcmX.Terminal.Commands;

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

procedure TTerminalTests.PtyOutput(ASender: TObject; const AData: TBytes);
begin
  FOutput := FOutput + AData;
end;

procedure TTerminalTests.PtyExit(ASender: TObject; AExitCode: Cardinal);
begin
  FExitCode := AExitCode;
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

procedure TTerminalTests.CloseEndsRunningProgramAtOnce;
var
  lCmd: string;
  lError: string;
  lPty: TRdcPseudoConsole;
  lStart: UInt64;
begin
  if not RdcConPtyAvailable then
  begin
    Assert.Pass('ConPTY not available on this Windows version');
    Exit;
  end;
  lCmd := TPath.Combine(TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32'), 'cmd.exe');
  lPty := TRdcPseudoConsole.Create;
  try
    // A program that keeps running (about 30 s) when the tab is closed.
    Assert.IsTrue(lPty.Start(lCmd, '"' + lCmd + '" /c ping -n 30 127.0.0.1', TPath.GetTempPath, 80, 25, lError), lError);
    Sleep(500);
    Assert.IsTrue(lPty.Running);
    lStart := GetTickCount64;
    lPty.Close;
    Assert.IsTrue(GetTickCount64 - lStart < 1500, Format('Close took %d ms', [GetTickCount64 - lStart]));
    Assert.IsFalse(lPty.Running);
  finally
    lPty.Free;
  end;
end;

procedure TTerminalTests.DuplicateServerCopiesSettings;
var
  lCopy: TRdcServer;
  lFile: TRdcFile;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lServer := TRdcServer(lFile.Add(TRdcServer.Create('web01')));
    lServer.DisplayName := 'Web';
    lServer.Comment := 'note';
    lServer.Settings.Protocol.Protocol := cRdcProtocolSsh;
    lServer.Settings.Ssh.Inherit := False;
    lServer.Settings.Ssh.Values['userName'] := 'deploy';
    lServer.Settings.AdItem.Inherit := False;
    lServer.Settings.AdItem.Values['dn'] := 'CN=web01,OU=Servers,DC=contoso,DC=com';
    lCopy := lServer.Duplicate;
    try
      Assert.AreEqual('web01', lCopy.Name);
      Assert.AreEqual('Web', lCopy.DisplayName);
      Assert.AreEqual('note', lCopy.Comment);
      Assert.IsTrue(lCopy.Settings.Protocol.IsSsh);
      Assert.AreEqual('deploy', lCopy.Settings.Ssh.Values['userName']);
      Assert.IsTrue(lCopy.Settings.AdItem.Inherit, 'never linked to the AD object of the original');
      Assert.IsNull(lCopy.Parent, 'not in a group yet');
      // Independent: changing the copy leaves the original alone.
      lCopy.Name := 'web02';
      lCopy.Settings.Ssh.Values['userName'] := 'other';
      Assert.AreEqual('web01', lServer.Name);
      Assert.AreEqual('deploy', lServer.Settings.Ssh.Values['userName']);
    finally
      lCopy.Free;
    end;
  finally
    lFile.Free;
  end;
end;

function SshOptions(const AHost: string; APort: Integer; const AUser, AIdentity, AJump: string): TRdcSshOptions;
begin
  Result.Host := AHost;
  Result.Port := APort;
  Result.UserName := AUser;
  Result.IdentityFile := AIdentity;
  Result.JumpHost := AJump;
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

procedure TTerminalTests.SshFailureHints;
var
  lCommandLine: string;
  lError: string;
  lOptions: TRdcSshOptions;
  lPipe: string;
begin
  Assert.AreEqual('', RdcSshFailureHint('Welcome' + #13#10 + 'logout'));
  Assert.Contains(RdcSshFailureHint('admin@host: Permission denied (publickey).'), 'ssh-add');
  // A key file readable by others also ends in "Permission denied": the permission hint wins.
  Assert.Contains(RdcSshFailureHint('WARNING: UNPROTECTED PRIVATE KEY FILE!' + #13#10 + 'admin@host: Permission denied (publickey).'), 'icacls');
  Assert.Contains(RdcSshFailureHint('Load key "C:\k\id": invalid format' + #13#10 + 'admin@host: Permission denied (publickey).'), 'PuTTYgen');
  // A PuTTY key is refused up front, with the way out.
  lOptions := Default(TRdcSshOptions);
  lOptions.Host := 'srv01';
  lOptions.Port := 22;
  lOptions.IdentityFile := 'C:\Keys\admin.ppk';
  Assert.IsFalse(RdcSshCommandLine('C:\ssh.exe', lOptions, lCommandLine, lError));
  Assert.Contains(lError, 'PuTTYgen');
  Assert.Contains(lError, 'Pageant');
  // With agent Pageant (#54) the .ppk stays: the key comes from Pageant, the file is never passed to ssh.exe.
  lOptions.Agent := cRdcSshAgentPageant;
  lOptions.AgentPipe := '//./pipe/pageant.jan.' + DupeString('0f', 32);
  Assert.IsTrue(RdcSshCommandLine('C:\ssh.exe', lOptions, lCommandLine, lError), lError);
  Assert.Contains(lCommandLine, ' -o IdentityAgent=//./pipe/pageant.jan.');
  Assert.DoesNotContain(lCommandLine, 'admin.ppk');
  // Pageant not found: the bridge's message, no connection.
  lOptions.AgentPipe := '';
  lOptions.AgentError := 'Pageant is niet gevonden';
  Assert.IsFalse(RdcSshCommandLine('C:\ssh.exe', lOptions, lCommandLine, lError));
  Assert.Contains(lError, 'niet gevonden');
  // A pipe that is not Pageant's form is refused (it goes onto the command line).
  lOptions.AgentError := '';
  for lPipe in ['//./pipe/openssh-ssh-agent', '//./pipe/pageant.jan.xyz', '//./pipe/pageant.a b.' + DupeString('0f', 32), '//./pipe/pageant.a"x.' + DupeString('0f', 32), '\\.\pipe\pageant.jan.' + DupeString('0f', 32)] do
  begin
    lOptions.AgentPipe := lPipe;
    Assert.IsFalse(RdcSshCommandLine('C:\ssh.exe', lOptions, lCommandLine, lError), lPipe);
  end;
  // Agent none: ssh uses no agent at all.
  lOptions.Agent := cRdcSshAgentNone;
  lOptions.IdentityFile := 'C:\Keys\admin';
  Assert.IsTrue(RdcSshCommandLine('C:\ssh.exe', lOptions, lCommandLine, lError), lError);
  Assert.Contains(lCommandLine, ' -o IdentityAgent=none');
end;

procedure TTerminalTests.SshExitCodes;
var
  lError: string;
  lLaunch: TRdcTerminalLaunch;
begin
  // ssh passes on the remote shell's status (130 after Ctrl+C on the last command, then exit): a normal end.
  // Only 255 is an ssh error (connection, authentication, host key), which keeps the tab open.
  Assert.IsTrue(RdcTerminalExitIsNormal(terSshStatus, 0));
  Assert.IsTrue(RdcTerminalExitIsNormal(terSshStatus, 1));
  Assert.IsTrue(RdcTerminalExitIsNormal(terSshStatus, 130));
  Assert.IsFalse(RdcTerminalExitIsNormal(terSshStatus, 255));
  Assert.IsTrue(RdcTerminalExitIsNormal(terZeroOnly, 0));
  Assert.IsFalse(RdcTerminalExitIsNormal(terZeroOnly, 1));
  Assert.IsFalse(RdcTerminalExitIsNormal(terZeroOnly, 130));
  RdcSshLaunch(SshOptions('srv01.example.com', 22, '', '', ''), lLaunch, lError);
  Assert.AreEqual(Ord(terSshStatus), Ord(lLaunch.ExitRule), 'SSH launch');
  Assert.AreEqual(Ord(terZeroOnly), Ord(Default(TRdcTerminalLaunch).ExitRule), 'other launches keep code 0 only');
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

procedure TTerminalTests.PinnedDllNextToExe;
var
  lBytes: TBytes;
  lError: string;
  lFolder: string;
  lHash: string;
  lPath: string;
  lSource: string;
  lSpec: TPinnedDllSpec;
begin
  // An installed copy (setup.exe/MSI) next to the exe is used only when its hash matches; this test exe has no
  // embedded loader, so a tampered copy must give an error, never a load.
  lSource := ExtractFilePath(ParamStr(0));
  while (lSource <> '') and not TFile.Exists(TPath.Combine(lSource, 'Source\Terminal\WebView2Loader.dll')) do
    if ExtractFilePath(ExcludeTrailingPathDelimiter(lSource)) = lSource then
      lSource := ''
    else
      lSource := ExtractFilePath(ExcludeTrailingPathDelimiter(lSource));
  Assert.IsNotEmpty(lSource, 'Source\Terminal\WebView2Loader.dll not found');
  lBytes := TFile.ReadAllBytes(TPath.Combine(lSource, 'Source\Terminal\WebView2Loader.dll'));
  lHash := LowerCase(THashSHA2.GetHashStringFromFile(TPath.Combine(lSource, 'Source\Terminal\WebView2Loader.dll'), THashSHA2.TSHA2Version.SHA256));
  lFolder := TPath.Combine(ExtractFilePath(ParamStr(0)), 'PinnedDllTest');
  TDirectory.CreateDirectory(lFolder);
  lSpec := Default(TPinnedDllSpec);
  lSpec.Resource := 'WEBVIEW2LOADER';
  lSpec.BaseName := 'WebView2Loader';
  lSpec.Sha256 := lHash;
  lSpec.InstallFolder := lFolder;
  lSpec.AppName := 'RDCManagerX';
  TFile.WriteAllBytes(TPath.Combine(lFolder, 'WebView2Loader.dll'), lBytes + [0]);
  Assert.IsTrue(0 = TPinnedDll.Load(lSpec, lPath, lError), 'tampered copy loaded');
  Assert.Contains(lError, 'not embedded');
  TFile.WriteAllBytes(TPath.Combine(lFolder, 'WebView2Loader.dll'), lBytes);
  Assert.IsTrue(0 <> TPinnedDll.Load(lSpec, lPath, lError), lError);
  Assert.AreEqual(TPath.Combine(lFolder, 'WebView2Loader.dll'), lPath);
end;

procedure TTerminalTests.PsRemotingSettings;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('Windows')));
    lServer := TRdcServer(lGroup.Add(TRdcServer.Create('srv01')));
    // Defaults: HTTPS on 5986, current account, Windows PowerShell.
    Assert.IsTrue(lServer.EffectivePsRemoting.UseSsl);
    Assert.AreEqual(5986, lServer.EffectivePsRemoting.Port);
    Assert.AreEqual(cRdcPsAuthDefault, lServer.EffectivePsRemoting.Authentication);
    Assert.AreEqual('', lServer.EffectivePsRemoting.UserName);
    Assert.AreEqual(cRdcShellPowerShell, lServer.EffectivePsRemoting.Client);
    lGroup.Settings.PsRemoting.Inherit := False;
    lGroup.Settings.PsRemoting.Values['transport'] := cRdcPsTransportHttp;
    lGroup.Settings.PsRemoting.Values['remoteUser'] := 'CONTOSO\admin';
    Assert.IsFalse(lServer.EffectivePsRemoting.UseSsl, 'from the group');
    Assert.AreEqual(5985, lServer.EffectivePsRemoting.Port);
    Assert.AreEqual('CONTOSO\admin', lServer.EffectivePsRemoting.UserName);
    lGroup.Settings.PsRemoting.Values['remotePort'] := '15985';
    Assert.AreEqual(15985, lServer.EffectivePsRemoting.Port);
    Assert.IsFalse(TRdcxPsRemotingSettings.InRdg);
    Assert.AreEqual('rdcmxPsRemoting', TRdcxPsRemotingSettings.XmlName);
    lServer.Settings.Protocol.Protocol := cRdcProtocolPsRemoting;
    Assert.IsTrue(lServer.Settings.Protocol.IsPsRemoting);
    Assert.IsTrue(lServer.Settings.Protocol.IsTerminal);
  finally
    lFile.Free;
  end;
end;

function PsOptions(const AHost: string): TRdcPsRemotingOptions;
begin
  Result := Default(TRdcPsRemotingOptions);
  Result.Host := AHost;
  Result.UseSsl := True;
  Result.Port := 5986;
  Result.Authentication := cRdcPsAuthDefault;
  Result.Client := cRdcShellPowerShell;
end;

procedure TTerminalTests.PsRemotingScript;
var
  lError: string;
  lLaunch: TRdcTerminalLaunch;
  lOptions: TRdcPsRemotingOptions;
  lScript: string;
begin
  lOptions := PsOptions('srv01.contoso.com');
  Assert.IsTrue(RdcPsRemotingScript(lOptions, lScript, lError), lError);
  Assert.Contains(lScript, 'ComputerName = ''srv01.contoso.com''; Port = 5986; Authentication = ''Default''; UseSSL = $true');
  Assert.Contains(lScript, 'Enter-PSSession @p');
  Assert.DoesNotContain(lScript, 'Credential', 'no user: the current Windows account');
  lOptions.UseSsl := False;
  lOptions.Port := 5985;
  lOptions.Authentication := cRdcPsAuthKerberos;
  lOptions.UserName := 'CONTOSO\admin';
  lOptions.ConfigurationName := 'JEA.Maintenance';
  Assert.IsTrue(RdcPsRemotingScript(lOptions, lScript, lError), lError);
  Assert.DoesNotContain(lScript, 'UseSSL');
  Assert.Contains(lScript, 'Authentication = ''Kerberos''');
  Assert.Contains(lScript, '$p.ConfigurationName = ''JEA.Maintenance''');
  // The password is read in the tab as a SecureString, never passed in.
  Assert.Contains(lScript, 'PSCredential(''CONTOSO\admin'', (Read-Host -AsSecureString');
  // The command line carries the script encoded: no quoting of values on the command line.
  Assert.IsTrue(RdcPsRemotingLaunch(lOptions, lLaunch, lError), lError);
  Assert.Contains(lLaunch.CommandLine, '-NoExit -EncodedCommand ');
  Assert.DoesNotContain(lLaunch.CommandLine, 'srv01');
  Assert.Contains(TEncoding.Unicode.GetString(TNetEncoding.Base64String.DecodeStringToBytes(Copy(lLaunch.CommandLine, Pos('-EncodedCommand ', lLaunch.CommandLine) + 16, MaxInt))), 'srv01.contoso.com');
end;

procedure TTerminalTests.PsRemotingRejectsUnsafeValues;
var
  lError: string;
  lOptions: TRdcPsRemotingOptions;
  lScript: string;
begin
  Assert.IsFalse(RdcPsRemotingScript(PsOptions('srv''; calc; ''x'), lScript, lError), 'quote in host');
  Assert.IsFalse(RdcPsRemotingScript(PsOptions('-srv'), lScript, lError), 'option as host');
  Assert.IsFalse(RdcPsRemotingScript(PsOptions('srv $(calc)'), lScript, lError), 'expression in host');
  lOptions := PsOptions('srv01');
  lOptions.UserName := 'adm''in';
  Assert.IsFalse(RdcPsRemotingScript(lOptions, lScript, lError), 'quote in user');
  lOptions := PsOptions('srv01');
  lOptions.ConfigurationName := 'x; calc';
  Assert.IsFalse(RdcPsRemotingScript(lOptions, lScript, lError), 'configuration name');
  lOptions := PsOptions('srv01');
  lOptions.Authentication := 'basic';
  Assert.IsFalse(RdcPsRemotingScript(lOptions, lScript, lError), 'Basic is never offered');
  lOptions := PsOptions('srv01');
  lOptions.Authentication := 'credssp';
  Assert.IsFalse(RdcPsRemotingScript(lOptions, lScript, lError), 'CredSSP is never offered');
  lOptions := PsOptions('srv01');
  lOptions.Port := 0;
  Assert.IsFalse(RdcPsRemotingScript(lOptions, lScript, lError), 'port');
end;

function PuttyReader(const AValues: array of string): TRdcPuttyValueReader;
var
  lValues: TArray<string>;
  lIndex: Integer;
begin
  SetLength(lValues, Length(AValues));
  for lIndex := 0 to High(AValues) do
    lValues[lIndex] := AValues[lIndex];
  Result :=
    function(const AName: string; out AFound: Boolean): string
    var
      lPos: Integer;
    begin
      lPos := 0;
      while lPos < High(lValues) do
      begin
        if SameText(lValues[lPos], AName) then
        begin
          AFound := True;
          Exit(lValues[lPos + 1]);
        end;
        Inc(lPos, 2);
      end;
      AFound := False;
      Result := '';
    end;
end;

procedure TTerminalTests.PuttySessionConversion;
var
  lSession: TRdcPuttySession;
begin
  Assert.AreEqual('My server (prod)', RdcPuttyDecodeName('My%20server%20%28prod%29'));
  lSession := RdcPuttySessionFrom('web%2001', PuttyReader(['HostName', 'deploy@web01.example.com', 'PortNumber', '2222', 'Protocol', 'ssh']));
  Assert.AreEqual('', lSession.SkipReason);
  Assert.AreEqual('web 01', lSession.Name);
  Assert.AreEqual('web01.example.com', lSession.Host);
  Assert.AreEqual('deploy', lSession.UserName, 'user@host');
  Assert.AreEqual(2222, lSession.Port);
  // No port and no protocol: PuTTY's defaults (ssh, 22). An explicit user name wins over user@host.
  lSession := RdcPuttySessionFrom('db', PuttyReader(['HostName', 'x@db01', 'UserName', 'admin']));
  Assert.AreEqual(22, lSession.Port);
  Assert.AreEqual('admin', lSession.UserName);
  // A .ppk key cannot be read by OpenSSH: taken over with agent Pageant (#54), with a note.
  lSession := RdcPuttySessionFrom('k', PuttyReader(['HostName', 'h1', 'PublicKeyFile', 'C:\Keys\id.ppk']));
  Assert.AreEqual('', lSession.SkipReason);
  Assert.AreEqual('C:\Keys\id.ppk', lSession.IdentityFile);
  Assert.AreEqual(cRdcSshAgentPageant, lSession.Agent);
  Assert.Contains(lSession.Notes, 'Pageant');
  lSession := RdcPuttySessionFrom('k2', PuttyReader(['HostName', 'h1', 'PublicKeyFile', 'C:\Keys\id_ed25519']));
  Assert.AreEqual('C:\Keys\id_ed25519', lSession.IdentityFile);
  lSession := RdcPuttySessionFrom('k3', PuttyReader(['HostName', 'h1', 'PublicKeyFile', '\\server\share\id']));
  Assert.AreEqual('', lSession.IdentityFile, 'never a UNC path');
  lSession := RdcPuttySessionFrom('p', PuttyReader(['HostName', 'h1', 'ProxyMethod', '3']));
  Assert.AreNotEqual('', lSession.Notes, 'proxy not taken over');
  // Skipped: other protocols, missing or unsafe values.
  Assert.AreNotEqual('', RdcPuttySessionFrom('t', PuttyReader(['HostName', 'h1', 'Protocol', 'telnet'])).SkipReason);
  Assert.AreNotEqual('', RdcPuttySessionFrom('e', PuttyReader([])).SkipReason);
  Assert.AreNotEqual('', RdcPuttySessionFrom('i', PuttyReader(['HostName', '-oProxyCommand=calc'])).SkipReason);
  Assert.AreNotEqual('', RdcPuttySessionFrom('u', PuttyReader(['HostName', 'h1', 'UserName', '-oX'])).SkipReason);
  Assert.AreNotEqual('', RdcPuttySessionFrom('n', PuttyReader(['HostName', 'h1', 'PortNumber', '70000'])).SkipReason);
end;

procedure TTerminalTests.PuttyCreateServer;
var
  lFile: TRdcFile;
  lGroup: TRdcGroup;
  lServer: TRdcServer;
  lSession: TRdcPuttySession;
begin
  lSession := RdcPuttySessionFrom('Web%20prod', PuttyReader(['HostName', 'web01', 'PortNumber', '2222', 'UserName', 'deploy']));
  lFile := TRdcFile.Create('Test');
  try
    lGroup := TRdcGroup(lFile.Add(TRdcGroup.Create('PuTTY')));
    // The group's SSH settings must not override what PuTTY stored per session.
    lGroup.Settings.Ssh.Inherit := False;
    lGroup.Settings.Ssh.Values['userName'] := 'other';
    Assert.IsFalse(RdcPuttyAlreadyIn(lGroup, lSession));
    lServer := TRdcServer(lGroup.Add(RdcPuttyCreateServer(lSession)));
    Assert.AreEqual('web01', lServer.Name);
    Assert.AreEqual('Web prod', lServer.Caption);
    Assert.IsTrue(lServer.Settings.Protocol.IsSsh);
    Assert.AreEqual(2222, lServer.EffectiveSsh.Port);
    Assert.AreEqual('deploy', lServer.EffectiveSsh.UserName);
    Assert.IsTrue(RdcPuttyAlreadyIn(lGroup, lSession), 'a second import skips it');
  finally
    lFile.Free;
  end;
end;

procedure TTerminalTests.AdminShellArgumentRoundTrip;
var
  lArgument: string;
  lBack: TRdcAdminShellRequest;
  lRequest: TRdcAdminShellRequest;
begin
  lRequest.Shell := cRdcShellPwsh;
  lRequest.Command := 'Write-Host "a b" ''c'' & echo é';
  lRequest.Folder := 'C:\Projecten\Mijn app';
  lRequest.Caption := 'Beheer (admin)';
  lArgument := RdcAdminShellArgument(lRequest);
  Assert.StartsWith(cRdcAdminShellSwitch, lArgument);
  Assert.AreEqual(0, Pos(' ', lArgument), 'one command-line argument');
  Assert.AreEqual(0, Pos('"', lArgument));
  Assert.IsTrue(RdcParseAdminShellArgument(lArgument, lBack));
  Assert.AreEqual(lRequest.Shell, lBack.Shell);
  Assert.AreEqual(lRequest.Command, lBack.Command);
  Assert.AreEqual(lRequest.Folder, lBack.Folder);
  Assert.AreEqual(lRequest.Caption, lBack.Caption);
  // Damaged or foreign arguments are no request.
  Assert.IsFalse(RdcParseAdminShellArgument('/debuglog', lBack));
  Assert.IsFalse(RdcParseAdminShellArgument(cRdcAdminShellSwitch, lBack));
  Assert.IsFalse(RdcParseAdminShellArgument(cRdcAdminShellSwitch + '!!!', lBack));
  Assert.IsFalse(RdcParseAdminShellArgument(cRdcAdminShellSwitch + 'W10', lBack), 'JSON without a shell');
end;

procedure TTerminalTests.AdminShellApproval;
var
  lServer: TRdcServer;
begin
  // Approving a normal start never approves an elevated one; the key of a normal start is unchanged.
  Assert.AreNotEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\P'), RdcShellApprovalKey('pwsh', 'claude', 'C:\P', True));
  Assert.AreEqual(RdcShellApprovalKey('pwsh', 'claude', 'C:\P'), RdcShellApprovalKey('pwsh', 'claude', 'C:\P', False));
  lServer := TRdcServer.Create('beheer');
  try
    Assert.IsFalse(lServer.Settings.Protocol.RunAsAdmin, 'off by default');
    lServer.Settings.Protocol.Protocol := cRdcProtocolShell;
    lServer.Settings.Protocol.RunAsAdmin := True;
    Assert.IsTrue(lServer.Settings.Protocol.RunAsAdmin);
    // Only a local shell runs as administrator, whatever the element says.
    lServer.Settings.Protocol.Protocol := cRdcProtocolSsh;
    Assert.IsFalse(lServer.Settings.Protocol.RunAsAdmin);
  finally
    lServer.Free;
  end;
end;

procedure TTerminalTests.WindowsTerminalArguments;
var
  lLaunch: TRdcTerminalLaunch;
begin
  lLaunch := Default(TRdcTerminalLaunch);
  lLaunch.CommandLine := '"C:\Windows\System32\cmd.exe" /s /k "echo a; echo b"';
  lLaunch.Directory := 'C:\Projects\';
  Assert.AreEqual('-w 0 new-tab --title "Build tab" --startingDirectory "C:\Projects" -- "C:\Windows\System32\cmd.exe" /s /k "echo a\; echo b"',
    RdcWindowsTerminalArguments(lLaunch, 'Build "tab"'));
  // A root folder must not end with a backslash before the closing quote; semicolons in the title are escaped.
  lLaunch.Directory := 'D:\';
  Assert.AreEqual('-w 0 new-tab --title "a\;b" --startingDirectory "D:\." -- "C:\Windows\System32\cmd.exe" /s /k "echo a\; echo b"',
    RdcWindowsTerminalArguments(lLaunch, 'a;b'#10));
  // Without a folder: the profile folder, like a terminal tab.
  lLaunch.Directory := '';
  Assert.Contains(RdcWindowsTerminalArguments(lLaunch, 'x'), '--startingDirectory "' + ExcludeTrailingPathDelimiter(GetEnvironmentVariable('USERPROFILE')) + '"');
end;

initialization
  TDUnitX.RegisterTestFixture(TTerminalTests);

end.
