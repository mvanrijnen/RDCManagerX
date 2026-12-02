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
  - Every value comes from a file that may be shared, so it is validated: host, user and jump host only from a safe
    character set and never starting with "-" (no option injection; the host also follows "--"); the identity file
    only as a local absolute path (no UNC path: ssh would open it over SMB and send the Windows credentials there).
}

interface

type
  TRdcTerminalLaunch = record
    /// <summary>Program and arguments; equal keys mean an existing tab can be reused.</summary>
    Key: string;
    /// <summary>For status texts, e.g. "Windows PowerShell" or "SSH admin@srv01".</summary>
    Caption: string;
    Application: string;
    CommandLine: string;
  end;

  TRdcSshOptions = record
    Host: string;
    Port: Integer;
    UserName: string;
    IdentityFile: string;
    JumpHost: string;
  end;

/// <summary>Display name of a shell (cRdcShell* constant).</summary>
function RdcShellCaption(const aShell: string): string;
/// <summary>Local shell; False with aError when it is not installed.</summary>
function RdcShellLaunch(const aShell: string; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
/// <summary>SSH to aOptions.Host; False with aError for an invalid value or a missing OpenSSH client.</summary>
function RdcSshLaunch(const aOptions: TRdcSshOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
/// <summary>The command line only (no file checks); for the tests and RdcSshLaunch.</summary>
function RdcSshCommandLine(const aSshExe: string; const aOptions: TRdcSshOptions; out aCommandLine, aError: string): Boolean;

function RdcSshIsValidHost(const aHost: string): Boolean;
function RdcSshIsValidUser(const aUser: string): Boolean;
/// <summary>[user@]host[:port]</summary>
function RdcSshIsValidJumpHost(const aJump: string): Boolean;
/// <summary>Local absolute path (drive letter), or ~\ for the profile folder; no UNC, no quotes.</summary>
function RdcSshIsValidIdentityPath(const aPath: string): Boolean;
/// <summary>~\ expanded to the profile folder.</summary>
function RdcSshExpandPath(const aPath: string): string;

implementation

uses
  System.IOUtils, System.StrUtils, System.SysUtils,
  RdcmX.Lang, RdcmX.Model;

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

function RdcShellLaunch(const aShell: string; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
begin
  aError := '';
  aLaunch := Default(TRdcTerminalLaunch);
  aLaunch.Caption := RdcShellCaption(aShell);
  if SameText(aShell, cRdcShellCmd) then
  begin
    aLaunch.Application := TPath.Combine(System32, 'cmd.exe');
    aLaunch.CommandLine := '"' + aLaunch.Application + '"';
  end
  else if SameText(aShell, cRdcShellPwsh) then
  begin
    // PowerShell 7 installs per machine under Program Files (MSI and winget).
    aLaunch.Application := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('ProgramFiles'), 'PowerShell'), '7'), 'pwsh.exe');
    aLaunch.CommandLine := '"' + aLaunch.Application + '" -NoLogo';
  end
  else
  begin
    aLaunch.Application := TPath.Combine(TPath.Combine(TPath.Combine(System32, 'WindowsPowerShell'), 'v1.0'), 'powershell.exe');
    aLaunch.CommandLine := '"' + aLaunch.Application + '" -NoLogo';
  end;
  aLaunch.Key := aLaunch.CommandLine;
  Result := TFile.Exists(aLaunch.Application);
  if not Result then
    aError := Format(_('%s is niet gevonden (%s).'), [aLaunch.Caption, aLaunch.Application]);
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
  aCommandLine := '"' + aSshExe + '" -p ' + IntToStr(aOptions.Port);
  if aOptions.UserName <> '' then
    aCommandLine := aCommandLine + ' -l ' + aOptions.UserName;
  if aOptions.IdentityFile <> '' then
    aCommandLine := aCommandLine + ' -i "' + RdcSshExpandPath(aOptions.IdentityFile) + '"';
  if aOptions.JumpHost <> '' then
    aCommandLine := aCommandLine + ' -J ' + aOptions.JumpHost;
  // "--": whatever follows is the destination, never an option.
  aCommandLine := aCommandLine + ' -- ' + lHost;
  aError := '';
  Result := True;
end;

function RdcSshLaunch(const aOptions: TRdcSshOptions; out aLaunch: TRdcTerminalLaunch; out aError: string): Boolean;
var
  lCommandLine: string;
begin
  aLaunch := Default(TRdcTerminalLaunch);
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
