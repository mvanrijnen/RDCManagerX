unit RdcmX.Terminal.Commands;

{
  What a terminal tab starts: the program (full path) and its command line, for the local shells and for SSH.
  No VCL, so the tests can check it.

  SSH uses the OpenSSH client that Windows ships (%SystemRoot%\System32\OpenSSH\ssh.exe), interactively in the
  pseudo console:
  - Host key checking is left to ssh and the user's own known_hosts and ssh_config: an unknown key is asked in the tab,
    a changed key is refused by ssh. RDCManagerX never passes an option that loosens it.
  - Keys: ssh-agent (the Windows OpenSSH Authentication Agent) and the user's ~\.ssh as usual; optionally one identity
    file. Passwords are typed in the tab; they never go on the command line or into the log.
  PowerShell remoting runs Enter-PSSession (WinRM) in a local Windows PowerShell or pwsh, as a script passed with
  -EncodedCommand. Every value is validated and then put in single-quoted PowerShell literals; only Default, Kerberos
  and Negotiate are offered (never Basic or CredSSP). With a user name the password is read in the tab as a
  SecureString (Read-Host -AsSecureString); without one the current Windows account is used.

  - Every value comes from a file that may be shared, so it is validated: host, user and jump host only from a safe
    character set and never starting with "-" (no option injection; the host also follows "--"); the identity file
    only as a local absolute path (no UNC path: ssh would open it over SMB and send the Windows credentials there).
}

interface

type
  /// <summary>Which exit codes end a terminal session normally (the tab closes); other codes keep the tab open.</summary>
  TRdcTerminalExitRule = (
    /// <summary>Only 0.</summary>
    terZeroOnly,
    /// <summary>Everything except 255: ssh uses 255 for its own errors, any other code is the remote shell's
    /// status after a session that worked (e.g. 130 after Ctrl+C on the last command, then exit).</summary>
    terSshStatus);

  TRdcTerminalLaunch = record
    /// <summary>Program and arguments; equal keys mean an existing tab can be reused.</summary>
    Key: string;
    /// <summary>For status texts, e.g. "Windows PowerShell" or "SSH admin@srv01".</summary>
    Caption: string;
    Application: string;
    CommandLine: string;
    /// <summary>Start folder (full path); empty = the profile folder.</summary>
    Directory: string;
    ExitRule: TRdcTerminalExitRule;
  end;

  TRdcSshOptions = record
    Host: string;
    Port: Integer;
    UserName: string;
    IdentityFile: string;
    JumpHost: string;
    /// <summary>Through a route's local forward (Host = 127.0.0.x): the real host name for known_hosts, so ssh still
    /// checks the real server's key ('[host]:port' for another port than 22, as known_hosts writes it).</summary>
    HostKeyAlias: string;
  end;

  TRdcPsRemotingOptions = record
    Host: string;
    UseSsl: Boolean;
    Port: Integer;
    /// <summary>cRdcPsAuth*.</summary>
    Authentication: string;
    UserName: string;
    ConfigurationName: string;
    /// <summary>cRdcShellPowerShell or cRdcShellPwsh.</summary>
    Client: string;
  end;

