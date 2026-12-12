unit RdcmX.Terminal.Session;

{
  TRdcTerminalSession: a console program in a session tab: a local shell (cmd, Windows PowerShell, PowerShell 7) or
  ssh.exe. What it starts comes from RdcmX.Terminal.Commands (TRdcTerminalLaunch).
  - The program runs in a pseudo console (RdcmX.ConPty); xterm.js in a WebView2 (TEdgeBrowser inside the session host)
    draws it. Messages between the two are JSON web messages (see Source\Terminal\terminal.html).
  - The page is built from resources and loaded with NavigateToString. Every other navigation, new windows, dev tools,
    the context menu, zoom, browser shortcut keys and host objects are off: the page is only the terminal.
  - The shell starts once the page reports its size ("ready"); resize messages go to ResizePseudoConsole.
  - Clipboard (like Windows Terminal): Ctrl+C with a selection, Ctrl+Shift+C or Ctrl+Insert copies; Ctrl+V,
    Ctrl+Shift+V or Shift+Insert pastes; right-click copies a selection, otherwise pastes. The page asks
    RDCManagerX for both (it has no clipboard access); a clipboard held open by another program is retried briefly.
  - A normal end (code 0; for SSH every code except 255, see TRdcTerminalExitRule) closes the tab. Another code:
    the terminal stays visible with a closing line, and the tab stays open. A failed ssh run also gets a hint for
    known causes (no key accepted, key file readable by others, unreadable key such as .ppk), found in the last
    output that is kept in memory only.
  - The program is started by full path (System32, Program Files), never through the search path.
}

interface

uses
  Winapi.Windows,
  System.Classes, System.SysUtils,
  Vcl.Controls, Vcl.Edge,
  RdcmX.ConPty, RdcmX.SessionBase, RdcmX.Terminal.Commands;

type
  TRdcTerminalSession = class(TRdcSession)
  private
    FBrowser: TEdgeBrowser;
    FPty: TRdcPseudoConsole;
    FLaunch: TRdcTerminalLaunch;
    FPageLoading: Boolean;
    FPageReady: Boolean;
    FCols: Integer;
    FRows: Integer;
    /// <summary>Last output of an ssh tab, only in memory, to explain a failed run (RdcSshFailureHint); never logged.</summary>
    FOutputTail: string;
    FOnProcessCreated: TRdcPtyProcessCreated;
    /// <summary>BeginPrepare ran (a route opens): Connect may follow while the state is already connecting.</summary>
    FPreparing: Boolean;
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
    constructor Create(aParent: TWinControl; const aLaunch: TRdcTerminalLaunch);
    destructor Destroy; override;
    procedure Connect; override;
    procedure Disconnect; override;
    procedure BeginPrepare(const aText: string); override;
    procedure PrepareFailed(const aError: string); override;
    function InputWindow: HWND; override;
    /// <summary>Replaces what the tab starts (same key), e.g. once a route's forward is known.</summary>
    procedure SetLaunch(const aLaunch: TRdcTerminalLaunch);
    /// <summary>What this tab starts; a connect with another key needs a new session.</summary>
    property LaunchKey: string read FLaunch.Key;
    /// <summary>Passed to the pseudo console: the program starts suspended until this allowed it (route forward).</summary>
    property OnProcessCreated: TRdcPtyProcessCreated read FOnProcessCreated write FOnProcessCreated;
  end;

implementation

uses
  Winapi.ActiveX, Winapi.WebView2,
  System.JSON, System.NetEncoding,
  Vcl.Clipbrd,
  mvr.Core.Lang,
  RdcmX.WebView2;

const
  // Another program (rdpclip, a clipboard manager) may hold the clipboard open for a moment.
  cClipboardTries = 5;
  cClipboardRetryMs = 20;
  // Enough for ssh's last error lines; older output is dropped.
  cOutputTailChars = 4096;

function ClipboardSetText(const aText: string): Boolean;
var
  lTry: Integer;
begin
  for lTry := 1 to cClipboardTries do
    try
      Clipboard.AsText := aText;
      Exit(True);
    except
      on EClipboardException do
        Sleep(cClipboardRetryMs);
    end;
  Result := False;
