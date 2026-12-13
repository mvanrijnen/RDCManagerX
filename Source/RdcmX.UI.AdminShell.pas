unit RdcmX.UI.AdminShell;

{
  The window of an elevated RDCManagerX started for one local shell "as administrator" (RdcmX.AdminShell): it holds
  only that shell's terminal (TRdcTerminalSession) and closes when the shell ends normally. After an error it stays
  open with the message. No files, no vault, no RDP.
  - The request from the command line is validated again (RdcShellLaunch) before anything starts.
  - The title starts with "Administrator:" like an elevated console window.
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.SysUtils,
  Vcl.Controls, Vcl.Forms,
  RdcmX.AdminShell, RdcmX.SessionBase, RdcmX.Terminal.Session;

const
  WM_RDC_START_SHELL = WM_USER + 301;

type
  TfrmAdminShell = class(TForm)
  private
    FRequest: TRdcAdminShellRequest;
    FSession: TRdcTerminalSession;
    FStarted: Boolean;
    procedure FormActivated(ASender: TObject);
    procedure FormShown(ASender: TObject);
    procedure FocusTerminal;
    procedure SessionStateChanged(ASender: TObject);
    procedure StartShell;
    procedure WMStartShell(var AMessage: TMessage); message WM_RDC_START_SHELL;
  public
    /// <summary>Without a DFM: the window is built in code.</summary>
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

/// <summary>Runs the elevated window when this process was started for an administrator shell; False otherwise.</summary>
function RdcRunAdminShellIfRequested: Boolean;

implementation

uses
  mvr.Core.Lang,
  RdcmX.Terminal.Commands;

function RdcRunAdminShellIfRequested: Boolean;
var
  lForm: TfrmAdminShell;
  lRequest: TRdcAdminShellRequest;
begin
  Result := RdcAdminShellRequested(lRequest);
  if not Result then
    Exit;
  Application.CreateForm(TfrmAdminShell, lForm);
  Application.Run;
end;

{ TfrmAdminShell }

constructor TfrmAdminShell.Create(AOwner: TComponent);
var
  lCaption: string;
  lError: string;
  lLaunch: TRdcTerminalLaunch;
  lOk: Boolean;
begin
  CreateNew(AOwner);
  RdcAdminShellRequested(FRequest);
  Position := poDefaultPosOnly;
  Width := MulDiv(1000, Screen.PixelsPerInch, 96);
  Height := MulDiv(640, Screen.PixelsPerInch, 96);
  lCaption := FRequest.Caption;
  if lCaption = '' then
    lCaption := RdcShellCaption(FRequest.Shell);
  // Only claim "Administrator" when the token really is elevated (the exe can be started with the switch by hand).
  if RdcIsProcessElevated then
    Caption := Format(_('Administrator: %s - RDCManagerX'), [lCaption])
  else
    Caption := Format(_('%s - RDCManagerX'), [lCaption]);
  Application.Title := Caption;
  OnShow := FormShown;
  OnActivate := FormActivated;
  // Validated again here: the elevated process never trusts its command line.
  lOk := RdcShellLaunch(FRequest.Shell, FRequest.Command, FRequest.Folder, lLaunch, lError);
  if not lOk then
    lLaunch.Caption := lCaption;
  FSession := TRdcTerminalSession.Create(Self, lLaunch);
  FSession.Host.Align := alClient;
  FSession.Host.Visible := True;
  FSession.OnStateChanged := SessionStateChanged;
  if not lOk then
  begin
    FStarted := True;
    FSession.BeginPrepare('');
    FSession.PrepareFailed(lError);
  end;
end;

destructor TfrmAdminShell.Destroy;
begin
  FreeAndNil(FSession);
  inherited Destroy;
end;

procedure TfrmAdminShell.FormShown(ASender: TObject);
begin
  StartShell;
end;

procedure TfrmAdminShell.FormActivated(ASender: TObject);
begin
  FocusTerminal;
end;

procedure TfrmAdminShell.StartShell;
begin
  if FStarted then
    Exit;
  FStarted := True;
  // After the window is visible: WebView2 needs a shown parent window. A posted message is dropped when the window is
  // already gone.
  PostMessage(Handle, WM_RDC_START_SHELL, 0, 0);
end;

procedure TfrmAdminShell.WMStartShell(var AMessage: TMessage);
begin
  FSession.Connect;
end;

procedure TfrmAdminShell.FocusTerminal;
var
  lWindow: HWND;
begin
  if FSession = nil then
    Exit;
  lWindow := FSession.InputWindow;
  if lWindow <> 0 then
    Winapi.Windows.SetFocus(lWindow);
end;

procedure TfrmAdminShell.SessionStateChanged(ASender: TObject);
begin
  if FSession.State = rssLoggedIn then
    FocusTerminal
  else if (FSession.State = rssDisconnected) and (FSession.LastError = '') and FStarted then
    // A normal end (exit code 0) closes the window; never close inside the session's own event.
    PostMessage(Handle, WM_CLOSE, 0, 0);
end;

end.
