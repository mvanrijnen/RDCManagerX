unit RdcmX.AdminShell;

{
  Local shells "as administrator" (user decision 2026-12-08, variant B): RDCManagerX itself stays unelevated; a shell
  marked RunAsAdmin starts a second RDCManagerX through UAC (ShellExecuteEx, verb runas) that shows only that one
  shell in a window of its own (RdcmX.UI.AdminShell). Open RDP sessions are never touched.

  - The elevated instance gets the shell, start command and folder on its command line (/adminshell:<base64url JSON>)
    and validates them again (RdcShellLaunch): it never trusts what it was given.
  - It loads no files, no vault and no settings besides theme and language.
  - Every start shows a UAC prompt; when RDCManagerX already runs elevated the shell simply opens in a tab.
  - A RunAsAdmin shell from a file needs approval on this PC (RdcShellApprovalKey with AAdmin), like a start command.
  - WebView2 refuses a user data folder that an unelevated process uses at the same time, so an elevated process uses
    its own folder (RdcmX.WebView2).
  No VCL: tested in Tests\RdcmX.Tests.Terminal.pas.
}

interface

type
  TRdcAdminShellRequest = record
    Shell: string;
    Command: string;
    /// <summary>Expanded start folder; empty = the profile folder.</summary>
    Folder: string;
    /// <summary>Caption of the server in the tree, for the window title.</summary>
    Caption: string;
  end;

const
  cRdcAdminShellSwitch = '/adminshell:';

/// <summary>True when this process runs with an elevated (administrator) token.</summary>
function RdcIsProcessElevated: Boolean;
/// <summary>The command-line argument for the elevated instance.</summary>
function RdcAdminShellArgument(const ARequest: TRdcAdminShellRequest): string;
/// <summary>Reads an argument made by RdcAdminShellArgument; False when it is not one or is damaged.</summary>
function RdcParseAdminShellArgument(const AArgument: string; out ARequest: TRdcAdminShellRequest): Boolean;
/// <summary>The request on this process's command line, if any.</summary>
function RdcAdminShellRequested(out ARequest: TRdcAdminShellRequest): Boolean;
/// <summary>Starts this exe elevated for ARequest (UAC prompt, owned by AOwnerWindow). False with AError on failure;
/// AError is empty when the user said No to the UAC prompt.</summary>
function RdcStartAdminShell(const ARequest: TRdcAdminShellRequest; AOwnerWindow: THandle; out AError: string): Boolean;

implementation

uses
  Winapi.ShellAPI, Winapi.Windows,
  System.JSON, System.NetEncoding, System.SysUtils,
  mvr.Core.Lang;

function RdcIsProcessElevated: Boolean;
var
  lElevation: TOKEN_ELEVATION;
  lSize: DWORD;
  lToken: THandle;
begin
  Result := False;
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, lToken) then
    Exit;
  try
    lSize := 0;
    if GetTokenInformation(lToken, TokenElevation, @lElevation, SizeOf(lElevation), lSize) then
      Result := lElevation.TokenIsElevated <> 0;
  finally
    CloseHandle(lToken);
  end;
end;

function RdcAdminShellArgument(const ARequest: TRdcAdminShellRequest): string;
var
  lJson: TJSONObject;
begin
  lJson := TJSONObject.Create;
  try
    lJson.AddPair('shell', ARequest.Shell);
    lJson.AddPair('command', ARequest.Command);
    lJson.AddPair('folder', ARequest.Folder);
    lJson.AddPair('caption', ARequest.Caption);
    // base64url: no spaces, quotes or slashes, so the value survives the command line as one argument.
    Result := cRdcAdminShellSwitch + TNetEncoding.Base64URL.EncodeBytesToString(TEncoding.UTF8.GetBytes(lJson.ToJSON));
  finally
    lJson.Free;
  end;
end;

function RdcParseAdminShellArgument(const AArgument: string; out ARequest: TRdcAdminShellRequest): Boolean;
var
  lJson: TJSONValue;
  lText: string;
begin
  Result := False;
  ARequest := Default(TRdcAdminShellRequest);
  if not SameText(Copy(AArgument, 1, Length(cRdcAdminShellSwitch)), cRdcAdminShellSwitch) then
    Exit;
  lText := Copy(AArgument, Length(cRdcAdminShellSwitch) + 1, MaxInt);
  if (lText = '') or (Length(lText) > 16000) then
    Exit;
  try
    lJson := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(TNetEncoding.Base64URL.DecodeStringToBytes(lText)));
  except
    Exit;
  end;
  try
    if not (lJson is TJSONObject) then
      Exit;
    ARequest.Shell := TJSONObject(lJson).GetValue<string>('shell', '');
    ARequest.Command := TJSONObject(lJson).GetValue<string>('command', '');
    ARequest.Folder := TJSONObject(lJson).GetValue<string>('folder', '');
    ARequest.Caption := TJSONObject(lJson).GetValue<string>('caption', '');
    Result := ARequest.Shell <> '';
  finally
    lJson.Free;
  end;
end;

function RdcAdminShellRequested(out ARequest: TRdcAdminShellRequest): Boolean;
var
  lIndex: Integer;
begin
  for lIndex := 1 to ParamCount do
    if RdcParseAdminShellArgument(ParamStr(lIndex), ARequest) then
      Exit(True);
  ARequest := Default(TRdcAdminShellRequest);
  Result := False;
end;

function RdcStartAdminShell(const ARequest: TRdcAdminShellRequest; AOwnerWindow: THandle; out AError: string): Boolean;
var
  lCode: DWORD;
  lExe: string;
  lInfo: TShellExecuteInfo;
  lParameters: string;
begin
  AError := '';
  lExe := ParamStr(0);
  lParameters := RdcAdminShellArgument(ARequest);
  FillChar(lInfo, SizeOf(lInfo), 0);
  lInfo.cbSize := SizeOf(lInfo);
  lInfo.fMask := SEE_MASK_NOASYNC or SEE_MASK_FLAG_NO_UI;
  lInfo.Wnd := AOwnerWindow;
  lInfo.lpVerb := 'runas';
  lInfo.lpFile := PChar(lExe);
  lInfo.lpParameters := PChar(lParameters);
  lInfo.nShow := SW_SHOWNORMAL;
  Result := ShellExecuteEx(@lInfo);
  if Result then
    Exit;
  lCode := GetLastError;
  if lCode <> ERROR_CANCELLED then
    AError := Format(_('Starten als administrator is mislukt: %s'), [SysErrorMessage(lCode)]);
end;

end.
