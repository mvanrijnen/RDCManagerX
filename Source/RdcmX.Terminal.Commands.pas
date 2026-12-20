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
    /// <summary>Through a tunnel route: ignore every port forwarding (ClearAllForwardings), also the ones in the
    /// user's ssh_config. A LocalForward or DynamicForward opens a localhost port any process could use to reach the
    /// server through our tunnel, around the bridge's owner check on the forward (#44).</summary>
    NoForwardings: Boolean;
    /// <summary>SSH agent (issue #54): cRdcSshAgentDefault, cRdcSshAgentPageant or cRdcSshAgentNone.</summary>
    Agent: string;
    /// <summary>Agent Pageant: Pageant's pipe in the form ssh.exe accepts (//./pipe/pageant....), found by the bridge
    /// at connect time; AgentError when it was not found.</summary>
    AgentPipe: string;
    AgentError: string;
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
function RdcShellCaption(const AShell: string): string;
/// <summary>Local shell, optionally with a start command and folder; False with AError when the shell is not
/// installed or a value is invalid.</summary>
function RdcShellLaunch(const AShell, ACommand, AFolder: string; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
/// <summary>The command line only (no file checks); for the tests and RdcShellLaunch.</summary>
function RdcShellCommandLine(const AShell, AApplication, ACommand: string): string;
/// <summary>Start command: one line, no control characters.</summary>
function RdcShellIsValidCommand(const ACommand: string): Boolean;
/// <summary>Start folder: a local absolute path (drive letter, ~\ or environment variables), never a network path.</summary>
function RdcShellIsValidFolder(const AFolder: string): Boolean;
/// <summary>Start folder with ~\ and %VARIABLES% expanded.</summary>
function RdcShellExpandFolder(const AFolder: string): string;
/// <summary>Key of an approved start command on this PC: shell, command and folder (SHA-256, hex). AAdmin: the shell
/// starts as administrator (another key, so approving a normal start does not approve an elevated one).</summary>
function RdcShellApprovalKey(const AShell, ACommand, AFolder: string; AAdmin: Boolean = False): string;
/// <summary>SSH to AOptions.Host; False with AError for an invalid value or a missing OpenSSH client.</summary>
function RdcSshLaunch(const AOptions: TRdcSshOptions; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
/// <summary>The command line only (no file checks); for the tests and RdcSshLaunch.</summary>
function RdcSshCommandLine(const ASshExe: string; const AOptions: TRdcSshOptions; out ACommandLine, AError: string): Boolean;
/// <summary>True when AExitCode is a normal end for ARule (the tab closes), False for an error (the tab stays open).</summary>
function RdcTerminalExitIsNormal(ARule: TRdcTerminalExitRule; AExitCode: Cardinal): Boolean;
/// <summary>Explanation for a failed ssh run, from the last output of the tab (empty = no known pattern): no key
/// accepted, a key file others can read, a key file ssh cannot read (e.g. a PuTTY key).</summary>
function RdcSshFailureHint(const AOutput: string): string;

/// <summary>Enter-PSSession to AOptions.Host; False with AError for an invalid value or a missing PowerShell.</summary>
function RdcPsRemotingLaunch(const AOptions: TRdcPsRemotingOptions; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
/// <summary>The PowerShell script only (no file checks); for the tests and RdcPsRemotingLaunch.</summary>
function RdcPsRemotingScript(const AOptions: TRdcPsRemotingOptions; out AScript, AError: string): Boolean;
/// <summary>Session configuration name (JEA endpoint): letters, digits and . _ -</summary>
function RdcPsIsValidConfigurationName(const AName: string): Boolean;

function RdcSshIsValidHost(const AHost: string): Boolean;
function RdcSshIsValidUser(const AUser: string): Boolean;
/// <summary>[user@]host[:port]</summary>
function RdcSshIsValidJumpHost(const AJump: string): Boolean;
/// <summary>Local absolute path (drive letter), or ~\ for the profile folder; no UNC, no quotes.</summary>
function RdcSshIsValidIdentityPath(const APath: string): Boolean;
/// <summary>Pageant's pipe as ssh.exe takes it for IdentityAgent: //./pipe/pageant.&lt;user&gt;.&lt;64 hex&gt;, nothing else.</summary>
function RdcSshIsValidPageantPipe(const APipe: string): Boolean;
/// <summary>host, or [host]:port.</summary>
function RdcSshIsValidHostKeyAlias(const AAlias: string): Boolean;
/// <summary>The HostKeyAlias for AHost on APort (port 22: the host; other ports: [host]:port).</summary>
function RdcSshHostKeyAlias(const AHost: string; APort: Integer): string;
/// <summary>~\ expanded to the profile folder.</summary>
function RdcSshExpandPath(const APath: string): string;

/// <summary>wt.exe (the App Execution Alias of Windows Terminal) by full path; empty when Windows Terminal is not
/// installed. Never through the search path.</summary>
function RdcWindowsTerminalPath: string;
/// <summary>Arguments for wt.exe that open ALaunch in a new tab of the last used Windows Terminal window: title,
/// start folder (the profile folder when ALaunch has none) and the same command line as a terminal tab. Semicolons
/// are escaped (wt.exe splits its own commands on them).</summary>
function RdcWindowsTerminalArguments(const ALaunch: TRdcTerminalLaunch; const ATitle: string): string;

implementation

uses
  Winapi.Windows,
  System.Hash, System.IOUtils, System.NetEncoding, System.StrUtils, System.SysUtils,
  mvr.Core.Lang,
  RdcmX.Model;

function RdcWindowsTerminalPath: string;
var
  lAttributes: DWORD;
begin
  // An App Execution Alias is a reparse point that only CreateProcess/ShellExecute understand, so TFile.Exists
  // (which follows links) is not used.
  Result := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'Microsoft'), 'WindowsApps'), 'wt.exe');
  lAttributes := GetFileAttributes(PChar(Result));
  if (lAttributes = INVALID_FILE_ATTRIBUTES) or (lAttributes and FILE_ATTRIBUTE_DIRECTORY <> 0) then
    Result := '';
