unit RdcmX.Terminal.Session;

{
  TRdcTerminalSession: a local shell (cmd, Windows PowerShell, PowerShell 7) in a session tab.
  - The program runs in a pseudo console (RdcmX.ConPty); xterm.js in a WebView2 (TEdgeBrowser inside the session host)
    draws it. Messages between the two are JSON web messages (see Source\Terminal\terminal.html).
  - The page is built from resources and loaded with NavigateToString. Every other navigation, new windows, dev tools,
    the context menu, zoom, browser shortcut keys and host objects are off: the page is only the terminal.
  - The shell starts once the page reports its size ("ready"); resize messages go to ResizePseudoConsole.
  - Clipboard: Ctrl+Shift+C/V in the page ask RDCManagerX (the page has no clipboard access).
  - The shell exits with code 0: a normal end (the tab closes). Another code: the terminal stays visible with a
    closing line, and the tab stays open.
  - The program is started by full path from the Windows folder or Program Files, never through the search path.
}

interface

uses
  Winapi.Windows,
  System.Classes, System.SysUtils,
  Vcl.Controls, Vcl.Edge,
  RdcmX.ConPty, RdcmX.SessionBase;

type
  TRdcTerminalSession = class(TRdcSession)
  private
    FBrowser: TEdgeBrowser;
    FPty: TRdcPseudoConsole;
    FShell: string;
    FCaption: string;
    FPageLoading: Boolean;
    FPageReady: Boolean;
    FCols: Integer;
    FRows: Integer;
    procedure BrowserCreated(aSender: TCustomEdgeBrowser; aResult: HRESULT);
    procedure BrowserNavigationStarting(aSender: TCustomEdgeBrowser; aArgs: TNavigationStartingEventArgs);
    procedure BrowserNewWindow(aSender: TCustomEdgeBrowser; aArgs: TNewWindowRequestedEventArgs);
    procedure BrowserMessage(aSender: TCustomEdgeBrowser; aArgs: TWebMessageReceivedEventArgs);
    procedure ConfigureBrowser;
    procedure Fail(const aError: string);
    procedure HandleMessage(const aJson: string);
    procedure PostJson(const aJson: string);
    procedure PtyOutput(aSender: TObject; const aData: TBytes);
    procedure PtyExit(aSender: TObject; aExitCode: Cardinal);
    procedure SetState(aState: TRdcSessionState);
    procedure StartShell;
    procedure WriteLine(const aText: string);
  public
    /// <summary>aShell: cRdcShellCmd, cRdcShellPowerShell or cRdcShellPwsh; aCaption for status texts.</summary>
    constructor Create(aParent: TWinControl; const aShell, aCaption: string);
    destructor Destroy; override;
    procedure Connect; override;
    procedure Disconnect; override;
    procedure BeginPrepare(const aText: string); override;
    procedure PrepareFailed(const aError: string); override;
    function InputWindow: HWND; override;
    property Shell: string read FShell;
  end;

/// <summary>Full path and command line of a local shell; False with aError when it is not installed.</summary>
function RdcShellCommand(const aShell: string; out aApplication, aCommandLine, aError: string): Boolean;
/// <summary>Display name of a shell (cRdcShell* constant).</summary>
function RdcShellCaption(const aShell: string): string;

implementation

uses
  Winapi.ActiveX, Winapi.WebView2,
  System.IOUtils, System.JSON, System.NetEncoding,
  Vcl.Clipbrd,
  RdcmX.Lang, RdcmX.Log, RdcmX.Model, RdcmX.WebView2;

function RdcShellCaption(const aShell: string): string;
begin
  if SameText(aShell, cRdcShellCmd) then
    Result := _('Opdrachtprompt (cmd)')
  else if SameText(aShell, cRdcShellPwsh) then
    Result := 'PowerShell 7 (pwsh)'
  else
    Result := 'Windows PowerShell';
end;