/// <summary>Display name of a shell (cRdcShell* constant).</summary>
function RdcShellCaption(const aShell: string): string;
/// <summary>Local shell, optionally with a start command and folder; False with aError when the shell is not
/// installed or a value is invalid.</summary>
function RdcShellLaunch(const aShell, aCommand, aFolder: string; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
/// <summary>The command line only (no file checks); for the tests and RdcShellLaunch.</summary>
function RdcShellCommandLine(const aShell, aApplication, aCommand: string): string;
/// <summary>Start command: one line, no control characters.</summary>
function RdcShellIsValidCommand(const aCommand: string): Boolean;
/// <summary>Start folder: a local absolute path (drive letter, ~\ or environment variables), never a network path.</summary>
function RdcShellIsValidFolder(const aFolder: string): Boolean;
/// <summary>Start folder with ~\ and %VARIABLES% expanded.</summary>
function RdcShellExpandFolder(const aFolder: string): string;
/// <summary>Key of an approved start command on this PC: shell, command and folder (SHA-256, hex). aAdmin: the shell
/// starts as administrator (another key, so approving a normal start does not approve an elevated one).</summary>
function RdcShellApprovalKey(const aShell, aCommand, aFolder: string; aAdmin: Boolean = False): string;
/// <summary>SSH to aOptions.Host; False with aError for an invalid value or a missing OpenSSH client.</summary>
function RdcSshLaunch(const aOptions: TRdcSshOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
/// <summary>The command line only (no file checks); for the tests and RdcSshLaunch.</summary>
function RdcSshCommandLine(const aSshExe: string; const aOptions: TRdcSshOptions; out aCommandLine, aError: string): Boolean;
/// <summary>True when aExitCode is a normal end for aRule (the tab closes), False for an error (the tab stays open).</summary>
function RdcTerminalExitIsNormal(aRule: TRdcTerminalExitRule; aExitCode: Cardinal): Boolean;
/// <summary>Explanation for a failed ssh run, from the last output of the tab (empty = no known pattern): no key
/// accepted, a key file others can read, a key file ssh cannot read (e.g. a PuTTY key).</summary>
function RdcSshFailureHint(const aOutput: string): string;

/// <summary>Enter-PSSession to aOptions.Host; False with aError for an invalid value or a missing PowerShell.</summary>
function RdcPsRemotingLaunch(const aOptions: TRdcPsRemotingOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
/// <summary>The PowerShell script only (no file checks); for the tests and RdcPsRemotingLaunch.</summary>
function RdcPsRemotingScript(const aOptions: TRdcPsRemotingOptions; out aScript, aError: string): Boolean;
/// <summary>Session configuration name (JEA endpoint): letters, digits and . _ -</summary>
function RdcPsIsValidConfigurationName(const aName: string): Boolean;

function RdcSshIsValidHost(const aHost: string): Boolean;
function RdcSshIsValidUser(const aUser: string): Boolean;
/// <summary>[user@]host[:port]</summary>
function RdcSshIsValidJumpHost(const aJump: string): Boolean;
/// <summary>Local absolute path (drive letter), or ~\ for the profile folder; no UNC, no quotes.</summary>
function RdcSshIsValidIdentityPath(const aPath: string): Boolean;
/// <summary>host, or [host]:port.</summary>
function RdcSshIsValidHostKeyAlias(const aAlias: string): Boolean;
/// <summary>The HostKeyAlias for aHost on aPort (port 22: the host; other ports: [host]:port).</summary>
function RdcSshHostKeyAlias(const aHost: string; aPort: Integer): string;
/// <summary>~\ expanded to the profile folder.</summary>
function RdcSshExpandPath(const aPath: string): string;

implementation

uses
  Winapi.Windows,
  System.Hash, System.IOUtils, System.NetEncoding, System.StrUtils, System.SysUtils,
  mvr.Core.Lang,
  RdcmX.Model;

function RdcShellCaption(const aShell: string): string;
begin
  if SameText(aShell, cRdcShellCmd) then
    Result := _('Opdrachtprompt (cmd)')
  else if SameText(aShell, cRdcShellPwsh) then
    Result := 'PowerShell 7 (pwsh)'
  else
    Result := 'Windows PowerShell';
end;

function System32: string;
begin
  Result := TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32');
end;

function ShellApplication(const aShell: string): string;
begin
  if SameText(aShell, cRdcShellCmd) then
    Result := TPath.Combine(System32, 'cmd.exe')
  else if SameText(aShell, cRdcShellPwsh) then
    // PowerShell 7 installs per machine under Program Files (MSI and winget).
    Result := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('ProgramFiles'), 'PowerShell'), '7'), 'pwsh.exe')
  else
    Result := TPath.Combine(TPath.Combine(TPath.Combine(System32, 'WindowsPowerShell'), 'v1.0'), 'powershell.exe');
end;

function RdcShellIsValidCommand(const aCommand: string): Boolean;
var
  lChar: Char;
