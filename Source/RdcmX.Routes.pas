unit RdcmX.Routes;

(*
  Route providers: how a connection reaches its server (rdcmxRoute/route). Each route is a provider in a unit of its
  own (RdcmX.Route.Direct, RdcmX.Route.Gateway, RdcmX.Route.Tailscale) that registers itself in its initialization.
  A new route is one new unit plus an entry in the dpr; TRdcSessionManager, the properties dialog and the ping know
  routes only through this unit.

  Two kinds of routes:
  - Routes to the server itself (Direct, Gateway): the provider adjusts the RDP settings (ApplyRdpSettings, for
    example an RD Gateway on the control) and says where the password goes (CredentialContext).
  - Routes through a local forward (UsesLocalEndpoint: Tailscale, later other tunnels): the provider creates a
    TRdcRouteEndpoint per session that opens asynchronously and then offers a loopback address and port. The session
    connects there. The endpoint lives until the session is released, so a reconnect reuses it (same Key).

  What the core enforces, whatever a provider does:
  - The endpoint address must be a loopback address (TUrl.IsLoopbackIPv4, mvr.Core.Url), otherwise the connection fails.
  - With a password from the vault the authentication level is never 0: 1 for routes to the server itself, at least
    2 for local endpoints (TRdcPasswordVault.AuthenticationLevelFor).
  - Login URLs are opened only when they are https (TShellHelper.OpenHttpsUrl, mvr.Win.Shell).
  - Secrets reach a provider only through IRdcSecretAccess; providers never write files or settings themselves.

  Writing a new provider:
  - Derive from TRdcRouteProvider, override Id (persisted: never change it), Caption, SortOrder and DescribeFields.
  - Own values live in the rdcmxRoute section (TRdcxRouteSettings.Values[...]); prefix element names with the id.
  - Fields: DescribeFields adds them to the route tab; they are only enabled when this route is chosen.
  - For a tunnel: override UsesLocalEndpoint, EndpointKey and CreateEndpoint, and derive the endpoint from
    TRdcRouteEndpoint. Open runs asynchronously and must call aDone on the main thread.
  - Register in the initialization: TRdcRouteRegistry.Register(TMyRouteProvider.Create).
  - Every user-visible text through _(); run Tools\i18n.py update and translate en.po.
*)

interface

uses
  System.Generics.Collections, System.SysUtils,
  RdcmX.Credentials, RdcmX.Model, RdcmX.Rdp.Session;