function RdcShellCommand(const aShell: string; out aApplication, aCommandLine, aError: string): Boolean;
var
  lSystem: string;
begin
  aError := '';
  lSystem := TPath.Combine(GetEnvironmentVariable('SystemRoot'), 'System32');
  if SameText(aShell, cRdcShellCmd) then
  begin
    aApplication := TPath.Combine(lSystem, 'cmd.exe');
    aCommandLine := '"' + aApplication + '"';
  end
  else if SameText(aShell, cRdcShellPwsh) then
  begin
    // PowerShell 7 installs per machine under Program Files (MSI and winget).
    aApplication := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('ProgramFiles'), 'PowerShell'), '7'), 'pwsh.exe');
    aCommandLine := '"' + aApplication + '" -NoLogo';
  end
  else
  begin
    aApplication := TPath.Combine(TPath.Combine(TPath.Combine(lSystem, 'WindowsPowerShell'), 'v1.0'), 'powershell.exe');
    aCommandLine := '"' + aApplication + '" -NoLogo';
  end;
  Result := TFile.Exists(aApplication);
  if not Result then
    aError := Format(_('%s is niet gevonden (%s).'), [RdcShellCaption(aShell), aApplication]);
end;

{ TRdcTerminalSession }

constructor TRdcTerminalSession.Create(aParent: TWinControl; const aShell, aCaption: string);
begin
  inherited Create;
  FShell := aShell;
  FCaption := aCaption;
  CreateHost(aParent);
end;

destructor TRdcTerminalSession.Destroy;
begin
  FreeAndNil(FPty);
  // The browser lives in the host, which the base class frees.
  inherited Destroy;
end;

procedure TRdcTerminalSession.SetState(aState: TRdcSessionState);
begin
  if FState = aState then
    Exit;
  FState := aState;
  Log('Status: ' + cRdcSessionStateNames[aState]);
  if Assigned(FOnStateChanged) then
    FOnStateChanged(Self);
end;

procedure TRdcTerminalSession.Fail(const aError: string);
begin
  FreeAndNil(FPty);
  FLastError := aError;
  Log('Fout: ' + aError);
  if FBrowser <> nil then
    FBrowser.Visible := False;
  FHost.StatusText := aError;
  SetState(rssDisconnected);
end;

procedure TRdcTerminalSession.BeginPrepare(const aText: string);
begin
  FLastError := '';
  FHost.StatusText := aText;
  SetState(rssConnecting);
end;

procedure TRdcTerminalSession.PrepareFailed(const aError: string);
begin
  Fail(aError);
end;

procedure TRdcTerminalSession.Connect;
var
  lError: string;
begin
  if FState in [rssConnecting, rssConnected, rssLoggedIn] then
    Exit;
  FLastError := '';
  FHost.StatusText := Format(_('%s wordt gestart...'), [RdcShellCaption(FShell)]);
  SetState(rssConnecting);
  if not RdcConPtyAvailable then
  begin
    Fail(_('Terminaltabbladen vragen Windows 10 versie 1809 of nieuwer.'));
    Exit;
  end;
  if not RdcEnsureWebView2(lError) then
  begin
    Fail(Format(_('WebView2 is niet beschikbaar: %s'), [lError]));
    Exit;
  end;
  if FBrowser = nil then
  begin
    FBrowser := TEdgeBrowser.Create(FHost);
    FBrowser.Parent := FHost;
    FBrowser.Align := alClient;
    FBrowser.UserDataFolder := RdcWebView2UserDataFolder;
    FBrowser.OnCreateWebViewCompleted := BrowserCreated;
    FBrowser.OnNavigationStarting := BrowserNavigationStarting;
    FBrowser.OnNewWindowRequested := BrowserNewWindow;
    FBrowser.OnWebMessageReceived := BrowserMessage;
    FBrowser.CreateWebView;
    Exit; // BrowserCreated loads the page; its "ready" starts the shell
  end;
  FBrowser.Visible := True;
  if FPageReady then
  begin
    // Reconnect in the same tab: clear the screen and start the shell again.
    PostJson('{"t":"reset"}');
    StartShell;
  end;
