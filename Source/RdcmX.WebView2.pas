unit RdcmX.WebView2;

{
  WebView2 for the terminal tabs.
  - The loader (WebView2Loader.dll, Microsoft, signed) is embedded in the exe and pinned by SHA-256
    (mvr.Win.PinnedDll). Winapi.EdgeUtils would otherwise LoadLibrary('WebView2Loader.dll') by name, which mvr.Win.DllSearch
    restricts to System32 (where it is not) and which would be DLL planting next to the exe. The pinned module is
    loaded first; SetWebView2Path then points Winapi.EdgeUtils to the same full path, so its LoadLibrary returns the
    module already loaded.
  - The loader starts the Evergreen WebView2 Runtime that Windows 11 ships (Edge); without it the terminal is not
    available and the tab says so.
  - The terminal page (Source\Terminal\terminal.html with xterm.js inlined) is built from resources: nothing on disk,
    no network (CSP default-src 'none').
}

interface

/// <summary>Loads the pinned WebView2 loader once. False with AError when it cannot be used.</summary>
function RdcEnsureWebView2(out AError: string): Boolean;
/// <summary>User data folder of the terminal WebView2 (%LOCALAPPDATA%\RDCManagerX\WebView2).</summary>
function RdcWebView2UserDataFolder: string;
/// <summary>The terminal page with xterm.js, its stylesheet and the fit add-on inlined.</summary>
function RdcTerminalPageHtml: string;

implementation

uses
  Winapi.EdgeUtils, Winapi.Windows,
  System.Classes, System.IOUtils, System.SyncObjs, System.SysUtils,
  mvr.Win.PinnedDll,
  RdcmX.AdminShell, RdcmX.Log;

const
  // SHA-256 of Source\Terminal\WebView2Loader.dll (Microsoft.Web.WebView2 1.0.4370.26, runtimes\win-x64\native).
  // Update together with the file; see Source\Terminal\README.md.
  cWebView2LoaderSha256 = '37996d81f0f3a13e93549f74f722fce25d70b00e93e4a470c34b75d7231bfd1d';

var
  GLock: TCriticalSection;
  GLoaded: Boolean;
  GAvailable: Boolean;
  GError: string;

function RdcEnsureWebView2(out AError: string): Boolean;
var
  lModule: HMODULE;
  lPath: string;
  lSpec: TPinnedDllSpec;
begin
  GLock.Enter;
  try
    if not GLoaded then
    begin
      GLoaded := True;
      lSpec := Default(TPinnedDllSpec);
      lSpec.Resource := 'WEBVIEW2LOADER';
      lSpec.BaseName := 'WebView2Loader';
      lSpec.Sha256 := cWebView2LoaderSha256;
      lSpec.AppName := 'RDCManagerX';
      lModule := TPinnedDll.Load(lSpec, lPath, GError);
      GAvailable := lModule <> 0;
      if GAvailable then
      begin
        SetWebView2Path(lPath);
        TRdcLog.Write('WebView2Loader geladen: ' + lPath);
      end
      else
        TRdcLog.Write('WebView2Loader niet geladen: ' + GError);
    end;
    AError := GError;
    Result := GAvailable;
  finally
    GLock.Leave;
  end;
end;

function RdcWebView2UserDataFolder: string;
begin
  // WebView2 refuses a user data folder that a process with another elevation uses at the same time (an elevated
  // administrator shell next to the normal RDCManagerX), so an elevated process has its own.
  if RdcIsProcessElevated then
    Result := TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'WebView2Admin')
  else
    Result := TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'WebView2');
end;

function ResourceText(const AName: string): string;
var
  lBytes: TBytes;
  lStream: TResourceStream;
begin
  lStream := TResourceStream.Create(HInstance, AName, RT_RCDATA);
  try
    SetLength(lBytes, lStream.Size);
    if Length(lBytes) > 0 then
      lStream.ReadBuffer(lBytes[0], Length(lBytes));
  finally
    lStream.Free;
  end;
  Result := TEncoding.UTF8.GetString(lBytes);
  // A BOM would end up in the middle of the page.
  if (Result <> '') and (Result[1] = #$FEFF) then
    Delete(Result, 1, 1);
end;

function RdcTerminalPageHtml: string;
begin
  Result := ResourceText('TERMINAL_HTML');
  // Plain replacements of the markers: the inlined files contain no "</script" or "</style" (checked when updating
  // them, see Source\Terminal\README.md).
  // The large file last, so its text is never searched for the other markers.
  Result := StringReplace(Result, '/*XTERM_CSS*/', ResourceText('TERMINAL_XTERM_CSS'), []);
  Result := StringReplace(Result, '/*FIT_JS*/', ResourceText('TERMINAL_FIT_JS'), []);
  Result := StringReplace(Result, '/*XTERM_JS*/', ResourceText('TERMINAL_XTERM_JS'), []);
end;

initialization
  GLock := TCriticalSection.Create;

finalization
  FreeAndNil(GLock);

end.