end;

function RdcWindowsTerminalArguments(const ALaunch: TRdcTerminalLaunch; const ATitle: string): string;

  function Escaped(const AText: string): string;
  begin
    Result := StringReplace(AText, ';', '\;', [rfReplaceAll]);
  end;

var
  lChar: Char;
  lDirectory: string;
  lTitle: string;
begin
  lTitle := '';
  for lChar in ATitle do
    if (lChar >= ' ') and (lChar <> '"') then
      lTitle := lTitle + lChar;
  lDirectory := ALaunch.Directory;
  if lDirectory = '' then
    lDirectory := GetEnvironmentVariable('USERPROFILE');
  // A backslash before the closing quote would escape it: "C:\" becomes "C:\.".
  lDirectory := ExcludeTrailingPathDelimiter(lDirectory);
  if (Length(lDirectory) = 2) and (lDirectory[2] = ':') then
    lDirectory := lDirectory + '\.';
  Result := '-w 0 new-tab --title "' + Escaped(lTitle) + '" --startingDirectory "' + Escaped(lDirectory) + '" -- '
    + Escaped(ALaunch.CommandLine);
end;

function RdcShellCaption(const AShell: string): string;
begin
  if SameText(AShell, cRdcShellCmd) then
    Result := _('Opdrachtprompt (cmd)')
  else if SameText(AShell, cRdcShellPwsh) then
    Result := 'PowerShell 7 (pwsh)'
  else
    Result := 'Windows PowerShell';
end;

function System32: string;
begin
  Result := TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32');
end;

function ShellApplication(const AShell: string): string;
begin
  if SameText(AShell, cRdcShellCmd) then
    Result := TPath.Combine(System32, 'cmd.exe')
  else if SameText(AShell, cRdcShellPwsh) then
    // PowerShell 7 installs per machine under Program Files (MSI and winget).
    Result := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('ProgramFiles'), 'PowerShell'), '7'), 'pwsh.exe')
  else
    Result := TPath.Combine(TPath.Combine(TPath.Combine(System32, 'WindowsPowerShell'), 'v1.0'), 'powershell.exe');
end;

function RdcShellIsValidCommand(const ACommand: string): Boolean;
var
  lChar: Char;
begin
  for lChar in ACommand do
    if lChar < ' ' then
      Exit(False);
  Result := Length(ACommand) <= 2000;
end;