end;

procedure TRdcTerminalSession.BrowserCreated(aSender: TCustomEdgeBrowser; aResult: HRESULT);
begin
  if Failed(aResult) then
  begin
    Fail(Format(_('WebView2 kon niet starten (%s). Is de WebView2 Runtime geïnstalleerd?'), [SysErrorMessage(Cardinal(aResult))]));
    Exit;
  end;
  ConfigureBrowser;
  FPageLoading := True;
  FBrowser.NavigateToString(RdcTerminalPageHtml);
end;

procedure TRdcTerminalSession.ConfigureBrowser;
var
  lSettings3: ICoreWebView2Settings3;
begin
  FBrowser.DevToolsEnabled := False;
  FBrowser.DefaultContextMenusEnabled := False;
  FBrowser.StatusBarEnabled := False;
  FBrowser.ZoomControlEnabled := False;
  FBrowser.BuiltInErrorPageEnabled := False;
  FBrowser.WebMessageEnabled := True;
  if FBrowser.SettingsInterface <> nil then
  begin
    FBrowser.SettingsInterface.Set_AreHostObjectsAllowed(0);
    FBrowser.SettingsInterface.Set_AreDefaultScriptDialogsEnabled(0);
    // Ctrl+F, Ctrl+P, F5, Ctrl+R and the like go to the shell, not to the browser.
    if Supports(FBrowser.SettingsInterface, ICoreWebView2Settings3, lSettings3) then
      lSettings3.Set_AreBrowserAcceleratorKeysEnabled(0);
  end;
end;

procedure TRdcTerminalSession.BrowserNavigationStarting(aSender: TCustomEdgeBrowser; aArgs: TNavigationStartingEventArgs);
begin
  // Only our own page (NavigateToString); links, drops and scripts may not navigate anywhere.
  if FPageLoading then
    FPageLoading := False
  else
  begin
    aArgs.ArgsInterface.Set_Cancel(1);
    TRdcLog.Write(FCaption + ': navigatie in de terminal geweigerd');
  end;
end;

procedure TRdcTerminalSession.BrowserNewWindow(aSender: TCustomEdgeBrowser; aArgs: TNewWindowRequestedEventArgs);
begin
  aArgs.ArgsInterface.Set_Handled(1); // no window
end;

procedure TRdcTerminalSession.BrowserMessage(aSender: TCustomEdgeBrowser; aArgs: TWebMessageReceivedEventArgs);
var
  lText: PWideChar;
begin
  lText := nil;
  if Succeeded(aArgs.ArgsInterface.Get_webMessageAsJson(lText)) and (lText <> nil) then
    try
      HandleMessage(lText);
    finally
      CoTaskMemFree(lText);
    end;
end;

procedure TRdcTerminalSession.HandleMessage(const aJson: string);
var
  lKind: string;
  lMessage: TJSONObject;
  lText: string;
  lValue: TJSONValue;
begin
  lValue := TJSONObject.ParseJSONValue(aJson);
  try
    if not (lValue is TJSONObject) then
      Exit;
    lMessage := TJSONObject(lValue);
    lKind := lMessage.GetValue<string>('t', '');
    if lKind = 'in' then
    begin
      if FPty <> nil then
        FPty.Write(lMessage.GetValue<string>('d', ''));
    end
    else if (lKind = 'ready') or (lKind = 'resize') then
    begin
      FCols := lMessage.GetValue<Integer>('cols', 80);
      FRows := lMessage.GetValue<Integer>('rows', 25);
      if lKind = 'ready' then
      begin
        FPageReady := True;
        if FState = rssConnecting then
          StartShell;
      end
      else if FPty <> nil then
        FPty.Resize(FCols, FRows);
    end
    else if lKind = 'copy' then
    begin
      lText := lMessage.GetValue<string>('d', '');
      if lText <> '' then
        Clipboard.AsText := lText;
    end
    else if lKind = 'paste' then
    begin
      if Clipboard.HasFormat(CF_UNICODETEXT) then
      begin
        lMessage := TJSONObject.Create;
        try
          lMessage.AddPair('t', 'paste');
          lMessage.AddPair('d', Clipboard.AsText);
          PostJson(lMessage.ToJSON);
        finally
          lMessage.Free;
        end;
      end;
    end;
  finally
    lValue.Free;
  end;