type
  /// <summary>Where the password of a connection goes: the hosts for the vault's host approval, and the real host
  /// name (not the caption from the file) for prompts.</summary>
  TRdcCredentialContext = record
    Hosts: TArray<TRdcHostRef>;
    HostText: string;
  end;

  /// <summary>Fields of a route on the route tab (implemented by the properties dialog). Following Add* calls belong
  /// to the rdcmxRoute section unless UseSection chose another section of the node (for example the RDCMan
  /// gatewaySettings for Direct). Every field needs a hint (tooltip). Element names are unique on the tab.</summary>
  IRdcRouteFields = interface
    ['{6B1D8E52-3C4A-4F0B-9E2D-71A5C3B8D604}']
    procedure UseSection(aClass: TRdcSettingsGroupClass);
    procedure AddCheck(const aElement, aCaption, aHint: string);
    procedure AddText(const aElement, aCaption, aHint: string);
    procedure AddChoice(const aElement, aCaption: string; const aValues, aCaptions: array of string; const aHint: string);
    /// <summary>Explanation under the fields.</summary>
    procedure AddHint(const aText: string);
  end;

  /// <summary>aSuccess False: aError says why (shown in the tab).</summary>
  TRdcEndpointDone = reference to procedure(aSuccess: Boolean; const aError: string);

  /// <summary>Local forward of one session (route with UsesLocalEndpoint). Created by the provider, owned by the
  /// session manager; the destructor releases the forward and whatever the route started.</summary>
  TRdcRouteEndpoint = class abstract
  private
    FKey: string;
    FLoginUrlOpened: string;
  protected
    FLocalAddress: string;
    FPort: Integer;
  public
    constructor Create(const aKey: string);
    /// <summary>Starts the route. aDone is called once, on the main thread, unless the endpoint is freed first.</summary>
    procedure Open(const aDone: TRdcEndpointDone); virtual; abstract;
    /// <summary>Reuse for a reconnect: does the route still run (False = make a new endpoint)?</summary>
    function IsAlive: Boolean; virtual;
    /// <summary>Reuse for a reconnect: is the target still reachable through this endpoint?</summary>
    function Revalidate(out aError: string): Boolean; virtual;
    /// <summary>Where the password goes, now that the route has resolved the target (DefersCredentials).</summary>
    function CredentialContext: TRdcCredentialContext; virtual;
    /// <summary>Status text in the tab while the route opens.</summary>
    function OpeningText: string; virtual;
    /// <summary>Status text while connecting ('' = the default "Verbinden met ..."), from the session's display name.</summary>
    function StatusName(const aDisplayName: string): string; virtual;
    /// <summary>While opening: an URL the user has to log in at (interactive login), else ''.</summary>
    function PendingLoginUrl: string; virtual;
    /// <summary>Status text shown in the tab after the core opened aUrl in the browser.</summary>
    function LoginStatusText(const aUrl: string): string; virtual;
    /// <summary>Also let child process aPid (ssh.exe in a terminal tab, started suspended) use the forward; the
    /// default refuses (a route that cannot serve terminal tabs).</summary>
    function AllowProcess(aPid: Cardinal; out aError: string): Boolean; virtual;
    /// <summary>The login URL the core already opened (it opens each URL once).</summary>
    property LoginUrlOpened: string read FLoginUrlOpened write FLoginUrlOpened;
    /// <summary>Identity of the endpoint (provider id + target); equal key = reusable.</summary>
    property Key: string read FKey;
    property LocalAddress: string read FLocalAddress;
    /// <summary>0 while the route is still opening.</summary>
    property Port: Integer read FPort;
  end;

  TRdcRouteProvider = class abstract
  public
    /// <summary>Value of rdcmxRoute/route. Persisted in files: never change it.</summary>
    function Id: string; virtual; abstract;
    /// <summary>Text in the route choice list.</summary>
    function Caption: string; virtual; abstract;
    /// <summary>Position in the choice list (Direct 0, built-in routes 10, 20, ...; default 100).</summary>
    function SortOrder: Integer; virtual;
    /// <summary>The server is reached from this PC by its own name (reachability check in the tree).</summary>
    function ReachesTargetDirectly: Boolean; virtual;
    /// <summary>The connection goes to a TRdcRouteEndpoint (loopback) instead of the server.</summary>
    function UsesLocalEndpoint: Boolean; virtual;
    /// <summary>Ask the credentials only once the endpoint is ready (the vault binding needs what the route resolved).
    /// Only with UsesLocalEndpoint.</summary>
    function DefersCredentials: Boolean; virtual;
    /// <summary>Fields on the route tab. aFile: the file of the node (its definitions, for choice lists), or nil.</summary>
    procedure DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields); virtual;
    /// <summary>Where the password goes on this route, from the model only (no vault, no prompts).</summary>
    function CredentialContext(aServer: TRdcServer): TRdcCredentialContext; virtual;
    /// <summary>Adjusts the RDP settings for this route (gateway). False with aError: the route cannot be used.</summary>
    function ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean; virtual;
    /// <summary>UsesLocalEndpoint: key of the endpoint aServer needs (to reuse an existing one). False with aError
    /// when the route is not usable (definition missing, invalid address).</summary>
    function EndpointKey(aServer: TRdcServer; aPort: Integer; out aKey, aError: string): Boolean; virtual;
    /// <summary>UsesLocalEndpoint: new endpoint for aServer, not opened yet. nil with aError when it cannot be made.</summary>
    function CreateEndpoint(aServer: TRdcServer; aPort: Integer; const aSecrets: IRdcSecretAccess; out aError: string): TRdcRouteEndpoint; virtual;
  end;

  TRdcRouteRegistry = class
  private
    class var FProviders: TObjectList<TRdcRouteProvider>;
  public
    class destructor Destroy;
    /// <summary>Takes ownership. A second provider with the same id raises.</summary>
    class procedure Register(aProvider: TRdcRouteProvider); static;
    class function Find(const aId: string): TRdcRouteProvider; static;
    /// <summary>All providers, by SortOrder and then caption.</summary>
    class function Providers: TArray<TRdcRouteProvider>; static;
  end;

/// <summary>Provider of aServer's effective route; nil with aError when the route is unknown (a file from a newer
/// version, or a route that is not built in). Never falls back to Direct: the file meant another way.</summary>
function RdcRouteProviderOf(aServer: TRdcServer; out aError: string): TRdcRouteProvider;
/// <summary>Context for a connection straight to the server (Direct, Gateway and the default).</summary>
function RdcDirectCredentialContext(aServer: TRdcServer): TRdcCredentialContext;
/// <summary>Adds the host "aServer via gateway aGatewayAddress": every gateway in the path counts, also without
/// credSharing, because the connection to the server runs through it.</summary>
procedure RdcAddGatewayHost(var aContext: TRdcCredentialContext; aServer: TRdcServer; const aGatewayAddress: string);

implementation

uses
  System.Generics.Defaults,
  mvr.Core.Lang;

{ TRdcRouteEndpoint }

constructor TRdcRouteEndpoint.Create(const aKey: string);
begin
  inherited Create;
  FKey := aKey;
end;

function TRdcRouteEndpoint.IsAlive: Boolean;
begin
  Result := True;
end;

function TRdcRouteEndpoint.OpeningText: string;
begin
  Result := _('Route openen...');
end;

function TRdcRouteEndpoint.Revalidate(out aError: string): Boolean;
begin
  aError := '';
  Result := True;
end;