end;

function ClipboardGetText(out aText: string): Boolean;
var
  lTry: Integer;
begin
  aText := '';
  for lTry := 1 to cClipboardTries do
    try
      if not Clipboard.HasFormat(CF_UNICODETEXT) then
        Exit(False);
      aText := Clipboard.AsText;
      Exit(True);
    except
      on EClipboardException do
        Sleep(cClipboardRetryMs);
    end;
  Result := False;
end;

{ TRdcTerminalSession }

constructor TRdcTerminalSession.Create(aParent: TWinControl; const aLaunch: TRdcTerminalLaunch);
begin
  inherited Create;
  FLaunch := aLaunch;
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
  FPreparing := True;
  SetState(rssConnecting);
end;

procedure TRdcTerminalSession.PrepareFailed(const aError: string);
begin
  FPreparing := False;
  Fail(aError);
end;

procedure TRdcTerminalSession.Connect;
var
  lError: string;
begin
  if (FState in [rssConnecting, rssConnected, rssLoggedIn]) and not FPreparing then
    Exit;
  FPreparing := False;
  FLastError := '';
  FHost.StatusText := Format(_('%s wordt gestart...'), [FLaunch.Caption]);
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
    Log('navigatie in de terminal geweigerd');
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
        ClipboardSetText(lText);
    end
    else if lKind = 'paste' then
    begin
      if ClipboardGetText(lText) and (lText <> '') then
      begin
        lMessage := TJSONObject.Create;
        try
          lMessage.AddPair('t', 'paste');
          lMessage.AddPair('d', lText);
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
  lDirectory: string;
  lError: string;
begin
  FreeAndNil(FPty);
  FPty := TRdcPseudoConsole.Create;
  FPty.OnOutput := PtyOutput;
  FPty.OnExit := PtyExit;
  FPty.OnProcessCreated := FOnProcessCreated;
  FOutputTail := '';
  if FLaunch.Directory <> '' then
    lDirectory := FLaunch.Directory
  else
    lDirectory := GetEnvironmentVariable('USERPROFILE');
  if not FPty.Start(FLaunch.Application, FLaunch.CommandLine, lDirectory, FCols, FRows, lError) then
  begin
    Fail(Format(_('%s kon niet worden gestart: %s'), [FLaunch.Caption, lError]));
    Exit;
  end;
  // The program only: the command line may hold a user name, the log does not need it.
  Log('Gestart: ' + FLaunch.Application);
  FHost.StatusText := '';
  FBrowser.Visible := True;
  SetState(rssLoggedIn);
  // Like the RDP control after logon: the new session takes the keyboard (only when its tab is showing).
  if FHost.Showing and FBrowser.CanFocus then
    FBrowser.SetFocus;
  PostJson('{"t":"focus"}');
end;

procedure TRdcTerminalSession.SetLaunch(const aLaunch: TRdcTerminalLaunch);
begin
  FLaunch := aLaunch;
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
  if FLaunch.ExitRule = terSshStatus then
  begin
    FOutputTail := FOutputTail + TEncoding.UTF8.GetString(aData);
    if Length(FOutputTail) > cOutputTailChars then
      FOutputTail := Copy(FOutputTail, Length(FOutputTail) - cOutputTailChars + 1, cOutputTailChars);
  end;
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
var
  lHint: string;
begin
  Log(Format('Afgesloten met code %d', [aExitCode]));
  if not RdcTerminalExitIsNormal(FLaunch.ExitRule, aExitCode) then
  begin
    // Keep the output visible: the tab stays open with the reason.
    FLastError := Format(_('%s is afgesloten met code %d.'), [FLaunch.Caption, aExitCode]);
    WriteLine('[' + FLastError + ']');
    if FLaunch.ExitRule = terSshStatus then
    begin
      lHint := RdcSshFailureHint(FOutputTail);
      if lHint <> '' then
        WriteLine(lHint);
    end;
  end;
  FOutputTail := '';
  FHost.StatusText := Format(_('%s is afgesloten.'), [FLaunch.Caption]);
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