end;

procedure TRdcTerminalSession.StartShell;
var
  lApplication: string;
  lCommandLine: string;
  lError: string;
begin
  FreeAndNil(FPty);
  if not RdcShellCommand(FShell, lApplication, lCommandLine, lError) then
  begin
    Fail(lError);
    Exit;
  end;
  FPty := TRdcPseudoConsole.Create;
  FPty.OnOutput := PtyOutput;
  FPty.OnExit := PtyExit;
  if not FPty.Start(lApplication, lCommandLine, GetEnvironmentVariable('USERPROFILE'), FCols, FRows, lError) then
  begin
    Fail(Format(_('%s kon niet worden gestart: %s'), [RdcShellCaption(FShell), lError]));
    Exit;
  end;
  Log('Gestart: ' + lApplication);
  FHost.StatusText := '';
  FBrowser.Visible := True;
  SetState(rssLoggedIn);
  // Like the RDP control after logon: the new session takes the keyboard (only when its tab is showing).
  if FHost.Showing and FBrowser.CanFocus then
    FBrowser.SetFocus;
  PostJson('{"t":"focus"}');
end;

procedure TRdcTerminalSession.PostJson(const aJson: string);
begin
  if (FBrowser <> nil) and (FBrowser.DefaultInterface <> nil) then
    FBrowser.DefaultInterface.PostWebMessageAsJson(PChar(aJson));
end;

procedure TRdcTerminalSession.PtyOutput(aSender: TObject; const aData: TBytes);
var
  lEncoding: TBase64Encoding;
begin
  lEncoding := TBase64Encoding.Create(0); // no line breaks
  try
    // Base64 is plain JSON-safe text, so it can be put in the message as is.
    PostJson('{"t":"out","d":"' + lEncoding.EncodeBytesToString(aData) + '"}');
  finally
    lEncoding.Free;
  end;
end;

procedure TRdcTerminalSession.WriteLine(const aText: string);
var
  lBytes: TBytes;
begin
  lBytes := TEncoding.UTF8.GetBytes(#13#10 + aText + #13#10);
  PtyOutput(Self, lBytes);
end;

procedure TRdcTerminalSession.PtyExit(aSender: TObject; aExitCode: Cardinal);
begin
  Log(Format('Afgesloten met code %d', [aExitCode]));
  if aExitCode <> 0 then
  begin
    // Keep the output visible: the tab stays open with the reason.
    FLastError := Format(_('%s is afgesloten met code %d.'), [RdcShellCaption(FShell), aExitCode]);
    WriteLine('[' + FLastError + ']');
  end;
  FHost.StatusText := Format(_('%s is afgesloten.'), [RdcShellCaption(FShell)]);
  SetState(rssDisconnected);
end;

procedure TRdcTerminalSession.Disconnect;
begin
  if FState = rssDisconnected then
    Exit;
  SetState(rssDisconnecting);
  FreeAndNil(FPty);
  FLastError := '';
  FHost.StatusText := _('Niet verbonden');
  SetState(rssDisconnected);
end;

function TRdcTerminalSession.InputWindow: HWND;
begin
  if (FBrowser <> nil) and FBrowser.HandleAllocated and FBrowser.Visible then
    Result := FBrowser.Handle
  else
    Result := 0;
end;

end.
