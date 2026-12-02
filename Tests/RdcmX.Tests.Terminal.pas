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
  end;

implementation

uses
  System.Classes, System.DateUtils, System.IOUtils,
  RdcmX.ConPty, RdcmX.Storage.Rdg, RdcmX.Storage.Sidecar;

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

initialization
  TDUnitX.RegisterTestFixture(TTerminalTests);

end.