function RdcShellExpandFolder(const AFolder: string): string;
var
  lBuffer: array[0..MAX_PATH * 2] of Char;
  lPath: string;
begin
  lPath := Trim(AFolder);
  if StartsStr('~\', lPath) or StartsStr('~/', lPath) or (lPath = '~') then
    lPath := TPath.Combine(GetEnvironmentVariable('USERPROFILE'), Copy(lPath, 3, MaxInt));
  if (Pos('%', lPath) > 0) and (ExpandEnvironmentStrings(PChar(lPath), lBuffer, Length(lBuffer)) > 0) then
    lPath := lBuffer;
  Result := lPath;
end;

function RdcShellIsValidFolder(const AFolder: string): Boolean;
var
  lPath: string;
begin
  // Never a network path: Windows would connect to it (and send the Windows credentials there) before we can check.
  lPath := RdcShellExpandFolder(AFolder);
  Result := (Length(lPath) >= 3) and CharInSet(lPath[1], ['A'..'Z', 'a'..'z']) and (lPath[2] = ':') and CharInSet(lPath[3], ['\', '/'])
    and (Pos('"', lPath) = 0) and (Pos('\\', Copy(lPath, 3, MaxInt)) = 0) and (Pos('//', lPath) = 0) and RdcShellIsValidCommand(lPath);
end;

function RdcShellApprovalKey(const AShell, ACommand, AFolder: string; AAdmin: Boolean): string;
var
  lText: string;
begin
  lText := LowerCase(Trim(AShell)) + #0 + Trim(ACommand) + #0 + Trim(AFolder);
  // Without AAdmin the key stays what it was, so earlier approvals keep working.
  if AAdmin then
    lText := 'admin' + #0 + lText;
  Result := LowerCase(THashSHA2.GetHashString(lText, THashSHA2.TSHA2Version.SHA256));
end;

function RdcShellCommandLine(const AShell, AApplication, ACommand: string): string;
begin
  if SameText(AShell, cRdcShellCmd) then
  begin
    Result := '"' + AApplication + '"';
    // /s: cmd removes exactly the outer quotes, so the command itself may contain quotes.
    if ACommand <> '' then
      Result := Result + ' /s /k "' + ACommand + '"';
  end
  else
  begin
    Result := '"' + AApplication + '" -NoLogo';
    // -EncodedCommand (UTF-16LE, base64): no quoting problems whatever the command holds; -NoExit keeps the prompt.
    if ACommand <> '' then
      Result := Result + ' -NoExit -EncodedCommand ' + TNetEncoding.Base64String.EncodeBytesToString(TEncoding.Unicode.GetBytes(ACommand)).Replace(#13, '').Replace(#10, '');
  end;
end;

function RdcShellLaunch(const AShell, ACommand, AFolder: string; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
var
  lCommand: string;
begin
  Result := False;
  AError := '';
  ALaunch := Default(TRdcTerminalLaunch);
  ALaunch.Caption := RdcShellCaption(AShell);
  lCommand := Trim(ACommand);
  if not RdcShellIsValidCommand(lCommand) then
  begin
    AError := _('De opdracht bij starten mag maar één regel zijn.');
    Exit;
  end;
  if Trim(AFolder) <> '' then
  begin
    if not RdcShellIsValidFolder(AFolder) then
    begin
      AError := Format(_('Ongeldige startmap: "%s". Alleen een lokaal pad (bijv. C:\Projecten of ~\Documents), geen netwerkpad.'), [AFolder]);
      Exit;
    end;
    ALaunch.Directory := RdcShellExpandFolder(AFolder);
  end;
  ALaunch.Application := ShellApplication(AShell);
  ALaunch.CommandLine := RdcShellCommandLine(AShell, ALaunch.Application, lCommand);
  ALaunch.Key := ALaunch.CommandLine + #0 + ALaunch.Directory;
  if not TFile.Exists(ALaunch.Application) then
  begin
    AError := Format(_('%s is niet gevonden (%s).'), [ALaunch.Caption, ALaunch.Application]);
    Exit;
  end;
  if (ALaunch.Directory <> '') and not TDirectory.Exists(ALaunch.Directory) then
  begin
    AError := Format(_('De startmap bestaat niet: %s'), [ALaunch.Directory]);
    Exit;
  end;
  Result := True;
end;

function OnlyChars(const AText, AAllowed: string): Boolean;
var
  lChar: Char;
begin
  for lChar in AText do
    if Pos(lChar, AAllowed) = 0 then
      Exit(False);
  Result := True;
end;

const
  cAlnum = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

function RdcSshIsValidHost(const AHost: string): Boolean;
begin
  // Host name, IPv4, or IPv6 (with or without brackets). Never an option.
  Result := (AHost <> '') and (Length(AHost) <= 253) and (AHost[1] <> '-') and OnlyChars(AHost, cAlnum + '.-_:[]%');
end;

function RdcSshIsValidUser(const AUser: string): Boolean;
begin
  // Also DOMAIN\user and user@domain (Windows OpenSSH servers).
  Result := (AUser <> '') and (Length(AUser) <= 256) and (AUser[1] <> '-') and OnlyChars(AUser, cAlnum + '.-_@\$');
end;

function RdcSshIsValidJumpHost(const AJump: string): Boolean;
var
  lHost: string;
  lAt: Integer;
  lColon: Integer;
  lPort: Integer;
begin
  Result := False;
  if (AJump = '') or (AJump[1] = '-') then
    Exit;
  lHost := AJump;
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

function RdcSshHostKeyAlias(const AHost: string; APort: Integer): string;
begin
  if (APort = 22) or (APort = 0) then
    Result := LowerCase(Trim(AHost))
  else
    Result := Format('[%s]:%d', [LowerCase(Trim(AHost)), APort]);
end;

function RdcSshIsValidHostKeyAlias(const AAlias: string): Boolean;
var
  lClose: Integer;
  lPort: Integer;
begin
  if AAlias.StartsWith('[') then
  begin
    lClose := Pos(']:', AAlias);
    lPort := StrToIntDef(Copy(AAlias, lClose + 2, MaxInt), 0);
    Result := (lClose > 2) and RdcSshIsValidHost(Copy(AAlias, 2, lClose - 2)) and (lPort >= 1) and (lPort <= 65535);
  end
  else
    Result := RdcSshIsValidHost(AAlias);
end;

function RdcSshExpandPath(const APath: string): string;
begin
  if StartsStr('~\', APath) or StartsStr('~/', APath) then
    Result := TPath.Combine(GetEnvironmentVariable('USERPROFILE'), Copy(APath, 3, MaxInt))
  else
    Result := APath;
end;

function RdcSshIsValidPageantPipe(const APipe: string): Boolean;
const
  cPrefix = '//./pipe/pageant.';
var
  lDot: Integer;
  lHex: string;
  lUser: string;
begin
  Result := False;
  if not StartsStr(cPrefix, APipe) then
    Exit;
  lDot := LastDelimiter('.', APipe);
  lUser := Copy(APipe, Length(cPrefix) + 1, lDot - Length(cPrefix) - 1);
  lHex := Copy(APipe, lDot + 1, MaxInt);
  Result := (lUser <> '') and OnlyChars(lUser, cAlnum + '.-_$') and (Length(lHex) = 64) and OnlyChars(lHex, '0123456789abcdef');
end;

function RdcSshIsValidIdentityPath(const APath: string): Boolean;
var
  lPath: string;
begin
  lPath := RdcSshExpandPath(APath);
  Result := (Length(lPath) >= 4) and CharInSet(lPath[1], ['A'..'Z', 'a'..'z']) and (lPath[2] = ':') and CharInSet(lPath[3], ['\', '/'])
    and (Pos('"', lPath) = 0) and (Pos('\\', Copy(lPath, 3, MaxInt)) = 0) and (Pos('//', lPath) = 0) and (Pos('%', lPath) = 0);
end;

function RdcSshCommandLine(const ASshExe: string; const AOptions: TRdcSshOptions; out ACommandLine, AError: string): Boolean;
var
  lHost: string;
  lPpk: Boolean;
begin
  Result := False;
  ACommandLine := '';
  lHost := Trim(AOptions.Host);
  if not RdcSshIsValidHost(lHost) then
  begin
    AError := Format(_('Ongeldige SSH-host: "%s".'), [lHost]);
    Exit;
  end;
  if (AOptions.Port < 1) or (AOptions.Port > 65535) then
  begin
    AError := Format(_('Ongeldige SSH-poort: %d.'), [AOptions.Port]);
    Exit;
  end;
  if (AOptions.UserName <> '') and not RdcSshIsValidUser(AOptions.UserName) then
  begin
    AError := Format(_('Ongeldige SSH-gebruikersnaam: "%s".'), [AOptions.UserName]);
    Exit;
  end;
  if (AOptions.HostKeyAlias <> '') and not RdcSshIsValidHostKeyAlias(AOptions.HostKeyAlias) then
  begin
    AError := Format(_('Ongeldige SSH-host: "%s".'), [AOptions.HostKeyAlias]);
    Exit;
  end;
  if (AOptions.JumpHost <> '') and not RdcSshIsValidJumpHost(AOptions.JumpHost) then
  begin
    AError := Format(_('Ongeldige jump host: "%s". Gebruik [gebruiker@]host[:poort].'), [AOptions.JumpHost]);
    Exit;
  end;
  if (AOptions.IdentityFile <> '') and not RdcSshIsValidIdentityPath(AOptions.IdentityFile) then
  begin
    AError := Format(_('Ongeldig sleutelbestand: "%s". Alleen een lokaal pad (bijv. C:\... of ~\.ssh\id_ed25519), geen netwerkpad.'), [AOptions.IdentityFile]);
    Exit;
  end;
  lPpk := EndsText('.ppk', AOptions.IdentityFile);
  if lPpk and (AOptions.Agent <> cRdcSshAgentPageant) then
  begin
    AError := Format(_('Sleutelbestand %s is een PuTTY-sleutel (.ppk); de OpenSSH-client kan die niet lezen. Laad hem in Pageant en kies op het tabblad SSH bij Agent "Pageant", of exporteer hem met PuTTYgen (Conversions > Export OpenSSH key (force new file format)) naar bijv. ~\.ssh\<naam> en kies dat bestand.'), [ExtractFileName(AOptions.IdentityFile)]);
    Exit;
  end;
  if AOptions.Agent = cRdcSshAgentPageant then
  begin
    if AOptions.AgentError <> '' then
    begin
      AError := Format(_('Pageant: %s'), [AOptions.AgentError]);
      Exit;
    end;
    if not RdcSshIsValidPageantPipe(AOptions.AgentPipe) then
    begin
      AError := Format(_('Pageant: ongeldige pipe "%s".'), [AOptions.AgentPipe]);
      Exit;
    end;
  end;
  ACommandLine := '"' + ASshExe + '" -p ' + IntToStr(AOptions.Port);
  if AOptions.UserName <> '' then
    ACommandLine := ACommandLine + ' -l ' + AOptions.UserName;
  // A .ppk is never passed to ssh.exe (it cannot read it); with Pageant the key comes from the agent.
  if (AOptions.IdentityFile <> '') and not lPpk then
    ACommandLine := ACommandLine + ' -i "' + RdcSshExpandPath(AOptions.IdentityFile) + '"';
  if AOptions.Agent = cRdcSshAgentPageant then
    ACommandLine := ACommandLine + ' -o IdentityAgent=' + AOptions.AgentPipe
  else if AOptions.Agent = cRdcSshAgentNone then
    ACommandLine := ACommandLine + ' -o IdentityAgent=none';
  if AOptions.JumpHost <> '' then
    ACommandLine := ACommandLine + ' -J ' + AOptions.JumpHost;
  if AOptions.HostKeyAlias <> '' then
    // CheckHostIP=no: do not record the loopback address of the forward in known_hosts. Key checking itself is
    // unchanged (against the alias).
    ACommandLine := ACommandLine + ' -o HostKeyAlias=' + AOptions.HostKeyAlias + ' -o CheckHostIP=no';
  if AOptions.NoForwardings then
    ACommandLine := ACommandLine + ' -o ClearAllForwardings=yes';
  // "--": whatever follows is the destination, never an option.
  ACommandLine := ACommandLine + ' -- ' + lHost;
  AError := '';
  Result := True;
end;

function RdcPsIsValidConfigurationName(const AName: string): Boolean;
begin
  Result := (AName <> '') and (Length(AName) <= 256) and (AName[1] <> '-') and OnlyChars(AName, cAlnum + '.-_');
end;

function PsQuote(const AText: string): string;
begin
  // Single-quoted PowerShell literal: no expansion; a quote (also the typographic ones PowerShell accepts) is doubled.
  Result := '''' + AText.Replace('''', '''''').Replace(#$2018, #$2018#$2018).Replace(#$2019, #$2019#$2019).Replace(#$201A, #$201A#$201A).Replace(#$201B, #$201B#$201B) + '''';
end;

function RdcPsRemotingScript(const AOptions: TRdcPsRemotingOptions; out AScript, AError: string): Boolean;
var
  lAuth: string;
  lHost: string;
  lLines: TStringBuilder;
begin
  Result := False;
  AScript := '';
  lHost := Trim(AOptions.Host);
  if not RdcSshIsValidHost(lHost) then
  begin
    AError := Format(_('Ongeldige host: "%s".'), [lHost]);
    Exit;
  end;
  if (AOptions.Port < 1) or (AOptions.Port > 65535) then
  begin
    AError := Format(_('Ongeldige poort: %d.'), [AOptions.Port]);
    Exit;
  end;
  if SameText(AOptions.Authentication, cRdcPsAuthKerberos) then
    lAuth := 'Kerberos'
  else if SameText(AOptions.Authentication, cRdcPsAuthNegotiate) then
    lAuth := 'Negotiate'
  else if SameText(AOptions.Authentication, cRdcPsAuthDefault) or (AOptions.Authentication = '') then
    lAuth := 'Default'
  else
  begin
    AError := Format(_('Ongeldige authenticatie: "%s". Kies Standaard, Kerberos of Negotiate.'), [AOptions.Authentication]);
    Exit;
  end;
  if (AOptions.UserName <> '') and not RdcSshIsValidUser(AOptions.UserName) then
  begin
    AError := Format(_('Ongeldige gebruikersnaam: "%s".'), [AOptions.UserName]);
    Exit;
  end;
  if (AOptions.ConfigurationName <> '') and not RdcPsIsValidConfigurationName(AOptions.ConfigurationName) then
  begin
    AError := Format(_('Ongeldige sessieconfiguratie: "%s".'), [AOptions.ConfigurationName]);
    Exit;
  end;
  lLines := TStringBuilder.Create;
  try
    lLines.Append('$ErrorActionPreference = ''Stop''').Append(#10);
    lLines.Append('$p = @{ ComputerName = ').Append(PsQuote(lHost)).Append('; Port = ').Append(AOptions.Port).Append('; Authentication = ').Append(PsQuote(lAuth));
    if AOptions.UseSsl then
      lLines.Append('; UseSSL = $true');
    lLines.Append(' }').Append(#10);
    if AOptions.ConfigurationName <> '' then
      lLines.Append('$p.ConfigurationName = ').Append(PsQuote(AOptions.ConfigurationName)).Append(#10);
    lLines.Append('try {').Append(#10);
    // The password goes straight into a SecureString in this process; it is never on a command line or in a file.
    if AOptions.UserName <> '' then
      lLines.Append('  $p.Credential = New-Object System.Management.Automation.PSCredential(').Append(PsQuote(AOptions.UserName))
        .Append(', (Read-Host -AsSecureString ').Append(PsQuote(Format(_('Wachtwoord voor %s op %s'), [AOptions.UserName, lHost]))).Append('))').Append(#10);
    lLines.Append('  Write-Host ').Append(PsQuote(Format(_('Verbinden met %s (PowerShell remoting, %s, poort %d)... Typ exit om de sessie te verlaten.'), [lHost, IfThen(AOptions.UseSsl, 'HTTPS', 'HTTP'), AOptions.Port]))).Append(#10);
    lLines.Append('  Enter-PSSession @p').Append(#10);
    // A failed connect ends the process with an error code: the tab keeps the message (code 0 would close it).
    lLines.Append('} catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }').Append(#10);
    AScript := lLines.ToString;
  finally
    lLines.Free;
  end;
  AError := '';
  Result := True;
end;

function RdcPsRemotingLaunch(const AOptions: TRdcPsRemotingOptions; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
var
  lScript: string;
begin
  ALaunch := Default(TRdcTerminalLaunch);
  ALaunch.Application := ShellApplication(AOptions.Client);
  ALaunch.Caption := 'PowerShell remoting ' + Trim(AOptions.Host);
  Result := RdcPsRemotingScript(AOptions, lScript, AError);
  if not Result then
    Exit;
  // -NoExit: Enter-PSSession takes effect once the script has run and the prompt starts. -NoProfile: the local profile
  // does not matter for a remote session.
  ALaunch.CommandLine := '"' + ALaunch.Application + '" -NoLogo -NoProfile -NoExit -EncodedCommand '
    + TNetEncoding.Base64String.EncodeBytesToString(TEncoding.Unicode.GetBytes(lScript)).Replace(#13, '').Replace(#10, '');
  ALaunch.Key := ALaunch.CommandLine;
  if not TFile.Exists(ALaunch.Application) then
  begin
    AError := Format(_('%s is niet gevonden (%s).'), [RdcShellCaption(AOptions.Client), ALaunch.Application]);
    Exit(False);
  end;
end;

function RdcTerminalExitIsNormal(ARule: TRdcTerminalExitRule; AExitCode: Cardinal): Boolean;
const
  cSshOwnError = 255;
begin
  case ARule of
    terSshStatus:
      Result := AExitCode <> cSshOwnError;
  else
    Result := AExitCode = 0;
  end;
end;

function RdcSshFailureHint(const AOutput: string): string;
begin
  // Most specific first: a refused key file also ends in "Permission denied (publickey)".
  if ContainsText(AOutput, 'UNPROTECTED PRIVATE KEY FILE') or ContainsText(AOutput, 'Bad permissions') then
    Result := _('Tip: ssh weigert het sleutelbestand omdat anderen het kunnen lezen. Zet de rechten op alleen jezelf, SYSTEM en Administrators, bijv.: icacls "<sleutelbestand>" /inheritance:r /grant:r "%USERNAME%:F" /grant:r "SYSTEM:F" /grant:r "*S-1-5-32-544:F", of bewaar de sleutel in %USERPROFILE%\.ssh.')
  else if ContainsText(AOutput, 'invalid format') and ContainsText(AOutput, 'Load key') then
    Result := _('Tip: ssh kan het sleutelbestand niet lezen. Is het een PuTTY-sleutel (.ppk)? Exporteer hem met PuTTYgen (Conversions > Export OpenSSH key (force new file format)) en kies het geëxporteerde bestand op het tabblad SSH.')
  else if ContainsText(AOutput, 'Permission denied (publickey') then
    Result := _('Tip: de server accepteerde geen sleutel. Kies een sleutelbestand op het tabblad SSH (een certificaat ernaast als <sleutel>-cert.pub) of laad de sleutel in de ssh-agent van Windows (ssh-add). Een PuTTY-sleutel (.ppk) eerst exporteren met PuTTYgen.')
  else
    Result := '';
end;

function RdcSshLaunch(const AOptions: TRdcSshOptions; out ALaunch: TRdcTerminalLaunch; out AError: string): Boolean;
var
  lCommandLine: string;
begin
  ALaunch := Default(TRdcTerminalLaunch);
  ALaunch.ExitRule := terSshStatus;
  ALaunch.Application := TPath.Combine(TPath.Combine(System32, 'OpenSSH'), 'ssh.exe');
  if AOptions.UserName <> '' then
    ALaunch.Caption := Format('SSH %s@%s', [AOptions.UserName, Trim(AOptions.Host)])
  else
    ALaunch.Caption := 'SSH ' + Trim(AOptions.Host);
  Result := RdcSshCommandLine(ALaunch.Application, AOptions, lCommandLine, AError);
  if not Result then
    Exit;
  ALaunch.CommandLine := lCommandLine;
  ALaunch.Key := lCommandLine;
  if not TFile.Exists(ALaunch.Application) then
  begin
    AError := _('De OpenSSH-client van Windows is niet geïnstalleerd. Installeer hem via Instellingen > Systeem > Optionele onderdelen > "OpenSSH-client".');
    Exit(False);
  end;
  if (AOptions.IdentityFile <> '') and not TFile.Exists(RdcSshExpandPath(AOptions.IdentityFile)) then
  begin
    AError := Format(_('Sleutelbestand niet gevonden: %s'), [RdcSshExpandPath(AOptions.IdentityFile)]);
    Exit(False);
  end;
end;

end.
