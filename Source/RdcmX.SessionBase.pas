unit RdcmX.SessionBase;

{
  TRdcSession: what the session manager, the panes, the tabs and the session windows need from any session, whatever
  its protocol (RDP now; local and remote shells later, see TODO.md).

  - Every session owns one TRdcSessionHost. The manager positions it in the session area and moves it to another
    window with Winapi.Windows.SetParent only; its VCL Parent never changes (see RdcmX.SessionHost).
  - State follows the RDP state machine: Disconnected -> Connecting -> Connected -> LoggedIn -> Disconnecting. A
    session type without a logon step goes straight from Connecting to LoggedIn ("ready for input").
  - Never free a session from inside its own events; the manager frees it later through a posted message.
  - Protocol-specific things (RDP settings, display info) stay on the subclass; callers check the class.
}

interface

uses
  Winapi.Windows,
  System.Classes, System.SysUtils,
  Vcl.Controls,
  RdcmX.SessionHost;

type
  TRdcSessionState = (rssDisconnected, rssConnecting, rssConnected, rssLoggedIn, rssDisconnecting);

  TRdcSessionLogEvent = procedure(aSender: TObject; const aMessage: string) of object;

  TRdcSession = class abstract
  protected
    FHost: TRdcSessionHost;
    FState: TRdcSessionState;
    FLastError: string;
    FData: TObject;
    FOnDisplayChanged: TNotifyEvent;
    FOnLog: TRdcSessionLogEvent;
    FOnStateChanged: TNotifyEvent;
    /// <summary>Creates the host in aParent (the whole client area until the manager places it).</summary>
    procedure CreateHost(aParent: TWinControl);
    function GetLastDisconnectReason: Integer; virtual;
    function GetLastDisconnectText: string; virtual;
    function GetReconnectPending: Boolean; virtual;
    procedure Log(const aMessage: string);
  public
    destructor Destroy; override;
    procedure Connect; virtual; abstract;
    procedure Disconnect; virtual; abstract;
    /// <summary>Preparation before Connect (for example a route that opens first): shows aText and the state
    /// "connecting". Then Connect, or PrepareFailed.</summary>
    procedure BeginPrepare(const aText: string); virtual; abstract;
    procedure PrepareFailed(const aError: string); virtual; abstract;
    /// <summary>Keep the remote side from locking (only when KeepAliveEnabled). Default: nothing.</summary>
    procedure KeepAlivePulse; virtual;
    function KeepAliveEnabled: Boolean; virtual;
    /// <summary>The monitor DPI changed. Default: nothing.</summary>
    procedure NotifyDpiChanged; virtual;
    /// <summary>Scale in the session in percent (0 = automatic), or -1 when the session type has none.</summary>
    function DesktopScale: Integer; virtual;
    /// <summary>Change the scale during the session (0 = automatic). Default: nothing.</summary>
    procedure SetDesktopScale(aPercent: Cardinal); virtual;
    /// <summary>Window that should get the keyboard focus, or 0. Default: the host's first child window.</summary>
    function InputWindow: HWND; virtual;
    /// <summary>Free to use by the owner (the TRdcServer object).</summary>
    property Data: TObject read FData write FData;
    property Host: TRdcSessionHost read FHost;
    /// <summary>Not empty when the last connection ended with an error; cleared at Connect.</summary>
    property LastError: string read FLastError;
    /// <summary>Reason code of the last disconnect; 0 = none or unknown.</summary>
    property LastDisconnectReason: Integer read GetLastDisconnectReason;
    property LastDisconnectText: string read GetLastDisconnectText;
    /// <summary>True while the session ended only to reconnect (RDP resize fallback): not a normal end.</summary>
    property ReconnectPending: Boolean read GetReconnectPending;
    property State: TRdcSessionState read FState;
    property OnDisplayChanged: TNotifyEvent read FOnDisplayChanged write FOnDisplayChanged;
    property OnLog: TRdcSessionLogEvent read FOnLog write FOnLog;
    property OnStateChanged: TNotifyEvent read FOnStateChanged write FOnStateChanged;
  end;

const
  cRdcSessionStateNames: array[TRdcSessionState] of string = ('Niet verbonden', 'Verbinden', 'Verbonden', 'Ingelogd', 'Verbreken');

/// <summary>Session state as UI text in the active language (cRdcSessionStateNames stays Dutch for the log).</summary>
function RdcSessionStateText(aState: TRdcSessionState): string;

implementation

uses
  mvr.Core.Lang;

function RdcSessionStateText(aState: TRdcSessionState): string;
begin
  case aState of
    rssConnecting: Result := _('Bezig met verbinden');
    rssConnected: Result := _('Verbonden');
    rssLoggedIn: Result := _('Ingelogd');
    rssDisconnecting: Result := _('Bezig met verbreken');
  else
    Result := _('Niet verbonden');
  end;
end;

{ TRdcSession }

destructor TRdcSession.Destroy;
begin
  FreeAndNil(FHost);
  inherited Destroy;
end;

procedure TRdcSession.CreateHost(aParent: TWinControl);
begin
  FHost := TRdcSessionHost.Create(nil);
  FHost.Parent := aParent;
  // No alClient: the owner (RdcmX.UI.SessionPanes) sets the position, so a host can sit in any pane without its VCL
  // Parent ever changing. Until then the whole session area.
  FHost.Align := alNone;
  FHost.BoundsRect := aParent.ClientRect;
  FHost.StatusText := _('Niet verbonden');
end;

function TRdcSession.GetLastDisconnectReason: Integer;
begin
  Result := 0;
end;

function TRdcSession.GetLastDisconnectText: string;
begin
  Result := '';
end;

function TRdcSession.GetReconnectPending: Boolean;
begin
  Result := False;
end;

procedure TRdcSession.Log(const aMessage: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, aMessage);
end;

procedure TRdcSession.KeepAlivePulse;
begin
  // Nothing by default.
end;

function TRdcSession.KeepAliveEnabled: Boolean;
begin
  Result := False;
end;

procedure TRdcSession.NotifyDpiChanged;
begin
  // Nothing by default.
end;

function TRdcSession.DesktopScale: Integer;
begin
  Result := -1;
end;

procedure TRdcSession.SetDesktopScale(aPercent: Cardinal);
begin
  // Nothing by default.
end;

function TRdcSession.InputWindow: HWND;
begin
  if (FHost <> nil) and FHost.HandleAllocated then
    Result := GetWindow(FHost.Handle, GW_CHILD)
  else
    Result := 0;
end;

end.