function TRdcRouteEndpoint.CredentialContext: TRdcCredentialContext;
begin
  Result.Hosts := [];
  Result.HostText := '';
end;

function TRdcRouteEndpoint.StatusName(const aDisplayName: string): string;
begin
  Result := '';
end;

function TRdcRouteEndpoint.PendingLoginUrl: string;
begin
  Result := '';
end;

function TRdcRouteEndpoint.LoginStatusText(const aUrl: string): string;
begin
  Result := Format(_('Inloggen: de login-pagina is in de browser geopend.'#13#10#13#10'%s'), [aUrl]);
end;

function TRdcRouteEndpoint.AllowProcess(aPid: Cardinal; out aError: string): Boolean;
begin
  aError := _('Deze route ondersteunt geen terminaltabbladen.');
  Result := False;
end;

{ TRdcRouteProvider }

function TRdcRouteProvider.SortOrder: Integer;
begin
  Result := 100;
end;

function TRdcRouteProvider.ReachesTargetDirectly: Boolean;
begin
  Result := False;
end;

function TRdcRouteProvider.UsesLocalEndpoint: Boolean;
begin
  Result := False;
end;

function TRdcRouteProvider.DefersCredentials: Boolean;
begin
  Result := False;
end;

procedure TRdcRouteProvider.DescribeFields(aFile: TRdcFile; const aFields: IRdcRouteFields);
begin
  // No own fields.
end;

function TRdcRouteProvider.CredentialContext(aServer: TRdcServer): TRdcCredentialContext;
begin
  Result := RdcDirectCredentialContext(aServer);
end;

function TRdcRouteProvider.ApplyRdpSettings(aServer: TRdcServer; var aSettings: TRdpConnectionSettings; const aSecrets: IRdcSecretAccess; out aError: string): Boolean;
begin
  aError := '';
  Result := True;
end;

function TRdcRouteProvider.EndpointKey(aServer: TRdcServer; aPort: Integer; out aKey, aError: string): Boolean;
begin
  aKey := '';
  aError := Format(_('De route "%s" heeft geen lokaal eindpunt.'), [Caption]);
  Result := False;
end;

function TRdcRouteProvider.CreateEndpoint(aServer: TRdcServer; aPort: Integer; const aSecrets: IRdcSecretAccess; out aError: string): TRdcRouteEndpoint;
begin
  aError := Format(_('De route "%s" heeft geen lokaal eindpunt.'), [Caption]);
  Result := nil;
end;

{ TRdcRouteRegistry }

class destructor TRdcRouteRegistry.Destroy;
begin
  FreeAndNil(FProviders);
end;

class procedure TRdcRouteRegistry.Register(aProvider: TRdcRouteProvider);
begin
  if FProviders = nil then
    FProviders := TObjectList<TRdcRouteProvider>.Create(True);
  if Find(aProvider.Id) <> nil then
  begin
    aProvider.Free;
    raise EArgumentException.Create('Route provider registered twice');
  end;
  FProviders.Add(aProvider);
end;

class function TRdcRouteRegistry.Find(const aId: string): TRdcRouteProvider;
var
  lProvider: TRdcRouteProvider;
begin
  if FProviders <> nil then
    for lProvider in FProviders do
      if SameText(lProvider.Id, aId) then
        Exit(lProvider);
  Result := nil;
end;

class function TRdcRouteRegistry.Providers: TArray<TRdcRouteProvider>;
begin
  if FProviders = nil then
    Exit(nil);
  Result := FProviders.ToArray;
  TArray.Sort<TRdcRouteProvider>(Result, TComparer<TRdcRouteProvider>.Construct(
    function(const aLeft, aRight: TRdcRouteProvider): Integer
    begin
      Result := aLeft.SortOrder - aRight.SortOrder;
      if Result = 0 then
        Result := CompareText(aLeft.Caption, aRight.Caption);
    end));
end;

function RdcRouteProviderOf(aServer: TRdcServer; out aError: string): TRdcRouteProvider;
var
  lId: string;
begin
  aError := '';
  lId := aServer.EffectiveRoute.RouteId;
  Result := TRdcRouteRegistry.Find(lId);
  if Result = nil then
    aError := Format(_('De route "%s" is onbekend in deze versie van RDCManagerX. Kies in Eigenschappen > Route een andere route.'), [lId]);
end;

function RdcDirectCredentialContext(aServer: TRdcServer): TRdcCredentialContext;
begin
  Result.HostText := aServer.Name;
  Result.Hosts := [TRdcHostRef.Create(TRdcPasswordVault.DirectHostKey(aServer.Name), aServer.Name)];
end;

procedure RdcAddGatewayHost(var aContext: TRdcCredentialContext; aServer: TRdcServer; const aGatewayAddress: string);
begin
  aContext.Hosts := aContext.Hosts + [TRdcHostRef.Create(TRdcPasswordVault.ViaGatewayHostKey(aGatewayAddress, aServer.Name), Format(_('%s via gateway %s'), [aServer.Name, aGatewayAddress]))];
end;

end.