begin
  for lChar in aCommand do
    if lChar < ' ' then
      Exit(False);
  Result := Length(aCommand) <= 2000;
end;

function RdcShellExpandFolder(const aFolder: string): string;
var
  lBuffer: array[0..MAX_PATH * 2] of Char;
  lPath: string;
begin
  lPath := Trim(aFolder);
  if StartsStr('~\', lPath) or StartsStr('~/', lPath) or (lPath = '~') then
    lPath := TPath.Combine(GetEnvironmentVariable('USERPROFILE'), Copy(lPath, 3, MaxInt));
  if (Pos('%', lPath) > 0) and (ExpandEnvironmentStrings(PChar(lPath), lBuffer, Length(lBuffer)) > 0) then
    lPath := lBuffer;
  Result := lPath;
end;

function RdcShellIsValidFolder(const aFolder: string): Boolean;
var
  lPath: string;
begin
  // Never a network path: Windows would connect to it (and send the Windows credentials there) before we can check.
  lPath := RdcShellExpandFolder(aFolder);
  Result := (Length(lPath) >= 3) and CharInSet(lPath[1], ['A'..'Z', 'a'..'z']) and (lPath[2] = ':') and CharInSet(lPath[3], ['\', '/'])
    and (Pos('"', lPath) = 0) and (Pos('\\', Copy(lPath, 3, MaxInt)) = 0) and (Pos('//', lPath) = 0) and RdcShellIsValidCommand(lPath);
end;

function RdcShellApprovalKey(const aShell, aCommand, aFolder: string; aAdmin: Boolean): string;
var
  lText: string;
begin
  lText := LowerCase(Trim(aShell)) + #0 + Trim(aCommand) + #0 + Trim(aFolder);
  // Without aAdmin the key stays what it was, so earlier approvals keep working.
  if aAdmin then
    lText := 'admin' + #0 + lText;
  Result := LowerCase(THashSHA2.GetHashString(lText, THashSHA2.TSHA2Version.SHA256));
end;

function RdcShellCommandLine(const aShell, aApplication, aCommand: string): string;
begin
  if SameText(aShell, cRdcShellCmd) then
  begin
    Result := '"' + aApplication + '"';
    // /s: cmd removes exactly the outer quotes, so the command itself may contain quotes.
    if aCommand <> '' then
      Result := Result + ' /s /k "' + aCommand + '"';
  end
  else
  begin
    Result := '"' + aApplication + '" -NoLogo';
    // -EncodedCommand (UTF-16LE, base64): no quoting problems whatever the command holds; -NoExit keeps the prompt.
    if aCommand <> '' then
      Result := Result + ' -NoExit -EncodedCommand ' + TNetEncoding.Base64String.EncodeBytesToString(TEncoding.Unicode.GetBytes(aCommand)).Replace(#13, '').Replace(#10, '');
  end;
end;

function RdcShellLaunch(const aShell, aCommand, aFolder: string; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
var
  lCommand: string;
begin
  Result := False;
  aError := '';
  aLaunch := Default(TRdcTerminalLaunch);
  aLaunch.Caption := RdcShellCaption(aShell);
  lCommand := Trim(aCommand);
  if not RdcShellIsValidCommand(lCommand) then
  begin
    aError := _('De opdracht bij starten mag maar één regel zijn.');
    Exit;
  end;
  if Trim(aFolder) <> '' then
  begin
    if not RdcShellIsValidFolder(aFolder) then
    begin
      aError := Format(_('Ongeldige startmap: "%s". Alleen een lokaal pad (bijv. C:\Projecten of ~\Documents), geen netwerkpad.'), [aFolder]);
      Exit;
    end;
    aLaunch.Directory := RdcShellExpandFolder(aFolder);
  end;
  aLaunch.Application := ShellApplication(aShell);
  aLaunch.CommandLine := RdcShellCommandLine(aShell, aLaunch.Application, lCommand);
  aLaunch.Key := aLaunch.CommandLine + #0 + aLaunch.Directory;
  if not TFile.Exists(aLaunch.Application) then
  begin
    aError := Format(_('%s is niet gevonden (%s).'), [aLaunch.Caption, aLaunch.Application]);
    Exit;
  end;
  if (aLaunch.Directory <> '') and not TDirectory.Exists(aLaunch.Directory) then
  begin
    aError := Format(_('De startmap bestaat niet: %s'), [aLaunch.Directory]);
    Exit;
  end;
  Result := True;
end;

function OnlyChars(const aText, aAllowed: string): Boolean;
var
  lChar: Char;
begin
  for lChar in aText do
    if Pos(lChar, aAllowed) = 0 then
      Exit(False);
  Result := True;
end;

const
  cAlnum = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

function RdcSshIsValidHost(const aHost: string): Boolean;
begin
  // Host name, IPv4, or IPv6 (with or without brackets). Never an option.
  Result := (aHost <> '') and (Length(aHost) <= 253) and (aHost[1] <> '-') and OnlyChars(aHost, cAlnum + '.-_:[]%');
end;

function RdcSshIsValidUser(const aUser: string): Boolean;
begin
  // Also DOMAIN\user and user@domain (Windows OpenSSH servers).
  Result := (aUser <> '') and (Length(aUser) <= 256) and (aUser[1] <> '-') and OnlyChars(aUser, cAlnum + '.-_@\$');
end;

function RdcSshIsValidJumpHost(const aJump: string): Boolean;
var
  lHost: string;
  lAt: Integer;
  lColon: Integer;
  lPort: Integer;
begin
  Result := False;
  if (aJump = '') or (aJump[1] = '-') then
    Exit;
  lHost := aJump;
  lAt := LastDelimiter('@', lHost);
  if lAt > 0 then
  begin
    if not RdcSshIsValidUser(Copy(lHost, 1, lAt - 1)) then
      Exit;
    lHost := Copy(lHost, lAt + 1, MaxInt);
  end;
  // A port only after a host name or a bracketed IPv6 address.
  lColon := LastDelimiter(':', lHost);
  if (lColon > 0) and ((Pos(':', lHost) = lColon) or EndsStr(']', Copy(lHost, 1, lColon - 1))) then
  begin
    lPort := StrToIntDef(Copy(lHost, lColon + 1, MaxInt), 0);
    if (lPort < 1) or (lPort > 65535) then
      Exit;
    lHost := Copy(lHost, 1, lColon - 1);
  end;
  Result := RdcSshIsValidHost(lHost);
end;

function RdcSshHostKeyAlias(const aHost: string; aPort: Integer): string;
begin
  if (aPort = 22) or (aPort = 0) then
    Result := LowerCase(Trim(aHost))
  else
    Result := Format('[%s]:%d', [LowerCase(Trim(aHost)), aPort]);
end;

function RdcSshIsValidHostKeyAlias(const aAlias: string): Boolean;
var
  lClose: Integer;
  lPort: Integer;
begin
  if aAlias.StartsWith('[') then
  begin
    lClose := Pos(']:', aAlias);
    lPort := StrToIntDef(Copy(aAlias, lClose + 2, MaxInt), 0);
    Result := (lClose > 2) and RdcSshIsValidHost(Copy(aAlias, 2, lClose - 2)) and (lPort >= 1) and (lPort <= 65535);
  end
  else
    Result := RdcSshIsValidHost(aAlias);
end;

function RdcSshExpandPath(const aPath: string): string;
begin
  if StartsStr('~\', aPath) or StartsStr('~/', aPath) then
    Result := TPath.Combine(GetEnvironmentVariable('USERPROFILE'), Copy(aPath, 3, MaxInt))
  else
    Result := aPath;
end;

function RdcSshIsValidIdentityPath(const aPath: string): Boolean;
var
  lPath: string;
begin
  lPath := RdcSshExpandPath(aPath);
  Result := (Length(lPath) >= 4) and CharInSet(lPath[1], ['A'..'Z', 'a'..'z']) and (lPath[2] = ':') and CharInSet(lPath[3], ['\', '/'])
    and (Pos('"', lPath) = 0) and (Pos('\\', Copy(lPath, 3, MaxInt)) = 0) and (Pos('//', lPath) = 0) and (Pos('%', lPath) = 0);
end;

function RdcSshCommandLine(const aSshExe: string; const aOptions: TRdcSshOptions; out aCommandLine, aError: string): Boolean;
var
  lHost: string;
begin
  Result := False;
  aCommandLine := '';
  lHost := Trim(aOptions.Host);
  if not RdcSshIsValidHost(lHost) then
  begin
    aError := Format(_('Ongeldige SSH-host: "%s".'), [lHost]);
    Exit;
  end;
  if (aOptions.Port < 1) or (aOptions.Port > 65535) then
  begin
    aError := Format(_('Ongeldige SSH-poort: %d.'), [aOptions.Port]);
    Exit;
  end;
  if (aOptions.UserName <> '') and not RdcSshIsValidUser(aOptions.UserName) then
  begin
    aError := Format(_('Ongeldige SSH-gebruikersnaam: "%s".'), [aOptions.UserName]);
    Exit;
  end;
  if (aOptions.HostKeyAlias <> '') and not RdcSshIsValidHostKeyAlias(aOptions.HostKeyAlias) then
  begin
    aError := Format(_('Ongeldige SSH-host: "%s".'), [aOptions.HostKeyAlias]);
    Exit;
  end;
  if (aOptions.JumpHost <> '') and not RdcSshIsValidJumpHost(aOptions.JumpHost) then
  begin
    aError := Format(_('Ongeldige jump host: "%s". Gebruik [gebruiker@]host[:poort].'), [aOptions.JumpHost]);
    Exit;
  end;
  if (aOptions.IdentityFile <> '') and not RdcSshIsValidIdentityPath(aOptions.IdentityFile) then
  begin
    aError := Format(_('Ongeldig sleutelbestand: "%s". Alleen een lokaal pad (bijv. C:\... of ~\.ssh\id_ed25519), geen netwerkpad.'), [aOptions.IdentityFile]);
    Exit;
  end;
  if EndsText('.ppk', aOptions.IdentityFile) then
  begin
    aError := Format(_('Sleutelbestand %s is een PuTTY-sleutel (.ppk); de OpenSSH-client kan die niet lezen. Exporteer hem met PuTTYgen (Conversions > Export OpenSSH key (force new file format)) naar bijv. ~\.ssh\<naam> en kies dat bestand op het tabblad SSH.'), [ExtractFileName(aOptions.IdentityFile)]);
    Exit;
  end;
  aCommandLine := '"' + aSshExe + '" -p ' + IntToStr(aOptions.Port);
  if aOptions.UserName <> '' then
    aCommandLine := aCommandLine + ' -l ' + aOptions.UserName;
  if aOptions.IdentityFile <> '' then
    aCommandLine := aCommandLine + ' -i "' + RdcSshExpandPath(aOptions.IdentityFile) + '"';
  if aOptions.JumpHost <> '' then
    aCommandLine := aCommandLine + ' -J ' + aOptions.JumpHost;
  if aOptions.HostKeyAlias <> '' then
    // CheckHostIP=no: do not record the loopback address of the forward in known_hosts. Key checking itself is
    // unchanged (against the alias).
    aCommandLine := aCommandLine + ' -o HostKeyAlias=' + aOptions.HostKeyAlias + ' -o CheckHostIP=no';
  // "--": whatever follows is the destination, never an option.
  aCommandLine := aCommandLine + ' -- ' + lHost;
  aError := '';
  Result := True;
end;

function RdcPsIsValidConfigurationName(const aName: string): Boolean;
begin
  Result := (aName <> '') and (Length(aName) <= 256) and (aName[1] <> '-') and OnlyChars(aName, cAlnum + '.-_');
end;

function PsQuote(const aText: string): string;
begin
  // Single-quoted PowerShell literal: no expansion; a quote (also the typographic ones PowerShell accepts) is doubled.
  Result := '''' + aText.Replace('''', '''''').Replace(#$2018, #$2018#$2018).Replace(#$2019, #$2019#$2019).Replace(#$201A, #$201A#$201A).Replace(#$201B, #$201B#$201B) + '''';
end;

function RdcPsRemotingScript(const aOptions: TRdcPsRemotingOptions; out aScript, aError: string): Boolean;
var
  lAuth: string;
  lHost: string;
  lLines: TStringBuilder;
begin
  Result := False;
  aScript := '';
  lHost := Trim(aOptions.Host);
  if not RdcSshIsValidHost(lHost) then
  begin
    aError := Format(_('Ongeldige host: "%s".'), [lHost]);
    Exit;
  end;
  if (aOptions.Port < 1) or (aOptions.Port > 65535) then
  begin
    aError := Format(_('Ongeldige poort: %d.'), [aOptions.Port]);
    Exit;
  end;
  if SameText(aOptions.Authentication, cRdcPsAuthKerberos) then
    lAuth := 'Kerberos'
  else if SameText(aOptions.Authentication, cRdcPsAuthNegotiate) then
    lAuth := 'Negotiate'
  else if SameText(aOptions.Authentication, cRdcPsAuthDefault) or (aOptions.Authentication = '') then
    lAuth := 'Default'
  else
  begin
    aError := Format(_('Ongeldige authenticatie: "%s". Kies Standaard, Kerberos of Negotiate.'), [aOptions.Authentication]);
    Exit;
  end;
  if (aOptions.UserName <> '') and not RdcSshIsValidUser(aOptions.UserName) then
  begin
    aError := Format(_('Ongeldige gebruikersnaam: "%s".'), [aOptions.UserName]);
    Exit;
  end;
  if (aOptions.ConfigurationName <> '') and not RdcPsIsValidConfigurationName(aOptions.ConfigurationName) then
  begin
    aError := Format(_('Ongeldige sessieconfiguratie: "%s".'), [aOptions.ConfigurationName]);
    Exit;
  end;
  lLines := TStringBuilder.Create;
  try
    lLines.Append('$ErrorActionPreference = ''Stop''').Append(#10);
    lLines.Append('$p = @{ ComputerName = ').Append(PsQuote(lHost)).Append('; Port = ').Append(aOptions.Port).Append('; Authentication = ').Append(PsQuote(lAuth));
    if aOptions.UseSsl then
      lLines.Append('; UseSSL = $true');
    lLines.Append(' }').Append(#10);
    if aOptions.ConfigurationName <> '' then
      lLines.Append('$p.ConfigurationName = ').Append(PsQuote(aOptions.ConfigurationName)).Append(#10);
    lLines.Append('try {').Append(#10);
    // The password goes straight into a SecureString in this process; it is never on a command line or in a file.
    if aOptions.UserName <> '' then
      lLines.Append('  $p.Credential = New-Object System.Management.Automation.PSCredential(').Append(PsQuote(aOptions.UserName))
        .Append(', (Read-Host -AsSecureString ').Append(PsQuote(Format(_('Wachtwoord voor %s op %s'), [aOptions.UserName, lHost]))).Append('))').Append(#10);
    lLines.Append('  Write-Host ').Append(PsQuote(Format(_('Verbinden met %s (PowerShell remoting, %s, poort %d)... Typ exit om de sessie te verlaten.'), [lHost, IfThen(aOptions.UseSsl, 'HTTPS', 'HTTP'), aOptions.Port]))).Append(#10);
    lLines.Append('  Enter-PSSession @p').Append(#10);
    // A failed connect ends the process with an error code: the tab keeps the message (code 0 would close it).
    lLines.Append('} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }').Append(#10);
    aScript := lLines.ToString;
  finally
    lLines.Free;
  end;
  aError := '';
  Result := True;
end;

function RdcPsRemotingLaunch(const aOptions: TRdcPsRemotingOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
var
  lScript: string;
begin
  aLaunch := Default(TRdcTerminalLaunch);
  aLaunch.Application := ShellApplication(aOptions.Client);
  aLaunch.Caption := 'PowerShell remoting ' + Trim(aOptions.Host);
  Result := RdcPsRemotingScript(aOptions, lScript, aError);
  if not Result then
    Exit;
  // -NoExit: Enter-PSSession takes effect once the script has run and the prompt starts. -NoProfile: the local profile
  // does not matter for a remote session.
  aLaunch.CommandLine := '"' + aLaunch.Application + '" -NoLogo -NoProfile -NoExit -EncodedCommand '
    + TNetEncoding.Base64String.EncodeBytesToString(TEncoding.Unicode.GetBytes(lScript)).Replace(#13, '').Replace(#10, '');
  aLaunch.Key := aLaunch.CommandLine;
  if not TFile.Exists(aLaunch.Application) then
  begin
    aError := Format(_('%s is niet gevonden (%s).'), [RdcShellCaption(aOptions.Client), aLaunch.Application]);
    Exit(False);
  end;
end;

function RdcTerminalExitIsNormal(aRule: TRdcTerminalExitRule; aExitCode: Cardinal): Boolean;
const
  cSshOwnError = 255;
begin
  case aRule of
    terSshStatus:
      Result := aExitCode <> cSshOwnError;
  else
    Result := aExitCode = 0;
  end;
end;

function RdcSshFailureHint(const aOutput: string): string;
begin
  // Most specific first: a refused key file also ends in "Permission denied (publickey)".
  if ContainsText(aOutput, 'UNPROTECTED PRIVATE KEY FILE') or ContainsText(aOutput, 'Bad permissions') then
    Result := _('Tip: ssh weigert het sleutelbestand omdat anderen het kunnen lezen. Zet de rechten op alleen jezelf, SYSTEM en Administrators, bijv.: icacls "<sleutelbestand>" /inheritance:r /grant:r "%USERNAME%:F" /grant:r "SYSTEM:F" /grant:r "*S-1-5-32-544:F", of bewaar de sleutel in %USERPROFILE%\.ssh.')
  else if ContainsText(aOutput, 'invalid format') and ContainsText(aOutput, 'Load key') then
    Result := _('Tip: ssh kan het sleutelbestand niet lezen. Is het een PuTTY-sleutel (.ppk)? Exporteer hem met PuTTYgen (Conversions > Export OpenSSH key (force new file format)) en kies het geëxporteerde bestand op het tabblad SSH.')
  else if ContainsText(aOutput, 'Permission denied (publickey') then
    Result := _('Tip: de server accepteerde geen sleutel. Kies een sleutelbestand op het tabblad SSH (een certificaat ernaast als <sleutel>-cert.pub) of laad de sleutel in de ssh-agent van Windows (ssh-add). Een PuTTY-sleutel (.ppk) eerst exporteren met PuTTYgen.')
  else
    Result := '';
end;

function RdcSshLaunch(const aOptions: TRdcSshOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
var
  lCommandLine: string;
begin
  aLaunch := Default(TRdcTerminalLaunch);
  aLaunch.ExitRule := terSshStatus;
  aLaunch.Application := TPath.Combine(TPath.Combine(System32, 'OpenSSH'), 'ssh.exe');
  if aOptions.UserName <> '' then
    aLaunch.Caption := Format('SSH %s@%s', [aOptions.UserName, Trim(aOptions.Host)])
  else
    aLaunch.Caption := 'SSH ' + Trim(aOptions.Host);
  Result := RdcSshCommandLine(aLaunch.Application, aOptions, lCommandLine, aError);
  if not Result then
    Exit;
  aLaunch.CommandLine := lCommandLine;
  aLaunch.Key := lCommandLine;
  if not TFile.Exists(aLaunch.Application) then
  begin
    aError := _('De OpenSSH-client van Windows is niet geïnstalleerd. Installeer hem via Instellingen > Systeem > Optionele onderdelen > "OpenSSH-client".');
    Exit(False);
  end;
  if (aOptions.IdentityFile <> '') and not TFile.Exists(RdcSshExpandPath(aOptions.IdentityFile)) then
  begin
    aError := Format(_('Sleutelbestand niet gevonden: %s'), [RdcSshExpandPath(aOptions.IdentityFile)]);
    Exit(False);
  end;
end;

end.
