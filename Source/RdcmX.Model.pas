unit RdcmX.Model;

{
  Datamodel: TRdcFile (root) > TRdcGroup (genest) > TRdcServer.

  Properties en instellingssecties worden bewaard als XML-elementen (TRdcXmlNode) met getypeerde accessors
  erbovenop. Daardoor gaan onbekende elementen, onbekende enum-waarden en onvolledige secties ongewijzigd mee
  bij opslaan (round-trip met RDCMan), zonder dat het model elke RDCMan-variant hoeft te kennen.

  Overerving:
  - Elke node heeft per instellingsgroep een sectie met een Inherit-vlag. Een in het bestand ontbrekende
    sectie betekent Inherit = True. Effective(...) loopt omhoog tot de eerste node met Inherit = False;
    anders gelden de RDCMan-defaults (TRdcNode.AppDefaults: een lege sectie, dus alle getters geven de default).
  - Een eigen sectie (Inherit = False) waarin een kind-element ontbreekt: dat element krijgt de RDCMan-default
    en erft NIET van de ouder.
    TE VERIFIËREN in RDCMan: bij vm-dev-04 ontbreekt <size> in <remoteDesktop>. Vermoeden: RDCMan
    schrijft <size> alleen bij een vaste afmeting (sameSizeAsClientArea = True maakt hem overbodig).
    Controle: RDCMan > eigenschappen van vm-dev-04 > Remote Desktop Settings: staat er een custom size
    en welke? Zet hem op een vaste afmeting, sla op en kijk of <size> in het bestand verschijnt.
  - De root (file) erft in RDCMan van de "default settings" uit RDCMan's eigen opties (per gebruiker, buiten
    het bestand). Die kennen we niet; we gebruiken de hardcoded RDCMan-defaults hieronder.

  Wachtwoorden worden NOOIT opgeslagen (eis van de gebruiker): bij inlezen wordt de inhoud van <password>
  verwijderd (en gemeld), bij schrijven is <password /> altijd leeg.

  RDCMan-defaults en enum-waarden: wat in een echt RDCMan-bestand is gezien is zeker; de rest is gebaseerd op kennis van
  RDCMan 2.7/2.90 en gemarkeerd met "ONZEKER". Omdat waarden als tekst bewaard worden, gaat een onbekende
  waarde nooit verloren; de getypeerde getter geeft dan de default terug.
}

interface

uses
  System.Classes, System.Generics.Collections, System.SysUtils,
  RdcmX.XmlTree;

type
  // --- Enums met RDCMan-tekstwaarden --------------------------------------------------------------------------

  TRdcAudioRedirection = (arClient, arRemote, arNoSound);                 // ONZEKER: Client/Remote (NoSound gezien)
  TRdcAudioQuality = (aqDynamic, aqMedium, aqHigh);                       // ONZEKER: Medium/High (Dynamic gezien)
  TRdcAudioCapture = (acRecord, acDoNotRecord);                           // ONZEKER: Record (DoNotRecord gezien)
  TRdcKeyboardHook = (khClient, khRemote, khFullScreenClient);            // ONZEKER: Client/Remote (FullScreenClient gezien)
  TRdcSmartSize = (ssNone, ssScale);                                      // gezien: None, Scale. ONZEKER of er meer waarden zijn
  TRdcAuthentication = (auNone, auRequired, auWarn);                      // ONZEKER (namen); volgorde = AuthenticationLevel 0/1/2
  TRdcGatewayLogonMethod = (glmNTLM, glmSmartCard, glmAny);               // ONZEKER
  TRdcEncryptionMethod = (emLogonCredentials, emCertificate);             // ONZEKER
  TRdcProfileScope = (psLocal, psFile);
  TRdcDisplayMode = (dmDynamic, dmClientArea, dmFixed, dmFullScreen);     // RDCManX-extra
  /// <summary>How RDCManagerX logs on to an SSH jump host (issue #49).</summary>
  TRdcSshJumpAuth = (sjaPassword, sjaKey, sjaAgent, sjaPageant);
  /// <summary>Verbindingsroute (RDCManX-extra). Direct = het bestaande gedrag, inclusief gatewaySettings uit de .rdg.</summary>
  /// <summary>Connection speed as in mstsc (Experience tab); order = NetworkConnectionType 1..6, csAuto = 7.</summary>
  TRdcConnectionSpeed = (csAuto, csModem, csLowBroadband, csSatellite, csHighBroadband, csWan, csLan);
  /// <summary>The "allow" check boxes of the mstsc Experience tab.</summary>
  TRdcExperienceOption = (eoDesktopBackground, eoFontSmoothing, eoDesktopComposition, eoShowWindowContents, eoMenuAnimations, eoVisualStyles);
  TRdcExperienceOptions = set of TRdcExperienceOption;
  /// <summary>Gateway gebruiken: altijd / automatisch detecteren / altijd behalve voor lokale adressen.</summary>
  TRdcGatewayUsage = (guAlways, guAutoDetect, guBypassLocal);
  /// <summary>Aanmeldgegevens voor de gateway: die van de sessie / eigen (wachtwoord in de kluis) / vragen / smartcard.</summary>
  TRdcGatewayCredsMode = (gcmSession, gcmSeparate, gcmAsk, gcmSmartCard);

const
  cRdcAudioRedirectionNames: array[TRdcAudioRedirection] of string = ('Client', 'Remote', 'NoSound');
  cRdcAudioQualityNames: array[TRdcAudioQuality] of string = ('Dynamic', 'Medium', 'High');
  cRdcAudioCaptureNames: array[TRdcAudioCapture] of string = ('Record', 'DoNotRecord');
  cRdcKeyboardHookNames: array[TRdcKeyboardHook] of string = ('Client', 'Remote', 'FullScreenClient');
  cRdcSmartSizeNames: array[TRdcSmartSize] of string = ('None', 'Scale');
  cRdcAuthenticationNames: array[TRdcAuthentication] of string = ('None', 'Required', 'Warn');
  cRdcGatewayLogonMethodNames: array[TRdcGatewayLogonMethod] of string = ('NTLM', 'SmartCard', 'Any');
  cRdcEncryptionMethodNames: array[TRdcEncryptionMethod] of string = ('LogonCredentials', 'Certificate');
  cRdcProfileScopeNames: array[TRdcProfileScope] of string = ('Local', 'File');
  cRdcDisplayModeNames: array[TRdcDisplayMode] of string = ('Dynamic', 'ClientArea', 'Fixed', 'FullScreen');
  cRdcSshJumpAuthNames: array[TRdcSshJumpAuth] of string = ('password', 'key', 'agent', 'pageant');
  // Ids of the built-in routes (rdcmxRoute/route). A route provider (RdcmX.Routes) is registered under its id.
  cRdcRouteDirect = 'Direct';
  cRdcRouteTailscale = 'Tailscale';
  cRdcRouteGateway = 'Gateway';
  cRdcRouteWireGuard = 'WireGuard';
  cRdcRouteSshJump = 'SshJump';
  // Protocols of a server (rdcmxProtocol/protocol) and the local shells (rdcmxProtocol/shell).
  cRdcProtocolRdp = 'RDP';
  cRdcProtocolShell = 'Shell';
  cRdcProtocolSsh = 'SSH';
  cRdcProtocolPsRemoting = 'PSRemoting';
  cRdcPsTransportHttps = 'https';
  cRdcPsTransportHttp = 'http';
  // rdcmxSsh/sshAgent (issue #54): which SSH agent ssh.exe uses.
  cRdcSshAgentDefault = 'default';
  cRdcSshAgentPageant = 'pageant';
  cRdcSshAgentNone = 'none';
  cRdcPsAuthDefault = 'default';
  cRdcPsAuthKerberos = 'kerberos';
  cRdcPsAuthNegotiate = 'negotiate';
  cRdcShellCmd = 'cmd';
  cRdcShellPowerShell = 'powershell';
  cRdcShellPwsh = 'pwsh';
  cRdcConnectionSpeedNames: array[TRdcConnectionSpeed] of string = ('Auto', 'Modem', 'LowBroadband', 'Satellite', 'HighBroadband', 'WAN', 'LAN');
  cRdcExperienceElements: array[TRdcExperienceOption] of string = ('desktopBackground', 'fontSmoothing', 'desktopComposition', 'showWindowContents', 'menuAnimations', 'visualStyles');
  cRdcGatewayUsageNames: array[TRdcGatewayUsage] of string = ('Always', 'AutoDetect', 'BypassLocal');
  /// <summary>Largest overallConnectionTimeout the RDP control accepts (seconds).</summary>
  cRdcMaxConnectTimeout = 600;
  cRdcGatewayCredsModeNames: array[TRdcGatewayCredsMode] of string = ('Session', 'Separate', 'Ask', 'SmartCard');
  cRdcDefaultRdpPort = 3389;

  cRdcCustomProfileName = 'Custom';
  cRdcInheritNone = 'None';
  cRdcTrue = 'True';
  cRdcFalse = 'False';

type
  TRdcGroup = class;
  TRdcFile = class;

  // --- Instellingssecties ------------------------------------------------------------------------------------

  TRdcSettingsGroup = class abstract
  private
    FInherit: Boolean;
    FNode: TRdcXmlNode;
  protected
    function GetBool(const AName: string): Boolean;
    function GetInt(const AName: string): Integer;
    function GetValue(const AName: string): string;
    procedure SetBool(const AName: string; AValue: Boolean);
    procedure SetInt(const AName: string; AValue: Integer);
    procedure SetValue(const AName, AValue: string);
  public
    constructor Create; virtual;
    destructor Destroy; override;
    /// <summary>Elementnaam in de .rdg (en sleutel in JSON).</summary>
    class function XmlName: string; virtual; abstract;
    /// <summary>Volgorde van de kind-elementen zoals RDCMan ze schrijft.</summary>
    class function ElementOrder: TArray<string>; virtual; abstract;
    /// <summary>RDCMan-default per element, in dezelfde volgorde als ElementOrder.</summary>
    class function ElementDefaults: TArray<string>; virtual; abstract;
    /// <summary>False voor RDCManX-extra's: die gaan nooit in de .rdg.</summary>
    class function InRdg: Boolean; virtual;
    class function DefaultFor(const AName: string): string;
    procedure Assign(ASource: TRdcSettingsGroup); virtual;
    /// <summary>Alle ontbrekende elementen met hun default toevoegen (voor een nieuw aangemaakte eigen sectie).</summary>
    procedure FillDefaults; virtual;
    function HasValue(const AName: string): Boolean;
    function IsEqual(AOther: TRdcSettingsGroup): Boolean;
    /// <summary>Wis alle waarden (sectie wordt "leeg": alle getters geven de default).</summary>
    procedure Clear;
    /// <summary>Vervangt het element (neemt eigendom over); de naam wordt XmlName.</summary>
    procedure ReplaceNode(ANode: TRdcXmlNode);
    property Inherit: Boolean read FInherit write FInherit;
    /// <summary>Ruwe tekstwaarde van een kind-element (ontbrekend = RDCMan-default); schrijven in RDCMan-volgorde.</summary>
    property Values[const AName: string]: string read GetValue write SetValue;
    /// <summary>Het element zelf (naam = XmlName, met attributen zoals inherit="None").</summary>
    property Node: TRdcXmlNode read FNode;
  end;

  TRdcSettingsGroupClass = class of TRdcSettingsGroup;

  /// <summary>Gedeelde basis voor logonCredentials en credentialsProfile: profileName (scope), userName, password, domain.</summary>
  TRdcCredentialsSettings = class(TRdcSettingsGroup)
  private
    function GetDomain: string;
    function GetProfileName: string;
    function GetProfileScope: TRdcProfileScope;
    function GetUserName: string;
    procedure SetDomain(const AValue: string);
    procedure SetProfileName(const AValue: string);
    procedure SetProfileScope(AValue: TRdcProfileScope);
    procedure SetUserName(const AValue: string);
  public
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    procedure FillDefaults; override;
    /// <summary>Inline credentials (profileName "Custom", scope Local).</summary>
    function IsCustom: Boolean;
    /// <summary>Verwijzing naar een profiel in credentialsProfiles van het bestand.</summary>
    function IsFileProfile: Boolean;
    /// <summary>Verwijzing naar een globaal RDCMan-profiel buiten het bestand: niet beschikbaar in RDCManX.</summary>
    function IsExternalProfile: Boolean;
    /// <summary>Splitst userName/domain in de combinatie voor de RDP-control, zonder dubbel domein.</summary>
    class procedure SplitLogon(const ARawUserName, ARawDomain: string; out ADomain, AUserName: string); static;
    property Domain: string read GetDomain write SetDomain;
    property ProfileName: string read GetProfileName write SetProfileName;
    property ProfileScope: TRdcProfileScope read GetProfileScope write SetProfileScope;
    property UserName: string read GetUserName write SetUserName;
  end;

  TRdcLogonCredentials = class(TRdcCredentialsSettings)
  public
    class function XmlName: string; override;
  end;

  TRdcConnectionSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;   // ONZEKER: elementnamen en volgorde (niet in het voorbeeld)
    class function ElementDefaults: TArray<string>; override;
    function ConnectToConsole: Boolean;
    function LoadBalanceInfo: string;
    function Port: Integer;
    function StartProgram: string;
    function WorkingDir: string;
    procedure SetPort(AValue: Integer);
  end;

  TRdcGatewaySettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;   // ONZEKER: elementnamen en volgorde (niet in het voorbeeld)
    class function ElementDefaults: TArray<string>; override;
    procedure FillDefaults; override;
    function Enabled: Boolean;
    function HostName: string;
    function LocalBypass: Boolean;
    function CredSharing: Boolean;
    function LogonMethod: TRdcGatewayLogonMethod;
    function UserName: string;
    function Domain: string;
  end;

  TRdcRemoteDesktopSettings = class(TRdcSettingsGroup)
  private
    function GetColorDepth: Integer;
    function GetFullScreen: Boolean;
    function GetSameSizeAsClientArea: Boolean;
    procedure SetColorDepth(AValue: Integer);
    procedure SetFullScreen(AValue: Boolean);
    procedure SetSameSizeAsClientArea(AValue: Boolean);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;   // ONZEKER: default size 1024 x 768
    function Width: Integer;
    function Height: Integer;
    procedure SetSize(AWidth, AHeight: Integer);
    property ColorDepth: Integer read GetColorDepth write SetColorDepth;
    property FullScreen: Boolean read GetFullScreen write SetFullScreen;
    property SameSizeAsClientArea: Boolean read GetSameSizeAsClientArea write SetSameSizeAsClientArea;
  end;

  TRdcLocalResources = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;   // ONZEKER: defaults
    function AudioRedirection: TRdcAudioRedirection;
    function AudioQuality: TRdcAudioQuality;
    function AudioCapture: TRdcAudioCapture;
    function KeyboardHook: TRdcKeyboardHook;
    function RedirectClipboard: Boolean;
    function RedirectDrives: Boolean;
    function RedirectPrinters: Boolean;
    function RedirectPorts: Boolean;
    function RedirectSmartCards: Boolean;
    function RedirectPnpDevices: Boolean;
  end;

  TRdcSecuritySettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;   // ONZEKER: elementnaam "authentication"
    class function ElementDefaults: TArray<string>; override;
    function Authentication: TRdcAuthentication;
    procedure SetAuthentication(AValue: TRdcAuthentication);
  end;

  TRdcDisplaySettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;   // ONZEKER: defaults
    function LiveThumbnailUpdates: Boolean;
    function AllowThumbnailSessionInteraction: Boolean;
    function ShowDisconnectedThumbnails: Boolean;
    function ThumbnailScale: Integer;
    function SmartSizeDockedWindows: TRdcSmartSize;
    function SmartSizeUndockedWindows: TRdcSmartSize;
  end;

  TRdcEncryptionSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;   // ONZEKER: elementnamen en volgorde (niet in het voorbeeld)
    class function ElementDefaults: TArray<string>; override;
    function EncryptionMethod: TRdcEncryptionMethod;
  end;

  /// <summary>RDCManX-extra's: niet in de .rdg (sidecar / .rdcx).</summary>
  TRdcxSettings = class(TRdcSettingsGroup)
  private
    function GetDesktopScale: Integer;
    function GetDisplayMode: TRdcDisplayMode;
    function GetReconnectOnResizeFallback: Boolean;
    function GetResizeDebounceMs: Integer;
    procedure SetDesktopScale(AValue: Integer);
    procedure SetDisplayMode(AValue: TRdcDisplayMode);
    procedure SetReconnectOnResizeFallback(AValue: Boolean);
    procedure SetResizeDebounceMs(AValue: Integer);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    property DisplayMode: TRdcDisplayMode read GetDisplayMode write SetDisplayMode;
    /// <summary>Schaal in de sessie in procenten; 0 = automatisch (volgt de monitor).</summary>
    property DesktopScale: Integer read GetDesktopScale write SetDesktopScale;
    property ReconnectOnResizeFallback: Boolean read GetReconnectOnResizeFallback write SetReconnectOnResizeFallback;
    property ResizeDebounceMs: Integer read GetResizeDebounceMs write SetResizeDebounceMs;
  end;

  /// <summary>RDCManX-gegevens van de machine zelf (Wake-on-LAN). Erft NIET: alleen de eigen sectie van een server telt.
  /// Inherit = True betekent hier "niets ingevuld".</summary>
  TRdcxHostSettings = class(TRdcSettingsGroup)
  private
    function GetMacAddress: string;
    function GetWolBroadcast: string;
    function GetWolPort: Integer;
    procedure SetMacAddress(const AValue: string);
    procedure SetWolBroadcast(const AValue: string);
    procedure SetWolPort(AValue: Integer);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    property MacAddress: string read GetMacAddress write SetMacAddress;
    property WolBroadcast: string read GetWolBroadcast write SetWolBroadcast;
    property WolPort: Integer read GetWolPort write SetWolPort;
  end;

  /// <summary>RDCManX-extra: route per server of groep (erft, zoals de andere secties). Verwijst met een id naar
  /// een Tailscale-netwerk of gateway uit het bestand (TRdcFile.Tailnets/Gateways).</summary>
  TRdcxRouteSettings = class(TRdcSettingsGroup)
  private
    function GetGatewayId: string;
    function GetRouteId: string;
    function GetTailnetHost: string;
    function GetTailnetId: string;
    function GetWireGuardHost: string;
    function GetWireGuardId: string;
    function GetSshJumpHost: string;
    function GetSshJumpId: string;
    function GetPingEnabled: Boolean;
    procedure SetPingEnabled(AValue: Boolean);
    procedure SetGatewayId(const AValue: string);
    procedure SetRouteId(const AValue: string);
    procedure SetTailnetHost(const AValue: string);
    procedure SetTailnetId(const AValue: string);
    procedure SetWireGuardHost(const AValue: string);
    procedure SetWireGuardId(const AValue: string);
    procedure SetSshJumpHost(const AValue: string);
    procedure SetSshJumpId(const AValue: string);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    /// <summary>Id of the route provider (cRdcRouteDirect etc.; empty = Direct). Provider-specific values are own
    /// elements of this section (tailnetId, gatewayId; new providers prefix theirs with their id).</summary>
    property RouteId: string read GetRouteId write SetRouteId;
    property TailnetId: string read GetTailnetId write SetTailnetId;
    /// <summary>Adres van de server in het tailnet (MagicDNS-naam of 100.x); leeg = de hostnaam van de server.</summary>
    property TailnetHost: string read GetTailnetHost write SetTailnetHost;
    property GatewayId: string read GetGatewayId write SetGatewayId;
    /// <summary>WireGuard tunnel (TRdcFile.WireGuards) and the server's address inside it (empty = the server's host
    /// name).</summary>
    property WireGuardId: string read GetWireGuardId write SetWireGuardId;
    property WireGuardHost: string read GetWireGuardHost write SetWireGuardHost;
    /// <summary>SSH jump host (TRdcFile.SshJumps, issue #49) and the server's address as the jump host reaches it
    /// (empty = the server's host name).</summary>
    property SshJumpId: string read GetSshJumpId write SetSshJumpId;
    property SshJumpHost: string read GetSshJumpHost write SetSshJumpHost;
    /// <summary>Bereikbaarheid op de achtergrond controleren (ping, anders TCP naar de RDP-poort); alleen bij Direct.</summary>
    property PingEnabled: Boolean read GetPingEnabled write SetPingEnabled;
  end;

  /// <summary>RDCManX extra: user experience as on the mstsc Experience tab (inherits; never in the .rdg).</summary>
  TRdcxExperienceSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    function ConnectionSpeed: TRdcConnectionSpeed;
    function DesktopBackground: Boolean;
    function FontSmoothing: Boolean;
    function DesktopComposition: Boolean;
    function ShowWindowContents: Boolean;
    function MenuAnimations: Boolean;
    function VisualStyles: Boolean;
    function BitmapCaching: Boolean;
    function AutoReconnect: Boolean;
    /// <summary>Keep the remote session from locking or starting its screen saver while it is idle.</summary>
    function KeepAlive: Boolean;
    /// <summary>Seconds the control waits for a connection (also through a gateway); 0 = its default (about 120).</summary>
    function ConnectTimeout: Integer;
    function Options: TRdcExperienceOptions;
    /// <summary>What mstsc checks for a connection speed (Auto: everything; the server adjusts).</summary>
    class function PresetFor(ASpeed: TRdcConnectionSpeed): TRdcExperienceOptions; static;
    /// <summary>PerformanceFlags for the RDP control (TS_PERF_*): disable wallpaper/full window drag/menu
    /// animations/theming, enable font smoothing/desktop composition.</summary>
    function PerformanceFlags: Integer;
    /// <summary>NetworkConnectionType for the RDP control: 1 (modem) .. 6 (LAN), 7 = detect automatically.</summary>
    function NetworkConnectionType: Cardinal;
  end;

  /// <summary>RDCManX extra: the group is linked to an Active Directory OU; "Refresh from Active Directory" fills it
  /// with the computers (and sub-OUs as subgroups) below it. Does NOT inherit: read it from the group's own
  /// Settings.Ad (Inherit = False means configured), never through Effective. Never in the .rdg.</summary>
  TRdcxAdSettings = class(TRdcSettingsGroup)
  private
    function GetOuDn: string;
    procedure SetOuDn(const AValue: string);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    /// <summary>Distinguished name of the OU, e.g. OU=Computers,DC=contoso,DC=com.</summary>
    property OuDn: string read GetOuDn write SetOuDn;
    /// <summary>Domain controller or domain; empty = the domain of this PC.</summary>
    function Server: string;
    /// <summary>Sub-OUs as subgroups (default); off = all computers directly in the group.</summary>
    function SubOus: Boolean;
    function SkipDisabled: Boolean;
    /// <summary>Wildcard on the computer name (e.g. SRV*); empty = all.</summary>
    function NameFilter: string;
    function RefreshOnOpen: Boolean;
    /// <summary>Extra DNS suffixes a computer's dNSHostName may end with, besides the domain of the OU (DC= parts);
    /// separated by ; or ,.</summary>
    function DnsSuffixes: TArray<string>;
    /// <summary>Configured: an own section with an OU.</summary>
    function IsLinked: Boolean;
  end;

  /// <summary>RDCManX extra on a node created by an AD refresh: its distinguished name (does not inherit).</summary>
  TRdcxAdItemSettings = class(TRdcSettingsGroup)
  private
    function GetDn: string;
    procedure SetDn(const AValue: string);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    property Dn: string read GetDn write SetDn;
  end;

  /// <summary>RDCManX extra: what the server is (RDP, or a terminal tab: local shell, SSH, PowerShell remoting). Does not
  /// inherit: read a server's own Settings.Protocol, never through Effective. Without own section: RDP.</summary>
  TRdcxProtocolSettings = class(TRdcSettingsGroup)
  private
    function GetProtocol: string;
    function GetRunAsAdmin: Boolean;
    function GetShell: string;
    function GetStartCommand: string;
    function GetStartFolder: string;
    procedure SetProtocol(const AValue: string);
    procedure SetRunAsAdmin(AValue: Boolean);
    procedure SetShell(const AValue: string);
    procedure SetStartCommand(const AValue: string);
    procedure SetStartFolder(const AValue: string);
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    function IsShell: Boolean;
    function IsSsh: Boolean;
    function IsPsRemoting: Boolean;
    /// <summary>A session in a terminal tab (local shell, SSH or PowerShell remoting).</summary>
    function IsTerminal: Boolean;
    /// <summary>RDP, Shell, SSH or PSRemoting (cRdcProtocol*); RDP when the section is not own (Inherit).</summary>
    property Protocol: string read GetProtocol write SetProtocol;
    /// <summary>cRdcShellCmd, cRdcShellPowerShell or cRdcShellPwsh.</summary>
    property Shell: string read GetShell write SetShell;
    /// <summary>Local shell: command run at start (e.g. claude); empty = just the prompt. Runs only after approval on
    /// this PC (the file may come from someone else).</summary>
    property StartCommand: string read GetStartCommand write SetStartCommand;
    /// <summary>Local shell: start folder; empty = the profile folder.</summary>
    property StartFolder: string read GetStartFolder write SetStartFolder;
    /// <summary>Local shell: start it as administrator in a separate, elevated RDCManagerX window (UAC prompt at every
    /// start; RdcmX.AdminShell). Needs approval on this PC like a start command.</summary>
    property RunAsAdmin: Boolean read GetRunAsAdmin write SetRunAsAdmin;
  end;

  /// <summary>RDCManX extra: SSH connection details (inherits, so a group can set the user and port; never in the
  /// .rdg). Only used for servers with protocol SSH. Values are validated before use (RdcmX.Terminal.Commands).</summary>
  TRdcxSshSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    function Port: Integer;
    function UserName: string;
    /// <summary>Private key file (path only; the key itself is never read by RDCManagerX).</summary>
    function IdentityFile: string;
    /// <summary>ProxyJump: [user@]host[:port], empty = none.</summary>
    function JumpHost: string;
    /// <summary>SSH agent for ssh.exe: cRdcSshAgentDefault (Windows OpenSSH agent), cRdcSshAgentPageant or
    /// cRdcSshAgentNone.</summary>
    function Agent: string;
  end;

  /// <summary>RDCManX extra (issue #55): fetch the local administrator password from Active Directory (Windows LAPS
  /// or legacy LAPS) at connect time, for RDP. Inherits, never in the .rdg. The password itself is never stored.</summary>
  TRdcxLapsSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    function Enabled: Boolean;
    /// <summary>Account name for legacy LAPS (ms-Mcs-AdmPwd stores no name); Windows LAPS names its account itself.</summary>
    function LegacyAccount: string;
    /// <summary>Domain or domain controller to query; empty = the server's DNS domain, else this PC's domain.</summary>
    function Server: string;
    /// <summary>Account (DOMAIN\user or user@domain) to read AD with; empty = the current Windows account.</summary>
    function UserName: string;
  end;

  /// <summary>RDCManX extra: PowerShell remoting (WinRM, Enter-PSSession) connection details. Inherits like SSH, never
  /// in the .rdg; only used for servers with protocol PSRemoting. Validated before use (RdcmX.Terminal.Commands).</summary>
  TRdcxPsRemotingSettings = class(TRdcSettingsGroup)
  public
    class function XmlName: string; override;
    class function ElementOrder: TArray<string>; override;
    class function ElementDefaults: TArray<string>; override;
    class function InRdg: Boolean; override;
    /// <summary>HTTPS (5986, default) or HTTP (5985; WinRM still encrypts the messages with Kerberos/NTLM).</summary>
    function UseSsl: Boolean;
    /// <summary>The port to use: own value, or 5986/5985 for the transport.</summary>
    function Port: Integer;
    /// <summary>cRdcPsAuthDefault, cRdcPsAuthKerberos or cRdcPsAuthNegotiate.</summary>
    function Authentication: string;
    /// <summary>Empty = the current Windows account (single sign-on); otherwise the password is asked in the tab.</summary>
    function UserName: string;
    /// <summary>Session configuration (e.g. a JEA endpoint); empty = the default.</summary>
    function ConfigurationName: string;
    /// <summary>Local PowerShell that runs Enter-PSSession: cRdcShellPowerShell or cRdcShellPwsh.</summary>
    function Client: string;
  end;

  TRdcNodeSettings = class
  private
    FGroups: TObjectList<TRdcSettingsGroup>;
    function GetConnection: TRdcConnectionSettings;
    function GetDisplay: TRdcDisplaySettings;
    function GetEncryption: TRdcEncryptionSettings;
    function GetExtras: TRdcxSettings;
    function GetGateway: TRdcGatewaySettings;
    function GetHost: TRdcxHostSettings;
    function GetLocalResources: TRdcLocalResources;
    function GetLogon: TRdcLogonCredentials;
    function GetRemoteDesktop: TRdcRemoteDesktopSettings;
    function GetRoute: TRdcxRouteSettings;
    function GetSecurity: TRdcSecuritySettings;
    function GetExperience: TRdcxExperienceSettings;
    function GetAd: TRdcxAdSettings;
    function GetAdItem: TRdcxAdItemSettings;
    function GetProtocol: TRdcxProtocolSettings;
    function GetSsh: TRdcxSshSettings;
    function GetPsRemoting: TRdcxPsRemotingSettings;
    function GetLaps: TRdcxLapsSettings;
  public
    constructor Create(AInherit: Boolean);
    destructor Destroy; override;
    procedure Assign(ASource: TRdcNodeSettings);
    function Find(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
    function FindByXmlName(const AXmlName: string): TRdcSettingsGroup;
    /// <summary>Alle secties in de volgorde waarin RDCMan ze schrijft (ONZEKER voor connection/gateway/security/encryption).</summary>
    property Groups: TObjectList<TRdcSettingsGroup> read FGroups;
    property Connection: TRdcConnectionSettings read GetConnection;
    property Display: TRdcDisplaySettings read GetDisplay;
    property Encryption: TRdcEncryptionSettings read GetEncryption;
    property Extras: TRdcxSettings read GetExtras;
    property Gateway: TRdcGatewaySettings read GetGateway;
    /// <summary>Machinegegevens (WOL); nooit via Effective gebruiken, erft niet.</summary>
    property Host: TRdcxHostSettings read GetHost;
    property LocalResources: TRdcLocalResources read GetLocalResources;
    property Logon: TRdcLogonCredentials read GetLogon;
    property RemoteDesktop: TRdcRemoteDesktopSettings read GetRemoteDesktop;
    property Route: TRdcxRouteSettings read GetRoute;
    property Security: TRdcSecuritySettings read GetSecurity;
    property Experience: TRdcxExperienceSettings read GetExperience;
    /// <summary>AD link of a group; does not inherit (see TRdcxAdSettings).</summary>
    property Ad: TRdcxAdSettings read GetAd;
    /// <summary>DN of a node created by an AD refresh; does not inherit.</summary>
    property AdItem: TRdcxAdItemSettings read GetAdItem;
    /// <summary>Protocol of a server; does not inherit (see TRdcxProtocolSettings).</summary>
    property Protocol: TRdcxProtocolSettings read GetProtocol;
    property Ssh: TRdcxSshSettings read GetSsh;
    property PsRemoting: TRdcxPsRemotingSettings read GetPsRemoting;
    property Laps: TRdcxLapsSettings read GetLaps;
  end;

  // --- Nodes -------------------------------------------------------------------------------------------------

  TRdcNode = class;

  /// <summary>Onbekend element op node-niveau; wordt teruggeschreven direct na zijn anker.</summary>
  TRdcUnknownElement = class
  public
    Element: TRdcXmlNode;
    /// <summary>Elementnaam van het voorgaande bekende element ('' = vooraan), of leeg als AnchorNode gezet is.</summary>
    AnchorName: string;
    /// <summary>Voorgaande kind-node (group/server), indien het anker een kind is.</summary>
    AnchorNode: TRdcNode;
    destructor Destroy; override;
  end;

  TRdcNode = class abstract
  private
    class var FAppDefaults: TRdcNodeSettings;
  private
    FParent: TRdcGroup;
    FElementAttributes: TRdcXmlNode;
    FProperties: TRdcXmlNode;
    FSettings: TRdcNodeSettings;
    FUnknown: TObjectList<TRdcUnknownElement>;
    function GetComment: string;
    function GetFile: TRdcFile;
    function GetName: string;
    procedure SetComment(const AValue: string);
    procedure SetName(const AValue: string);
  protected
    function PropertyOrder: TArray<string>; virtual; abstract;
    procedure SetProperty(const AName, AValue: string);
  public
    constructor Create(const AName: string); virtual;
    destructor Destroy; override;
    class constructor CreateClass;
    class destructor DestroyClass;
    /// <summary>Weergavetekst in boom en favorites-pad: groep = Name, server = DisplayName of anders Name.</summary>
    function Caption: string; virtual;
    function Effective(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
    /// <summary>Wat deze node zou erven als Inherit aan staat (beginnend bij de parent).</summary>
    function InheritedValue(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
    function EffectiveConnection: TRdcConnectionSettings;
    function EffectiveDisplay: TRdcDisplaySettings;
    function EffectiveExtras: TRdcxSettings;
    function EffectiveGateway: TRdcGatewaySettings;
    function EffectiveLocalResources: TRdcLocalResources;
    function EffectiveLogon: TRdcLogonCredentials;
    function EffectiveRemoteDesktop: TRdcRemoteDesktopSettings;
    function EffectiveRoute: TRdcxRouteSettings;
    function EffectiveExperience: TRdcxExperienceSettings;
    function EffectiveSsh: TRdcxSshSettings;
    function EffectivePsRemoting: TRdcxPsRemotingSettings;
    function EffectiveLaps: TRdcxLapsSettings;
    function EffectiveSecurity: TRdcSecuritySettings;
    /// <summary>Effectieve credentials (inclusief file-profiel) gesplitst voor de RDP-control. False bij een extern profiel of onbekend file-profiel.
    /// A logon stored only on this PC (RdcLocalLogons, issue #66) on this node or a group above it wins over the file.</summary>
    function ResolveLogon(out ADomain, AUserName: string): Boolean;
    /// <summary>The nearest node (this one, then its groups up to the file) with a logon stored only on this PC
    /// (issue #66): ASource and the raw logon (user, DOMAIN\user or UPN). False without one.</summary>
    function LocalLogonSource(out ASource: TRdcNode; out ALogon: string): Boolean;
    function IsDescendantOf(AGroup: TRdcGroup): Boolean;
    /// <summary>Pad zoals in &lt;favorites&gt;: rootnaam\groep\...\caption. Met ADuplicateSuffix: #2, #3 ... bij dubbele captions op hetzelfde niveau.</summary>
    function Path(ADuplicateSuffix: Boolean = False): string;
    /// <summary>Caption, met #n als er eerder op hetzelfde niveau een node met dezelfde caption staat.</summary>
    function PathSegment(ADuplicateSuffix: Boolean): string;
    class property AppDefaults: TRdcNodeSettings read FAppDefaults;
    property Comment: string read GetComment write SetComment;
    /// <summary>Attributen op het &lt;group&gt;/&lt;server&gt;-element zelf (normaal geen); bewaard voor round-trip.</summary>
    property ElementAttributes: TRdcXmlNode read FElementAttributes;
    /// <summary>Groep: naam. Server: hostnaam.</summary>
    property Name: string read GetName write SetName;
    property Parent: TRdcGroup read FParent;
    property Properties: TRdcXmlNode read FProperties;
    property RdcFile: TRdcFile read GetFile;
    property Settings: TRdcNodeSettings read FSettings;
    property Unknown: TObjectList<TRdcUnknownElement> read FUnknown;
  end;

  TRdcNodeClass = class of TRdcNode;

  TRdcGroup = class(TRdcNode)
  private
    FChildren: TObjectList<TRdcNode>;
    function GetChild(AIndex: Integer): TRdcNode;
    function GetCount: Integer;
    function GetExpanded: Boolean;
    procedure SetExpanded(AValue: Boolean);
  protected
    function PropertyOrder: TArray<string>; override;
  public
    constructor Create(const AName: string); override;
    destructor Destroy; override;
    function Add(ANode: TRdcNode): TRdcNode;
    procedure Insert(AIndex: Integer; ANode: TRdcNode);
    function Extract(ANode: TRdcNode): TRdcNode;
    /// <summary>Verwijdert en geeft vrij; verwijzingen in favorites/connected/recentlyUsed worden opgeruimd.</summary>
    procedure Delete(ANode: TRdcNode);
    function IndexOf(ANode: TRdcNode): Integer;
    procedure MoveHere(ANode: TRdcNode; AIndex: Integer = -1);
    procedure CollectServers(AList: TList<TRdcNode>);
    procedure CollectNodes(AList: TList<TRdcNode>);
    function FindChildByCaption(const ACaption: string; AOccurrence: Integer; APreferServer: Boolean): TRdcNode;
    property Count: Integer read GetCount;
    property Children[AIndex: Integer]: TRdcNode read GetChild; default;
    property Expanded: Boolean read GetExpanded write SetExpanded;
  end;

  TRdcServer = class(TRdcNode)
  private
    function GetDisplayName: string;
    procedure SetDisplayName(const AValue: string);
  protected
    function PropertyOrder: TArray<string>; override;
  public
    function Caption: string; override;
    /// <summary>A copy with all properties and settings (also RDCManX extras and unknown elements), not yet in a group.
    /// Not copied: the AD link (rdcmxAdItem), so a refresh never takes the copy for the original.</summary>
    function Duplicate: TRdcServer;
    property DisplayName: string read GetDisplayName write SetDisplayName;
  end;

  // --- Bestand -------------------------------------------------------------------------------------------------

  TRdcCredentialProfile = class(TRdcCredentialsSettings)
  public
    class function XmlName: string; override;
  end;

  TRdcNodeRef = record
    Path: string;
    Node: TRdcNode;
  end;

  /// <summary>&lt;favorites&gt; / &lt;connected&gt; / &lt;recentlyUsed&gt;: verwijzingen naar nodes; onherleidbare paden blijven als tekst bewaard.</summary>
  TRdcNodeRefList = class
  private
    FItems: TList<TRdcNodeRef>;
    FPresent: Boolean;
    function GetCount: Integer;
    function GetItem(AIndex: Integer): TRdcNodeRef;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(ANode: TRdcNode); overload;
    procedure AddPath(const APath: string; ANode: TRdcNode);
    procedure Clear;
    function Contains(ANode: TRdcNode): Boolean;
    procedure Remove(ANode: TRdcNode);
    /// <summary>Huidig pad: van de node als die bestaat, anders het oorspronkelijke pad.</summary>
    function CurrentPath(AIndex: Integer): string;
    property Count: Integer read GetCount;
    property Items[AIndex: Integer]: TRdcNodeRef read GetItem; default;
    /// <summary>Element stond in het bestand (ook leeg, bijv. &lt;connected /&gt;).</summary>
    property Present: Boolean read FPresent write FPresent;
  end;

  TRdcFileFormat = (ffRdg, ffRdcx);

  /// <summary>Tailscale-netwerk (RDCManX-extra, per bestand; nooit in de .rdg). Geheimen (auth key, state-sleutel)
  /// staan NIET hier maar in de wachtwoordkluis van deze pc, op Id.</summary>
  TRdcTailnetDef = class
  public
    Id: string;
    Name: string;
    /// <summary>Naam van deze pc in het tailnet; leeg = rdpclient-&lt;computernaam&gt; van de pc waarop je werkt.</summary>
    NodeHostName: string;
    /// <summary>Node verdwijnt na afsluiten; state alleen in het geheugen.</summary>
    Ephemeral: Boolean;
    /// <summary>Eigen control server (Headscale); leeg = Tailscale.</summary>
    ControlUrl: string;
    /// <summary>Lokaal adres voor de forwards; leeg = 127.0.0.2.</summary>
    LocalAddress: string;
    constructor Create;
    procedure Assign(ASource: TRdcTailnetDef);
  end;

  /// <summary>RD Gateway (RDCManX-extra, per bestand; nooit in de .rdg). Het wachtwoord staat in de kluis, op Id.</summary>
  TRdcGatewayDef = class
  public
    Id: string;
    Name: string;
    HostName: string;
    /// <summary>0 = standaard (443).</summary>
    Port: Integer;
    Usage: TRdcGatewayUsage;
    CredsMode: TRdcGatewayCredsMode;
    AuthMethod: TRdcGatewayLogonMethod;
    UserName: string;
    Domain: string;
    /// <summary>Voor later: gateway bereikbaar via dit Tailscale-netwerk (nog niet gebruikt).</summary>
    TailnetId: string;
    constructor Create;
    procedure Assign(ASource: TRdcGatewayDef);
    /// <summary>host of host:poort, zoals de RDP-control hem verwacht.</summary>
    function Address: string;
  end;

  /// <summary>WireGuard tunnel (RDCManX extra, per file; never in the .rdg). The private key and preshared key are
  /// NOT here but in this PC's vault, bound to id + endpoint + the server's public key.</summary>
  TRdcWireGuardDef = class
  public
    Id: string;
    Name: string;
    /// <summary>host:port of the WireGuard server.</summary>
    Endpoint: string;
    /// <summary>The server's public key (base64).</summary>
    ServerPublicKey: string;
    /// <summary>Own tunnel address(es), comma separated (e.g. 10.8.0.2/32).</summary>
    Addresses: string;
    /// <summary>What the server serves, comma separated CIDR ranges (e.g. 10.8.0.0/24, 192.168.10.0/24).</summary>
    AllowedIPs: string;
    /// <summary>DNS server(s) inside the tunnel, comma separated; empty = targets only by IP address.</summary>
    Dns: string;
    /// <summary>Persistent keepalive in seconds; 0 = 25.</summary>
    KeepAlive: Integer;
    /// <summary>0 = 1420.</summary>
    Mtu: Integer;
    /// <summary>Local address for the forwards; empty = 127.0.0.2.</summary>
    LocalAddress: string;
    procedure Assign(ASource: TRdcWireGuardDef);
  end;

  /// <summary>SSH jump host / bastion (RDCManX extra, per file; never in the .rdg; issue #49). The password or key
  /// passphrase is NOT here but in this PC's vault, bound to id + host:port + user.</summary>
  TRdcSshJumpDef = class
  public
    Id: string;
    Name: string;
    HostName: string;
    /// <summary>0 = 22.</summary>
    Port: Integer;
    UserName: string;
    AuthMethod: TRdcSshJumpAuth;
    /// <summary>Private key file (auth key): a local absolute path.</summary>
    KeyFile: string;
    /// <summary>The key file is protected with a passphrase (asked, or from the vault).</summary>
    KeyPassphrase: Boolean;
    /// <summary>Local address for the forwards; empty = 127.0.0.2.</summary>
    LocalAddress: string;
    procedure Assign(ASource: TRdcSshJumpDef);
    /// <summary>host:port (port 22 included), for messages and the vault binding.</summary>
    function Address: string;
  end;

  TRdcFile = class(TRdcGroup)
  private
    FFileName: string;
    FFormat: TRdcFileFormat;
    FModified: Boolean;
    FRootElement: TRdcXmlNode;
    FXmlFormat: TRdcXmlFormat;
    FProfiles: TObjectList<TRdcCredentialProfile>;
    FProfilesElement: TRdcXmlNode;
    FFavorites: TRdcNodeRefList;
    FConnected: TRdcNodeRefList;
    FRecentlyUsed: TRdcNodeRefList;
    FRootUnknown: TObjectList<TRdcUnknownElement>;
    FSidecarOrphans: TDictionary<string, string>;
    FTailnets: TObjectList<TRdcTailnetDef>;
    FGateways: TObjectList<TRdcGatewayDef>;
    FWireGuards: TObjectList<TRdcWireGuardDef>;
    FSshJumps: TObjectList<TRdcSshJumpDef>;
    FWarnings: TStringList;
    FLoadedHash: string;
    FLoadedSidecarHash: string;
    FLoadedTimestamp: TDateTime;
    FBackupMade: Boolean;
    FSidecarIgnored: Boolean;
  public
    constructor Create(const AName: string); override;
    destructor Destroy; override;
    function FindProfile(const AProfileName: string): TRdcCredentialProfile;
    /// <summary>Nieuw profiel in credentialsProfiles (zonder wachtwoord, dat wordt nooit opgeslagen).</summary>
    function AddProfile(const AProfileName, AUserName, ADomain: string): TRdcCredentialProfile;
    /// <summary>Aantal eigen secties (logonCredentials/gatewaySettings) die met scope="File" naar dit profiel verwijzen.</summary>
    function ProfileUsageCount(const AProfileName: string): Integer;
    /// <summary>Verwijzingen (scope="File") naar AOldName omzetten naar ANewName.</summary>
    procedure RenameProfileReferences(const AOldName, ANewName: string);
    /// <summary>Zoekt een node op pad (formaat van &lt;favorites&gt;); met #n-suffix voor dubbele captions.</summary>
    function FindByPath(const APath: string): TRdcNode;
    /// <summary>Opruimen van verwijzingen naar een node die verwijderd wordt (incl. subnodes).</summary>
    procedure NodeRemoved(ANode: TRdcNode);
    function FindTailnet(const AId: string): TRdcTailnetDef;
    function FindGateway(const AId: string): TRdcGatewayDef;
    function FindWireGuard(const AId: string): TRdcWireGuardDef;
    /// <summary>Nodes with an own route section that uses WireGuard tunnel AId.</summary>
    function WireGuardUsageCount(const AId: string): Integer;
    function FindSshJump(const AId: string): TRdcSshJumpDef;
    /// <summary>Nodes with an own route section that uses SSH jump host AId.</summary>
    function SshJumpUsageCount(const AId: string): Integer;
    /// <summary>Aantal eigen route-secties die naar dit netwerk / deze gateway verwijzen.</summary>
    function TailnetUsageCount(const AId: string): Integer;
    function GatewayUsageCount(const AId: string): Integer;
    property FileName: string read FFileName write FFileName;
    property Format: TRdcFileFormat read FFormat write FFormat;
    property Modified: Boolean read FModified write FModified;
    /// <summary>Het &lt;RDCMan&gt;-element zonder kinderen: attributen programVersion/schemaVersion e.d.</summary>
    property RootElement: TRdcXmlNode read FRootElement;
    property XmlFormat: TRdcXmlFormat read FXmlFormat write FXmlFormat;
    property Profiles: TObjectList<TRdcCredentialProfile> read FProfiles;
    /// <summary>Het &lt;credentialsProfiles&gt;-element (attributen), nil als het niet in het bestand stond.</summary>
    property ProfilesElement: TRdcXmlNode read FProfilesElement write FProfilesElement;
    property Favorites: TRdcNodeRefList read FFavorites;
    property Connected: TRdcNodeRefList read FConnected;
    property RecentlyUsed: TRdcNodeRefList read FRecentlyUsed;
    /// <summary>Onbekende elementen direct onder &lt;RDCMan&gt;; anker 'file', 'connected', 'favorites', 'recentlyUsed' of ''.</summary>
    property RootUnknown: TObjectList<TRdcUnknownElement> read FRootUnknown;
    /// <summary>Sidecar-entries (pad -> JSON) zonder bijbehorende node; worden ongewijzigd terug geschreven.</summary>
    property SidecarOrphans: TDictionary<string, string> read FSidecarOrphans;
    /// <summary>Tailscale-netwerken en gateways van dit bestand (sidecar / .rdcx).</summary>
    property Tailnets: TObjectList<TRdcTailnetDef> read FTailnets;
    property Gateways: TObjectList<TRdcGatewayDef> read FGateways;
    property WireGuards: TObjectList<TRdcWireGuardDef> read FWireGuards;
    property SshJumps: TObjectList<TRdcSshJumpDef> read FSshJumps;
    /// <summary>Meldingen bij laden (bijv. verwijderde wachtwoorden, onherleidbare paden).</summary>
    property Warnings: TStringList read FWarnings;
    property LoadedHash: string read FLoadedHash write FLoadedHash;
    /// <summary>Hash of the sidecar at the last load or save; '' = there was none.</summary>
    property LoadedSidecarHash: string read FLoadedSidecarHash write FLoadedSidecarHash;
    property LoadedTimestamp: TDateTime read FLoadedTimestamp write FLoadedTimestamp;
    property BackupMade: Boolean read FBackupMade write FBackupMade;
    /// <summary>The sidecar on disk could not be used (invalid JSON or a newer format): saving must not lose it.</summary>
    property SidecarIgnored: Boolean read FSidecarIgnored write FSidecarIgnored;
  end;

type
  /// <summary>Local credential profiles (RDCMan <profileName scope="Local">): defined per user on this PC, never in
  /// the file, so a shared file can name a profile and every user fills in their own account (issue #4).</summary>
  IRdcLocalProfiles = interface
    ['{6E0C3B7A-2F55-4D7B-9E2C-6C1B8D0A4F31}']
    /// <summary>The stored logon (user name, DOMAIN\user or UPN) of profile AName; False when this PC has none.</summary>
    function Find(const AName: string; out ALogon: string): Boolean;
    /// <summary>Stores (or replaces) profile AName; an empty ALogon removes it.</summary>
    procedure Store(const AName, ALogon: string);
    function Names: TArray<string>;
  end;

  /// <summary>User name and domain stored only on this PC per server, group or file (issue #66), outside the file
  /// and without a reference in it. The nearest node with a value wins over everything the file says
  /// (TRdcNode.ResolveLogon).</summary>
  IRdcLocalLogons = interface
    ['{B4F1D2E8-7C3A-4E59-A1D6-3F8E2C9B5A70}']
    /// <summary>The logon (user, DOMAIN\user or UPN) stored on this PC for exactly ANode; False when there is none.</summary>
    function Find(ANode: TRdcNode; out ALogon: string): Boolean;
    /// <summary>Stores (or replaces) the logon of ANode, a node of an open file; empty removes it.</summary>
    procedure Store(ANode: TRdcNode; const ALogon: string);
  end;

var
  /// <summary>Set by the main form (settings.json); nil in the tests and before startup.</summary>
  RdcLocalProfiles: IRdcLocalProfiles;
  /// <summary>Set by the main form (settings.json, issue #66); nil in the tests and before startup.</summary>
  RdcLocalLogons: IRdcLocalLogons;

function RdcBoolText(AValue: Boolean): string;
function RdcTextToBool(const AText: string; ADefault: Boolean): Boolean;
function RdcTextToEnum(const AText: string; const ANames: array of string; ADefault: Integer): Integer;
/// <summary>Expands %USERNAME%, %USERDOMAIN% and %USERDNSDOMAIN% (case-insensitive) to the Windows account of this
/// PC, so a shared file can say "my own account". Other variables stay as they are on purpose: a file must not pull
/// arbitrary environment values into a user name.</summary>
function RdcExpandUserVariables(const AText: string): string;
/// <summary>DOMAIN\user from the two parts (only user without a domain).</summary>
function RdcJoinLogon(const AUserName, ADomain: string): string;

implementation

uses
  System.StrUtils,
  mvr.Core.Lang;

function RdcExpandUserVariables(const AText: string): string;
const
  cVariables: array[0..2] of string = ('USERNAME', 'USERDOMAIN', 'USERDNSDOMAIN');
var
  lName: string;
begin
  Result := AText;
  if Pos('%', Result) = 0 then
    Exit;
  for lName in cVariables do
    Result := StringReplace(Result, '%' + lName + '%', GetEnvironmentVariable(lName), [rfReplaceAll, rfIgnoreCase]);
end;

function RdcJoinLogon(const AUserName, ADomain: string): string;
begin
  if (ADomain <> '') and (AUserName <> '') then
    Result := ADomain + '\' + AUserName
  else
    Result := AUserName;
end;

function RdcBoolText(AValue: Boolean): string;
begin
  if AValue then
    Result := cRdcTrue
  else
    Result := cRdcFalse;
end;

function RdcTextToBool(const AText: string; ADefault: Boolean): Boolean;
begin
  if SameText(AText, cRdcTrue) then
    Result := True
  else if SameText(AText, cRdcFalse) then
    Result := False
  else
    Result := ADefault;
end;

function RdcTextToEnum(const AText: string; const ANames: array of string; ADefault: Integer): Integer;
var
  lIndex: Integer;
begin
  for lIndex := Low(ANames) to High(ANames) do
    if SameText(ANames[lIndex], AText) then
      Exit(lIndex);
  Result := ADefault;
end;

{ TRdcSettingsGroup }

constructor TRdcSettingsGroup.Create;
begin
  inherited Create;
  FInherit := True;
  FNode := TRdcXmlNode.Create(XmlName);
end;

destructor TRdcSettingsGroup.Destroy;
begin
  FNode.Free;
  inherited Destroy;
end;

class function TRdcSettingsGroup.InRdg: Boolean;
begin
  Result := True;
end;

class function TRdcSettingsGroup.DefaultFor(const AName: string): string;
var
  lDefaults: TArray<string>;
  lIndex: Integer;
  lOrder: TArray<string>;
begin
  lOrder := ElementOrder;
  lDefaults := ElementDefaults;
  for lIndex := 0 to High(lOrder) do
    if lOrder[lIndex] = AName then
      Exit(lDefaults[lIndex]);
  Result := '';
end;

procedure TRdcSettingsGroup.Assign(ASource: TRdcSettingsGroup);
begin
  FInherit := ASource.FInherit;
  FNode.Free;
  FNode := ASource.FNode.Clone;
end;

procedure TRdcSettingsGroup.Clear;
begin
  FNode.Children.Clear;
end;

procedure TRdcSettingsGroup.ReplaceNode(ANode: TRdcXmlNode);
begin
  FNode.Free;
  FNode := ANode;
  FNode.Name := XmlName;
end;

procedure TRdcSettingsGroup.FillDefaults;
var
  lDefaults: TArray<string>;
  lIndex: Integer;
  lOrder: TArray<string>;
begin
  lOrder := ElementOrder;
  lDefaults := ElementDefaults;
  for lIndex := 0 to High(lOrder) do
    if not HasValue(lOrder[lIndex]) then
      SetChildTextOrdered(FNode, lOrder[lIndex], lDefaults[lIndex], lOrder);
end;

function TRdcSettingsGroup.HasValue(const AName: string): Boolean;
begin
  Result := FNode.FindChild(AName) <> nil;
end;

function TRdcSettingsGroup.IsEqual(AOther: TRdcSettingsGroup): Boolean;
begin
  Result := (AOther <> nil) and (FInherit = AOther.FInherit) and FNode.IsEqual(AOther.FNode);
end;

function TRdcSettingsGroup.GetValue(const AName: string): string;
begin
  Result := FNode.ChildText(AName, DefaultFor(AName));
end;

procedure TRdcSettingsGroup.SetValue(const AName, AValue: string);
begin
  SetChildTextOrdered(FNode, AName, AValue, ElementOrder);
end;

function TRdcSettingsGroup.GetBool(const AName: string): Boolean;
begin
  Result := RdcTextToBool(GetValue(AName), RdcTextToBool(DefaultFor(AName), False));
end;

procedure TRdcSettingsGroup.SetBool(const AName: string; AValue: Boolean);
begin
  SetValue(AName, RdcBoolText(AValue));
end;

function TRdcSettingsGroup.GetInt(const AName: string): Integer;
begin
  Result := StrToIntDef(GetValue(AName), StrToIntDef(DefaultFor(AName), 0));
end;

procedure TRdcSettingsGroup.SetInt(const AName: string; AValue: Integer);
begin
  SetValue(AName, IntToStr(AValue));
end;

{ TRdcCredentialsSettings }

class function TRdcCredentialsSettings.ElementOrder: TArray<string>;
begin
  Result := ['profileName', 'userName', 'password', 'domain'];
end;

class function TRdcCredentialsSettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcCustomProfileName, '', '', ''];
end;

procedure TRdcCredentialsSettings.FillDefaults;
var
  lProfile: TRdcXmlNode;
begin
  inherited FillDefaults;
  lProfile := Node.FindChild('profileName');
  if (lProfile <> nil) and not lProfile.HasAttribute('scope') then
    lProfile.SetAttribute('scope', cRdcProfileScopeNames[psLocal]);
end;

function TRdcCredentialsSettings.GetDomain: string;
begin
  Result := GetValue('domain');
end;

function TRdcCredentialsSettings.GetProfileName: string;
begin
  Result := GetValue('profileName');
end;

function TRdcCredentialsSettings.GetProfileScope: TRdcProfileScope;
var
  lProfile: TRdcXmlNode;
begin
  lProfile := Node.FindChild('profileName');
  if lProfile <> nil then
    Result := TRdcProfileScope(RdcTextToEnum(lProfile.GetAttribute('scope'), cRdcProfileScopeNames, Ord(psLocal)))
  else
    Result := psLocal;
end;

function TRdcCredentialsSettings.GetUserName: string;
begin
  Result := GetValue('userName');
end;

procedure TRdcCredentialsSettings.SetDomain(const AValue: string);
begin
  SetValue('domain', AValue);
end;

procedure TRdcCredentialsSettings.SetProfileName(const AValue: string);
begin
  SetValue('profileName', AValue);
  if not Node.FindChild('profileName').HasAttribute('scope') then
    Node.FindChild('profileName').SetAttribute('scope', cRdcProfileScopeNames[psLocal]);
end;

procedure TRdcCredentialsSettings.SetProfileScope(AValue: TRdcProfileScope);
begin
  if Node.FindChild('profileName') = nil then
    SetValue('profileName', cRdcCustomProfileName);
  Node.FindChild('profileName').SetAttribute('scope', cRdcProfileScopeNames[AValue]);
end;

procedure TRdcCredentialsSettings.SetUserName(const AValue: string);
begin
  SetValue('userName', AValue);
end;

function TRdcCredentialsSettings.IsCustom: Boolean;
begin
  Result := (ProfileScope = psLocal) and SameText(ProfileName, cRdcCustomProfileName);
end;

function TRdcCredentialsSettings.IsFileProfile: Boolean;
begin
  Result := ProfileScope = psFile;
end;

function TRdcCredentialsSettings.IsExternalProfile: Boolean;
begin
  Result := (ProfileScope = psLocal) and not SameText(ProfileName, cRdcCustomProfileName);
end;

class procedure TRdcCredentialsSettings.SplitLogon(const ARawUserName, ARawDomain: string; out ADomain, AUserName: string);
var
  lSlash: Integer;
begin
  lSlash := Pos('\', ARawUserName);
  if lSlash > 0 then
  begin
    // DOMEIN\gebruiker (ook .\gebruiker voor een lokaal account): het voorvoegsel wint, geen dubbel domein.
    ADomain := Copy(ARawUserName, 1, lSlash - 1);
    AUserName := Copy(ARawUserName, lSlash + 1, MaxInt);
  end
  else if Pos('@', ARawUserName) > 0 then
  begin
    // UPN (gebruiker@domein): domein leeg laten.
    ADomain := '';
    AUserName := ARawUserName;
  end
  else
  begin
    ADomain := ARawDomain;
    AUserName := ARawUserName;
  end;
end;

{ TRdcLogonCredentials }

class function TRdcLogonCredentials.XmlName: string;
begin
  Result := 'logonCredentials';
end;

{ TRdcCredentialProfile }

class function TRdcCredentialProfile.XmlName: string;
begin
  Result := 'credentialsProfile';
end;

{ TRdcConnectionSettings }

class function TRdcConnectionSettings.XmlName: string;
begin
  Result := 'connectionSettings';
end;

class function TRdcConnectionSettings.ElementOrder: TArray<string>;
begin
  Result := ['connectToConsole', 'startProgram', 'workingDir', 'port', 'loadBalanceInfo'];
end;

class function TRdcConnectionSettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcFalse, '', '', '3389', ''];
end;

function TRdcConnectionSettings.ConnectToConsole: Boolean;
begin
  Result := GetBool('connectToConsole');
end;

function TRdcConnectionSettings.LoadBalanceInfo: string;
begin
  Result := GetValue('loadBalanceInfo');
end;

function TRdcConnectionSettings.Port: Integer;
begin
  Result := GetInt('port');
end;

procedure TRdcConnectionSettings.SetPort(AValue: Integer);
begin
  SetInt('port', AValue);
end;

function TRdcConnectionSettings.StartProgram: string;
begin
  Result := GetValue('startProgram');
end;

function TRdcConnectionSettings.WorkingDir: string;
begin
  Result := GetValue('workingDir');
end;

{ TRdcGatewaySettings }

class function TRdcGatewaySettings.XmlName: string;
begin
  Result := 'gatewaySettings';
end;

class function TRdcGatewaySettings.ElementOrder: TArray<string>;
begin
  Result := ['enabled', 'hostName', 'logonMethod', 'localBypass', 'credSharing', 'profileName', 'userName', 'password', 'domain'];
end;

class function TRdcGatewaySettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcFalse, '', 'Any', cRdcTrue, cRdcTrue, cRdcCustomProfileName, '', '', ''];
end;

procedure TRdcGatewaySettings.FillDefaults;
var
  lProfile: TRdcXmlNode;
begin
  inherited FillDefaults;
  lProfile := Node.FindChild('profileName');
  if (lProfile <> nil) and not lProfile.HasAttribute('scope') then
    lProfile.SetAttribute('scope', cRdcProfileScopeNames[psLocal]);
end;

function TRdcGatewaySettings.Enabled: Boolean;
begin
  Result := GetBool('enabled');
end;

function TRdcGatewaySettings.HostName: string;
begin
  Result := GetValue('hostName');
end;

function TRdcGatewaySettings.LocalBypass: Boolean;
begin
  Result := GetBool('localBypass');
end;

function TRdcGatewaySettings.CredSharing: Boolean;
begin
  Result := GetBool('credSharing');
end;

function TRdcGatewaySettings.LogonMethod: TRdcGatewayLogonMethod;
begin
  Result := TRdcGatewayLogonMethod(RdcTextToEnum(GetValue('logonMethod'), cRdcGatewayLogonMethodNames, Ord(glmAny)));
end;

function TRdcGatewaySettings.UserName: string;
begin
  Result := GetValue('userName');
end;

function TRdcGatewaySettings.Domain: string;
begin
  Result := GetValue('domain');
end;

{ TRdcRemoteDesktopSettings }

class function TRdcRemoteDesktopSettings.XmlName: string;
begin
  Result := 'remoteDesktop';
end;

class function TRdcRemoteDesktopSettings.ElementOrder: TArray<string>;
begin
  Result := ['size', 'sameSizeAsClientArea', 'fullScreen', 'colorDepth'];
end;

class function TRdcRemoteDesktopSettings.ElementDefaults: TArray<string>;
begin
  Result := ['1024 x 768', cRdcFalse, cRdcFalse, '24'];
end;

function ParseSize(const AText: string; out AWidth, AHeight: Integer): Boolean;
var
  lParts: TArray<string>;
begin
  // RDCMan schrijft "1920 x 1080".
  lParts := AText.ToLower.Split(['x']);
  Result := (Length(lParts) = 2) and TryStrToInt(Trim(lParts[0]), AWidth) and TryStrToInt(Trim(lParts[1]), AHeight);
end;

function TRdcRemoteDesktopSettings.Width: Integer;
var
  lHeight: Integer;
begin
  if not ParseSize(GetValue('size'), Result, lHeight) then
    ParseSize(DefaultFor('size'), Result, lHeight);
end;

function TRdcRemoteDesktopSettings.Height: Integer;
var
  lWidth: Integer;
begin
  if not ParseSize(GetValue('size'), lWidth, Result) then
    ParseSize(DefaultFor('size'), lWidth, Result);
end;

procedure TRdcRemoteDesktopSettings.SetSize(AWidth, AHeight: Integer);
begin
  SetValue('size', Format('%d x %d', [AWidth, AHeight]));
end;

function TRdcRemoteDesktopSettings.GetColorDepth: Integer;
begin
  Result := GetInt('colorDepth');
end;

function TRdcRemoteDesktopSettings.GetFullScreen: Boolean;
begin
  Result := GetBool('fullScreen');
end;

function TRdcRemoteDesktopSettings.GetSameSizeAsClientArea: Boolean;
begin
  Result := GetBool('sameSizeAsClientArea');
end;

procedure TRdcRemoteDesktopSettings.SetColorDepth(AValue: Integer);
begin
  SetInt('colorDepth', AValue);
end;

procedure TRdcRemoteDesktopSettings.SetFullScreen(AValue: Boolean);
begin
  SetBool('fullScreen', AValue);
end;

procedure TRdcRemoteDesktopSettings.SetSameSizeAsClientArea(AValue: Boolean);
begin
  SetBool('sameSizeAsClientArea', AValue);
end;

{ TRdcLocalResources }

class function TRdcLocalResources.XmlName: string;
begin
  Result := 'localResources';
end;

class function TRdcLocalResources.ElementOrder: TArray<string>;
begin
  Result := ['audioRedirection', 'audioRedirectionQuality', 'audioCaptureRedirection', 'keyboardHook', 'redirectClipboard', 'redirectDrives', 'redirectDrivesList', 'redirectPrinters', 'redirectPorts', 'redirectSmartCards', 'redirectPnpDevices'];
end;

class function TRdcLocalResources.ElementDefaults: TArray<string>;
begin
  Result := ['Client', 'Dynamic', 'DoNotRecord', 'FullScreenClient', cRdcTrue, cRdcFalse, '', cRdcFalse, cRdcFalse, cRdcTrue, cRdcFalse];
end;

function TRdcLocalResources.AudioRedirection: TRdcAudioRedirection;
begin
  Result := TRdcAudioRedirection(RdcTextToEnum(GetValue('audioRedirection'), cRdcAudioRedirectionNames, Ord(arClient)));
end;

function TRdcLocalResources.AudioQuality: TRdcAudioQuality;
begin
  Result := TRdcAudioQuality(RdcTextToEnum(GetValue('audioRedirectionQuality'), cRdcAudioQualityNames, Ord(aqDynamic)));
end;

function TRdcLocalResources.AudioCapture: TRdcAudioCapture;
begin
  Result := TRdcAudioCapture(RdcTextToEnum(GetValue('audioCaptureRedirection'), cRdcAudioCaptureNames, Ord(acDoNotRecord)));
end;

function TRdcLocalResources.KeyboardHook: TRdcKeyboardHook;
begin
  Result := TRdcKeyboardHook(RdcTextToEnum(GetValue('keyboardHook'), cRdcKeyboardHookNames, Ord(khFullScreenClient)));
end;

function TRdcLocalResources.RedirectClipboard: Boolean;
begin
  Result := GetBool('redirectClipboard');
end;

function TRdcLocalResources.RedirectDrives: Boolean;
begin
  Result := GetBool('redirectDrives');
end;

function TRdcLocalResources.RedirectPrinters: Boolean;
begin
  Result := GetBool('redirectPrinters');
end;

function TRdcLocalResources.RedirectPorts: Boolean;
begin
  Result := GetBool('redirectPorts');
end;

function TRdcLocalResources.RedirectSmartCards: Boolean;
begin
  Result := GetBool('redirectSmartCards');
end;

function TRdcLocalResources.RedirectPnpDevices: Boolean;
begin
  Result := GetBool('redirectPnpDevices');
end;

{ TRdcSecuritySettings }

class function TRdcSecuritySettings.XmlName: string;
begin
  Result := 'securitySettings';
end;

class function TRdcSecuritySettings.ElementOrder: TArray<string>;
begin
  Result := ['authentication'];
end;

class function TRdcSecuritySettings.ElementDefaults: TArray<string>;
begin
  Result := ['Warn'];
end;

function TRdcSecuritySettings.Authentication: TRdcAuthentication;
begin
  Result := TRdcAuthentication(RdcTextToEnum(GetValue('authentication'), cRdcAuthenticationNames, Ord(auWarn)));
end;

procedure TRdcSecuritySettings.SetAuthentication(AValue: TRdcAuthentication);
begin
  SetValue('authentication', cRdcAuthenticationNames[AValue]);
end;

{ TRdcDisplaySettings }

class function TRdcDisplaySettings.XmlName: string;
begin
  Result := 'displaySettings';
end;

class function TRdcDisplaySettings.ElementOrder: TArray<string>;
begin
  Result := ['liveThumbnailUpdates', 'allowThumbnailSessionInteraction', 'showDisconnectedThumbnails', 'thumbnailScale', 'smartSizeDockedWindows', 'smartSizeUndockedWindows'];
end;

class function TRdcDisplaySettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcTrue, cRdcFalse, cRdcTrue, '1', 'None', 'None'];
end;

function TRdcDisplaySettings.LiveThumbnailUpdates: Boolean;
begin
  Result := GetBool('liveThumbnailUpdates');
end;

function TRdcDisplaySettings.AllowThumbnailSessionInteraction: Boolean;
begin
  Result := GetBool('allowThumbnailSessionInteraction');
end;

function TRdcDisplaySettings.ShowDisconnectedThumbnails: Boolean;
begin
  Result := GetBool('showDisconnectedThumbnails');
end;

function TRdcDisplaySettings.ThumbnailScale: Integer;
begin
  Result := GetInt('thumbnailScale');
end;

function TRdcDisplaySettings.SmartSizeDockedWindows: TRdcSmartSize;
begin
  Result := TRdcSmartSize(RdcTextToEnum(GetValue('smartSizeDockedWindows'), cRdcSmartSizeNames, Ord(ssNone)));
end;

function TRdcDisplaySettings.SmartSizeUndockedWindows: TRdcSmartSize;
begin
  Result := TRdcSmartSize(RdcTextToEnum(GetValue('smartSizeUndockedWindows'), cRdcSmartSizeNames, Ord(ssNone)));
end;

{ TRdcEncryptionSettings }

class function TRdcEncryptionSettings.XmlName: string;
begin
  Result := 'encryptionSettings';
end;

class function TRdcEncryptionSettings.ElementOrder: TArray<string>;
begin
  Result := ['encryptionMethod', 'credentialName', 'credentialData'];
end;

class function TRdcEncryptionSettings.ElementDefaults: TArray<string>;
begin
  Result := ['LogonCredentials', '', ''];
end;

function TRdcEncryptionSettings.EncryptionMethod: TRdcEncryptionMethod;
begin
  Result := TRdcEncryptionMethod(RdcTextToEnum(GetValue('encryptionMethod'), cRdcEncryptionMethodNames, Ord(emLogonCredentials)));
end;

{ TRdcxSettings }

class function TRdcxSettings.XmlName: string;
begin
  Result := 'rdcmx';
end;

class function TRdcxSettings.ElementOrder: TArray<string>;
begin
  Result := ['displayMode', 'resizeDebounceMs', 'reconnectOnResizeFallback', 'desktopScale'];
end;

class function TRdcxSettings.ElementDefaults: TArray<string>;
begin
  Result := ['Dynamic', '400', cRdcTrue, '0'];
end;

class function TRdcxSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxSettings.GetDesktopScale: Integer;
begin
  Result := GetInt('desktopScale');
  if (Result <> 0) and ((Result < 100) or (Result > 500)) then
    Result := 0;
end;

procedure TRdcxSettings.SetDesktopScale(AValue: Integer);
begin
  SetInt('desktopScale', AValue);
end;

function TRdcxSettings.GetDisplayMode: TRdcDisplayMode;
begin
  Result := TRdcDisplayMode(RdcTextToEnum(GetValue('displayMode'), cRdcDisplayModeNames, Ord(dmDynamic)));
end;

procedure TRdcxSettings.SetDisplayMode(AValue: TRdcDisplayMode);
begin
  SetValue('displayMode', cRdcDisplayModeNames[AValue]);
end;

function TRdcxSettings.GetResizeDebounceMs: Integer;
begin
  Result := GetInt('resizeDebounceMs');
end;

procedure TRdcxSettings.SetResizeDebounceMs(AValue: Integer);
begin
  SetInt('resizeDebounceMs', AValue);
end;

function TRdcxSettings.GetReconnectOnResizeFallback: Boolean;
begin
  Result := GetBool('reconnectOnResizeFallback');
end;

procedure TRdcxSettings.SetReconnectOnResizeFallback(AValue: Boolean);
begin
  SetBool('reconnectOnResizeFallback', AValue);
end;

{ TRdcxHostSettings }

class function TRdcxHostSettings.XmlName: string;
begin
  Result := 'rdcmxHost';
end;

class function TRdcxHostSettings.ElementOrder: TArray<string>;
begin
  Result := ['macAddress', 'wolBroadcast', 'wolPort'];
end;

class function TRdcxHostSettings.ElementDefaults: TArray<string>;
begin
  Result := ['', '255.255.255.255', '9'];
end;

class function TRdcxHostSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxHostSettings.GetMacAddress: string;
begin
  Result := GetValue('macAddress');
end;

function TRdcxHostSettings.GetWolBroadcast: string;
begin
  Result := GetValue('wolBroadcast');
end;

function TRdcxHostSettings.GetWolPort: Integer;
begin
  Result := GetInt('wolPort');
end;

procedure TRdcxHostSettings.SetMacAddress(const AValue: string);
begin
  SetValue('macAddress', AValue);
end;

procedure TRdcxHostSettings.SetWolBroadcast(const AValue: string);
begin
  SetValue('wolBroadcast', AValue);
end;

procedure TRdcxHostSettings.SetWolPort(AValue: Integer);
begin
  SetInt('wolPort', AValue);
end;

{ TRdcxAdSettings }

class function TRdcxAdSettings.XmlName: string;
begin
  Result := 'rdcmxAd';
end;

class function TRdcxAdSettings.ElementOrder: TArray<string>;
begin
  Result := ['ouDn', 'server', 'subOus', 'skipDisabled', 'nameFilter', 'refreshOnOpen', 'dnsSuffixes'];
end;

class function TRdcxAdSettings.ElementDefaults: TArray<string>;
begin
  Result := ['', '', cRdcTrue, cRdcTrue, '', cRdcFalse, ''];
end;

class function TRdcxAdSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxAdSettings.GetOuDn: string;
begin
  Result := Trim(GetValue('ouDn'));
end;

procedure TRdcxAdSettings.SetOuDn(const AValue: string);
begin
  SetValue('ouDn', AValue);
end;

function TRdcxAdSettings.Server: string;
begin
  Result := Trim(GetValue('server'));
end;

function TRdcxAdSettings.SubOus: Boolean;
begin
  Result := GetBool('subOus');
end;

function TRdcxAdSettings.SkipDisabled: Boolean;
begin
  Result := GetBool('skipDisabled');
end;

function TRdcxAdSettings.NameFilter: string;
begin
  Result := Trim(GetValue('nameFilter'));
end;

function TRdcxAdSettings.RefreshOnOpen: Boolean;
begin
  Result := GetBool('refreshOnOpen');
end;

function TRdcxAdSettings.DnsSuffixes: TArray<string>;
var
  lPart: string;
begin
  Result := [];
  for lPart in GetValue('dnsSuffixes').Split([';', ',']) do
    if Trim(lPart) <> '' then
      Result := Result + [LowerCase(Trim(lPart).Trim(['.']))];
end;

function TRdcxAdSettings.IsLinked: Boolean;
begin
  Result := not Inherit and (OuDn <> '');
end;

{ TRdcxAdItemSettings }

class function TRdcxAdItemSettings.XmlName: string;
begin
  Result := 'rdcmxAdItem';
end;

class function TRdcxAdItemSettings.ElementOrder: TArray<string>;
begin
  Result := ['dn'];
end;

class function TRdcxAdItemSettings.ElementDefaults: TArray<string>;
begin
  Result := [''];
end;

class function TRdcxAdItemSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxAdItemSettings.GetDn: string;
begin
  if Inherit then
    Result := ''
  else
    Result := GetValue('dn');
end;

procedure TRdcxAdItemSettings.SetDn(const AValue: string);
begin
  Inherit := AValue = '';
  if Inherit then
    Clear
  else
    SetValue('dn', AValue);
end;

{ TRdcxProtocolSettings }

class function TRdcxProtocolSettings.XmlName: string;
begin
  Result := 'rdcmxProtocol';
end;

class function TRdcxProtocolSettings.ElementOrder: TArray<string>;
begin
  Result := ['protocol', 'shell', 'startCommand', 'startFolder', 'runAsAdmin'];
end;

class function TRdcxProtocolSettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcProtocolRdp, cRdcShellPowerShell, '', '', cRdcFalse];
end;

class function TRdcxProtocolSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxProtocolSettings.GetProtocol: string;
begin
  if Inherit then
    Exit(cRdcProtocolRdp);
  Result := Trim(GetValue('protocol'));
  if Result = '' then
    Result := cRdcProtocolRdp;
end;

procedure TRdcxProtocolSettings.SetProtocol(const AValue: string);
begin
  Inherit := False;
  SetValue('protocol', AValue);
end;

function TRdcxProtocolSettings.GetShell: string;
begin
  Result := Trim(GetValue('shell'));
  if Result = '' then
    Result := cRdcShellPowerShell;
end;

procedure TRdcxProtocolSettings.SetShell(const AValue: string);
begin
  Inherit := False;
  SetValue('shell', AValue);
end;

function TRdcxProtocolSettings.GetStartCommand: string;
begin
  Result := Trim(GetValue('startCommand'));
end;

procedure TRdcxProtocolSettings.SetStartCommand(const AValue: string);
begin
  Inherit := False;
  SetValue('startCommand', AValue);
end;

function TRdcxProtocolSettings.GetStartFolder: string;
begin
  Result := Trim(GetValue('startFolder'));
end;

procedure TRdcxProtocolSettings.SetStartFolder(const AValue: string);
begin
  Inherit := False;
  SetValue('startFolder', AValue);
end;

function TRdcxProtocolSettings.GetRunAsAdmin: Boolean;
begin
  Result := IsShell and GetBool('runAsAdmin');
end;

procedure TRdcxProtocolSettings.SetRunAsAdmin(AValue: Boolean);
begin
  Inherit := False;
  SetBool('runAsAdmin', AValue);
end;

function TRdcxProtocolSettings.IsShell: Boolean;
begin
  Result := SameText(Protocol, cRdcProtocolShell);
end;

function TRdcxProtocolSettings.IsSsh: Boolean;
begin
  Result := SameText(Protocol, cRdcProtocolSsh);
end;

function TRdcxProtocolSettings.IsPsRemoting: Boolean;
begin
  Result := SameText(Protocol, cRdcProtocolPsRemoting);
end;

function TRdcxProtocolSettings.IsTerminal: Boolean;
begin
  Result := IsShell or IsSsh or IsPsRemoting;
end;

{ TRdcxSshSettings }

class function TRdcxSshSettings.XmlName: string;
begin
  Result := 'rdcmxSsh';
end;

class function TRdcxSshSettings.ElementOrder: TArray<string>;
begin
  Result := ['port', 'userName', 'identityFile', 'jumpHost', 'sshAgent'];
end;

class function TRdcxSshSettings.ElementDefaults: TArray<string>;
begin
  Result := ['22', '', '', '', cRdcSshAgentDefault];
end;

class function TRdcxSshSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxSshSettings.Port: Integer;
begin
  Result := GetInt('port');
end;

function TRdcxSshSettings.UserName: string;
begin
  Result := Trim(GetValue('userName'));
end;

function TRdcxSshSettings.IdentityFile: string;
begin
  Result := Trim(GetValue('identityFile'));
end;

function TRdcxSshSettings.JumpHost: string;
begin
  Result := Trim(GetValue('jumpHost'));
end;

function TRdcxSshSettings.Agent: string;
begin
  Result := LowerCase(Trim(GetValue('sshAgent')));
  if (Result <> cRdcSshAgentPageant) and (Result <> cRdcSshAgentNone) then
    Result := cRdcSshAgentDefault;
end;

{ TRdcxLapsSettings }

class function TRdcxLapsSettings.XmlName: string;
begin
  Result := 'rdcmxLaps';
end;

class function TRdcxLapsSettings.ElementOrder: TArray<string>;
begin
  // Own element names, so the per-element hints stay unambiguous.
  Result := ['lapsEnabled', 'lapsLegacyAccount', 'lapsServer', 'lapsUser'];
end;

class function TRdcxLapsSettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcFalse, 'Administrator', '', ''];
end;

class function TRdcxLapsSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxLapsSettings.Enabled: Boolean;
begin
  Result := GetBool('lapsEnabled');
end;

function TRdcxLapsSettings.LegacyAccount: string;
begin
  Result := Trim(GetValue('lapsLegacyAccount'));
  if Result = '' then
    Result := 'Administrator';
end;

function TRdcxLapsSettings.Server: string;
begin
  Result := Trim(GetValue('lapsServer'));
end;

function TRdcxLapsSettings.UserName: string;
begin
  Result := Trim(GetValue('lapsUser'));
end;

{ TRdcxPsRemotingSettings }

class function TRdcxPsRemotingSettings.XmlName: string;
begin
  Result := 'rdcmxPsRemoting';
end;

class function TRdcxPsRemotingSettings.ElementOrder: TArray<string>;
begin
  // Element names differ from other sections (remotePort, psAuthentication, remoteUser), so the per-element hints stay unambiguous.
  Result := ['transport', 'remotePort', 'psAuthentication', 'remoteUser', 'configurationName', 'client'];
end;

class function TRdcxPsRemotingSettings.ElementDefaults: TArray<string>;
begin
  Result := [cRdcPsTransportHttps, '0', cRdcPsAuthDefault, '', '', cRdcShellPowerShell];
end;

class function TRdcxPsRemotingSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxPsRemotingSettings.UseSsl: Boolean;
begin
  Result := not SameText(Trim(GetValue('transport')), cRdcPsTransportHttp);
end;

function TRdcxPsRemotingSettings.Port: Integer;
begin
  Result := GetInt('remotePort');
  if Result <= 0 then
    if UseSsl then
      Result := 5986
    else
      Result := 5985;
end;

function TRdcxPsRemotingSettings.Authentication: string;
begin
  Result := LowerCase(Trim(GetValue('psAuthentication')));
  if Result = '' then
    Result := cRdcPsAuthDefault;
end;

function TRdcxPsRemotingSettings.UserName: string;
begin
  Result := Trim(GetValue('remoteUser'));
end;

function TRdcxPsRemotingSettings.ConfigurationName: string;
begin
  Result := Trim(GetValue('configurationName'));
end;

function TRdcxPsRemotingSettings.Client: string;
begin
  if SameText(Trim(GetValue('client')), cRdcShellPwsh) then
    Result := cRdcShellPwsh
  else
    Result := cRdcShellPowerShell;
end;

{ TRdcxExperienceSettings }

class function TRdcxExperienceSettings.XmlName: string;
begin
  Result := 'rdcmxExperience';
end;

class function TRdcxExperienceSettings.ElementOrder: TArray<string>;
begin
  Result := ['connectionSpeed', 'desktopBackground', 'fontSmoothing', 'desktopComposition', 'showWindowContents', 'menuAnimations', 'visualStyles', 'bitmapCaching', 'autoReconnect', 'keepAlive', 'connectTimeout'];
end;

class function TRdcxExperienceSettings.ElementDefaults: TArray<string>;
begin
  // As mstsc with "detect connection quality automatically": everything on, bitmap cache off, reconnect on.
  Result := ['Auto', cRdcTrue, cRdcTrue, cRdcTrue, cRdcTrue, cRdcTrue, cRdcTrue, cRdcFalse, cRdcTrue, cRdcFalse, '0'];
end;

class function TRdcxExperienceSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxExperienceSettings.ConnectionSpeed: TRdcConnectionSpeed;
begin
  Result := TRdcConnectionSpeed(RdcTextToEnum(GetValue('connectionSpeed'), cRdcConnectionSpeedNames, Ord(csAuto)));
end;

function TRdcxExperienceSettings.DesktopBackground: Boolean;
begin
  Result := GetBool('desktopBackground');
end;

function TRdcxExperienceSettings.FontSmoothing: Boolean;
begin
  Result := GetBool('fontSmoothing');
end;

function TRdcxExperienceSettings.DesktopComposition: Boolean;
begin
  Result := GetBool('desktopComposition');
end;

function TRdcxExperienceSettings.ShowWindowContents: Boolean;
begin
  Result := GetBool('showWindowContents');
end;

function TRdcxExperienceSettings.MenuAnimations: Boolean;
begin
  Result := GetBool('menuAnimations');
end;

function TRdcxExperienceSettings.VisualStyles: Boolean;
begin
  Result := GetBool('visualStyles');
end;

function TRdcxExperienceSettings.BitmapCaching: Boolean;
begin
  Result := GetBool('bitmapCaching');
end;

function TRdcxExperienceSettings.AutoReconnect: Boolean;
begin
  Result := GetBool('autoReconnect');
end;

function TRdcxExperienceSettings.KeepAlive: Boolean;
begin
  Result := GetBool('keepAlive');
end;

function TRdcxExperienceSettings.ConnectTimeout: Integer;
begin
  Result := GetInt('connectTimeout');
  if Result < 0 then
    Result := 0
  else if Result > cRdcMaxConnectTimeout then
    Result := cRdcMaxConnectTimeout;
end;

function TRdcxExperienceSettings.Options: TRdcExperienceOptions;
var
  lOption: TRdcExperienceOption;
begin
  Result := [];
  for lOption := Low(TRdcExperienceOption) to High(TRdcExperienceOption) do
    if GetBool(cRdcExperienceElements[lOption]) then
      Include(Result, lOption);
end;

class function TRdcxExperienceSettings.PresetFor(ASpeed: TRdcConnectionSpeed): TRdcExperienceOptions;
begin
  case ASpeed of
    csModem:
      Result := [];
    csLowBroadband:
      Result := [eoVisualStyles];
    csSatellite:
      Result := [eoDesktopComposition, eoVisualStyles];
    csHighBroadband:
      Result := [eoFontSmoothing, eoDesktopComposition, eoShowWindowContents, eoVisualStyles];
  else
    Result := [Low(TRdcExperienceOption)..High(TRdcExperienceOption)]; // Auto, WAN, LAN
  end;
end;

function TRdcxExperienceSettings.PerformanceFlags: Integer;
const
  TS_PERF_DISABLE_WALLPAPER = $00000001;
  TS_PERF_DISABLE_FULLWINDOWDRAG = $00000002;
  TS_PERF_DISABLE_MENUANIMATIONS = $00000004;
  TS_PERF_DISABLE_THEMING = $00000008;
  TS_PERF_ENABLE_FONT_SMOOTHING = $00000080;
  TS_PERF_ENABLE_DESKTOP_COMPOSITION = $00000100;
var
  lOptions: TRdcExperienceOptions;
begin
  lOptions := Options;
  Result := 0;
  if not (eoDesktopBackground in lOptions) then
    Result := Result or TS_PERF_DISABLE_WALLPAPER;
  if not (eoShowWindowContents in lOptions) then
    Result := Result or TS_PERF_DISABLE_FULLWINDOWDRAG;
  if not (eoMenuAnimations in lOptions) then
    Result := Result or TS_PERF_DISABLE_MENUANIMATIONS;
  if not (eoVisualStyles in lOptions) then
    Result := Result or TS_PERF_DISABLE_THEMING;
  if eoFontSmoothing in lOptions then
    Result := Result or TS_PERF_ENABLE_FONT_SMOOTHING;
  if eoDesktopComposition in lOptions then
    Result := Result or TS_PERF_ENABLE_DESKTOP_COMPOSITION;
end;

function TRdcxExperienceSettings.NetworkConnectionType: Cardinal;
begin
  if ConnectionSpeed = csAuto then
    Result := 7
  else
    Result := Cardinal(Ord(ConnectionSpeed));
end;

{ TRdcxRouteSettings }

class function TRdcxRouteSettings.XmlName: string;
begin
  Result := 'rdcmxRoute';
end;

class function TRdcxRouteSettings.ElementOrder: TArray<string>;
begin
  Result := ['route', 'tailnetId', 'tailnetHost', 'gatewayId', 'wireguardId', 'wireguardHost', 'sshJumpId', 'sshJumpHost', 'ping'];
end;

class function TRdcxRouteSettings.ElementDefaults: TArray<string>;
begin
  Result := ['Direct', '', '', '', '', '', '', '', cRdcFalse];
end;

function TRdcxRouteSettings.GetPingEnabled: Boolean;
begin
  Result := GetBool('ping');
end;

procedure TRdcxRouteSettings.SetPingEnabled(AValue: Boolean);
begin
  SetBool('ping', AValue);
end;


class function TRdcxRouteSettings.InRdg: Boolean;
begin
  Result := False;
end;

function TRdcxRouteSettings.GetRouteId: string;
begin
  Result := Trim(GetValue('route'));
  if Result = '' then
    Result := cRdcRouteDirect;
end;

procedure TRdcxRouteSettings.SetRouteId(const AValue: string);
begin
  SetValue('route', AValue);
end;

function TRdcxRouteSettings.GetTailnetId: string;
begin
  Result := GetValue('tailnetId');
end;

procedure TRdcxRouteSettings.SetTailnetId(const AValue: string);
begin
  SetValue('tailnetId', AValue);
end;

function TRdcxRouteSettings.GetTailnetHost: string;
begin
  Result := GetValue('tailnetHost');
end;

procedure TRdcxRouteSettings.SetTailnetHost(const AValue: string);
begin
  SetValue('tailnetHost', AValue);
end;

function TRdcxRouteSettings.GetGatewayId: string;
begin
  Result := GetValue('gatewayId');
end;

procedure TRdcxRouteSettings.SetGatewayId(const AValue: string);
begin
  SetValue('gatewayId', AValue);
end;

function TRdcxRouteSettings.GetWireGuardId: string;
begin
  Result := GetValue('wireguardId');
end;

procedure TRdcxRouteSettings.SetWireGuardId(const AValue: string);
begin
  SetValue('wireguardId', AValue);
end;

function TRdcxRouteSettings.GetWireGuardHost: string;
begin
  Result := GetValue('wireguardHost');
end;

procedure TRdcxRouteSettings.SetWireGuardHost(const AValue: string);
begin
  SetValue('wireguardHost', AValue);
end;

function TRdcxRouteSettings.GetSshJumpId: string;
begin
  Result := GetValue('sshJumpId');
end;

procedure TRdcxRouteSettings.SetSshJumpId(const AValue: string);
begin
  SetValue('sshJumpId', AValue);
end;

function TRdcxRouteSettings.GetSshJumpHost: string;
begin
  Result := GetValue('sshJumpHost');
end;

procedure TRdcxRouteSettings.SetSshJumpHost(const AValue: string);
begin
  SetValue('sshJumpHost', AValue);
end;

{ TRdcNodeSettings }

constructor TRdcNodeSettings.Create(AInherit: Boolean);
var
  lGroup: TRdcSettingsGroup;
begin
  inherited Create;
  FGroups := TObjectList<TRdcSettingsGroup>.Create(True);
  // Volgorde = volgorde in de .rdg.
  FGroups.Add(TRdcLogonCredentials.Create);
  FGroups.Add(TRdcConnectionSettings.Create);
  FGroups.Add(TRdcGatewaySettings.Create);
  FGroups.Add(TRdcRemoteDesktopSettings.Create);
  FGroups.Add(TRdcLocalResources.Create);
  FGroups.Add(TRdcSecuritySettings.Create);
  FGroups.Add(TRdcDisplaySettings.Create);
  FGroups.Add(TRdcEncryptionSettings.Create);
  FGroups.Add(TRdcxSettings.Create);
  FGroups.Add(TRdcxHostSettings.Create);
  FGroups.Add(TRdcxRouteSettings.Create);
  FGroups.Add(TRdcxExperienceSettings.Create);
  FGroups.Add(TRdcxAdSettings.Create);
  FGroups.Add(TRdcxAdItemSettings.Create);
  FGroups.Add(TRdcxProtocolSettings.Create);
  FGroups.Add(TRdcxSshSettings.Create);
  FGroups.Add(TRdcxPsRemotingSettings.Create);
  FGroups.Add(TRdcxLapsSettings.Create);
  for lGroup in FGroups do
    lGroup.Inherit := AInherit;
end;

destructor TRdcNodeSettings.Destroy;
begin
  FGroups.Free;
  inherited Destroy;
end;

procedure TRdcNodeSettings.Assign(ASource: TRdcNodeSettings);
var
  lGroup: TRdcSettingsGroup;
begin
  for lGroup in FGroups do
    lGroup.Assign(ASource.Find(TRdcSettingsGroupClass(lGroup.ClassType)));
end;

function TRdcNodeSettings.Find(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
var
  lGroup: TRdcSettingsGroup;
begin
  for lGroup in FGroups do
    if lGroup.ClassType = AClass then
      Exit(lGroup);
  raise EArgumentException.CreateFmt(_('Onbekende instellingsgroep %s'), [AClass.ClassName]);
end;

function TRdcNodeSettings.FindByXmlName(const AXmlName: string): TRdcSettingsGroup;
var
  lGroup: TRdcSettingsGroup;
begin
  for lGroup in FGroups do
    if lGroup.XmlName = AXmlName then
      Exit(lGroup);
  Result := nil;
end;

function TRdcNodeSettings.GetConnection: TRdcConnectionSettings;
begin
  Result := TRdcConnectionSettings(Find(TRdcConnectionSettings));
end;

function TRdcNodeSettings.GetDisplay: TRdcDisplaySettings;
begin
  Result := TRdcDisplaySettings(Find(TRdcDisplaySettings));
end;

function TRdcNodeSettings.GetEncryption: TRdcEncryptionSettings;
begin
  Result := TRdcEncryptionSettings(Find(TRdcEncryptionSettings));
end;

function TRdcNodeSettings.GetExtras: TRdcxSettings;
begin
  Result := TRdcxSettings(Find(TRdcxSettings));
end;

function TRdcNodeSettings.GetGateway: TRdcGatewaySettings;
begin
  Result := TRdcGatewaySettings(Find(TRdcGatewaySettings));
end;

function TRdcNodeSettings.GetHost: TRdcxHostSettings;
begin
  Result := TRdcxHostSettings(Find(TRdcxHostSettings));
end;

function TRdcNodeSettings.GetAd: TRdcxAdSettings;
begin
  Result := TRdcxAdSettings(Find(TRdcxAdSettings));
end;

function TRdcNodeSettings.GetAdItem: TRdcxAdItemSettings;
begin
  Result := TRdcxAdItemSettings(Find(TRdcxAdItemSettings));
end;

function TRdcNodeSettings.GetProtocol: TRdcxProtocolSettings;
begin
  Result := TRdcxProtocolSettings(Find(TRdcxProtocolSettings));
end;

function TRdcNodeSettings.GetSsh: TRdcxSshSettings;
begin
  Result := TRdcxSshSettings(Find(TRdcxSshSettings));
end;

function TRdcNodeSettings.GetPsRemoting: TRdcxPsRemotingSettings;
begin
  Result := TRdcxPsRemotingSettings(Find(TRdcxPsRemotingSettings));
end;

function TRdcNodeSettings.GetLaps: TRdcxLapsSettings;
begin
  Result := TRdcxLapsSettings(Find(TRdcxLapsSettings));
end;

function TRdcNodeSettings.GetExperience: TRdcxExperienceSettings;
begin
  Result := TRdcxExperienceSettings(Find(TRdcxExperienceSettings));
end;

function TRdcNodeSettings.GetRoute: TRdcxRouteSettings;
begin
  Result := TRdcxRouteSettings(Find(TRdcxRouteSettings));
end;

function TRdcNodeSettings.GetLocalResources: TRdcLocalResources;
begin
  Result := TRdcLocalResources(Find(TRdcLocalResources));
end;

function TRdcNodeSettings.GetLogon: TRdcLogonCredentials;
begin
  Result := TRdcLogonCredentials(Find(TRdcLogonCredentials));
end;

function TRdcNodeSettings.GetRemoteDesktop: TRdcRemoteDesktopSettings;
begin
  Result := TRdcRemoteDesktopSettings(Find(TRdcRemoteDesktopSettings));
end;

function TRdcNodeSettings.GetSecurity: TRdcSecuritySettings;
begin
  Result := TRdcSecuritySettings(Find(TRdcSecuritySettings));
end;

{ TRdcUnknownElement }

destructor TRdcUnknownElement.Destroy;
begin
  Element.Free;
  inherited Destroy;
end;

{ TRdcNode }

class constructor TRdcNode.CreateClass;
begin
  FAppDefaults := TRdcNodeSettings.Create(False);
end;

class destructor TRdcNode.DestroyClass;
begin
  FreeAndNil(FAppDefaults);
end;

constructor TRdcNode.Create(const AName: string);
begin
  inherited Create;
  FProperties := TRdcXmlNode.Create('properties');
  FElementAttributes := TRdcXmlNode.Create('');
  FSettings := TRdcNodeSettings.Create(True);
  FUnknown := TObjectList<TRdcUnknownElement>.Create(True);
  if AName <> '' then
    SetName(AName);
end;

destructor TRdcNode.Destroy;
begin
  FUnknown.Free;
  FSettings.Free;
  FElementAttributes.Free;
  FProperties.Free;
  inherited Destroy;
end;

procedure TRdcNode.SetProperty(const AName, AValue: string);
begin
  SetChildTextOrdered(FProperties, AName, AValue, PropertyOrder);
end;

function TRdcNode.GetName: string;
begin
  Result := FProperties.ChildText('name');
end;

procedure TRdcNode.SetName(const AValue: string);
begin
  SetProperty('name', AValue);
end;

function TRdcNode.GetComment: string;
begin
  Result := FProperties.ChildText('comment');
end;

procedure TRdcNode.SetComment(const AValue: string);
begin
  if (AValue = '') and (FProperties.FindChild('comment') = nil) then
    Exit;
  SetProperty('comment', AValue);
end;

function TRdcNode.Caption: string;
begin
  Result := Name;
end;

function TRdcNode.GetFile: TRdcFile;
var
  lNode: TRdcNode;
begin
  lNode := Self;
  while lNode.Parent <> nil do
    lNode := lNode.Parent;
  if lNode is TRdcFile then
    Result := TRdcFile(lNode)
  else
    Result := nil;
end;

function TRdcNode.Effective(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
var
  lNode: TRdcNode;
begin
  lNode := Self;
  while lNode <> nil do
  begin
    Result := lNode.Settings.Find(AClass);
    if not Result.Inherit then
      Exit;
    lNode := lNode.Parent;
  end;
  Result := FAppDefaults.Find(AClass);
end;

function TRdcNode.InheritedValue(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
begin
  if FParent <> nil then
    Result := FParent.Effective(AClass)
  else
    Result := FAppDefaults.Find(AClass);
end;

function TRdcNode.EffectiveConnection: TRdcConnectionSettings;
begin
  Result := TRdcConnectionSettings(Effective(TRdcConnectionSettings));
end;

function TRdcNode.EffectiveDisplay: TRdcDisplaySettings;
begin
  Result := TRdcDisplaySettings(Effective(TRdcDisplaySettings));
end;

function TRdcNode.EffectiveExtras: TRdcxSettings;
begin
  Result := TRdcxSettings(Effective(TRdcxSettings));
end;

function TRdcNode.EffectiveExperience: TRdcxExperienceSettings;
begin
  Result := TRdcxExperienceSettings(Effective(TRdcxExperienceSettings));
end;

function TRdcNode.EffectiveSsh: TRdcxSshSettings;
begin
  Result := TRdcxSshSettings(Effective(TRdcxSshSettings));
end;

function TRdcNode.EffectiveLaps: TRdcxLapsSettings;
begin
  Result := TRdcxLapsSettings(Effective(TRdcxLapsSettings));
end;

function TRdcNode.EffectivePsRemoting: TRdcxPsRemotingSettings;
begin
  Result := TRdcxPsRemotingSettings(Effective(TRdcxPsRemotingSettings));
end;

function TRdcNode.EffectiveRoute: TRdcxRouteSettings;
begin
  Result := TRdcxRouteSettings(Effective(TRdcxRouteSettings));
end;

function TRdcNode.EffectiveGateway: TRdcGatewaySettings;
begin
  Result := TRdcGatewaySettings(Effective(TRdcGatewaySettings));
end;

function TRdcNode.EffectiveLocalResources: TRdcLocalResources;
begin
  Result := TRdcLocalResources(Effective(TRdcLocalResources));
end;

function TRdcNode.EffectiveLogon: TRdcLogonCredentials;
begin
  Result := TRdcLogonCredentials(Effective(TRdcLogonCredentials));
end;

function TRdcNode.EffectiveRemoteDesktop: TRdcRemoteDesktopSettings;
begin
  Result := TRdcRemoteDesktopSettings(Effective(TRdcRemoteDesktopSettings));
end;

function TRdcNode.EffectiveSecurity: TRdcSecuritySettings;
begin
  Result := TRdcSecuritySettings(Effective(TRdcSecuritySettings));
end;

function TRdcNode.LocalLogonSource(out ASource: TRdcNode; out ALogon: string): Boolean;
begin
  ASource := Self;
  while (ASource <> nil) and (RdcLocalLogons <> nil) do
  begin
    if RdcLocalLogons.Find(ASource, ALogon) and (Trim(ALogon) <> '') then
      Exit(True);
    ASource := ASource.Parent;
  end;
  ASource := nil;
  ALogon := '';
  Result := False;
end;

function TRdcNode.ResolveLogon(out ADomain, AUserName: string): Boolean;
var
  lFile: TRdcFile;
  lLogon: TRdcLogonCredentials;
  lProfile: TRdcCredentialProfile;
  lRaw: string;
  lSource: TRdcNode;
begin
  ADomain := '';
  AUserName := '';
  // Only on this PC (issue #66): the nearest local value wins over the file's own section, profiles and inheritance.
  if LocalLogonSource(lSource, lRaw) then
  begin
    TRdcCredentialsSettings.SplitLogon(RdcExpandUserVariables(lRaw), '', ADomain, AUserName);
    Exit(True);
  end;
  lLogon := EffectiveLogon;
  if lLogon.IsFileProfile then
  begin
    lFile := RdcFile;
    if lFile <> nil then
      lProfile := lFile.FindProfile(lLogon.ProfileName)
    else
      lProfile := nil;
    if lProfile = nil then
      Exit(False);
    TRdcCredentialsSettings.SplitLogon(RdcExpandUserVariables(lProfile.UserName), RdcExpandUserVariables(lProfile.Domain), ADomain, AUserName);
    Exit(True);
  end;
  if lLogon.IsExternalProfile then
  begin
    // Local profile (scope="Local"): defined per user on this PC; without one the prompt asks for the user name.
    if (RdcLocalProfiles = nil) or not RdcLocalProfiles.Find(lLogon.ProfileName, lRaw) or (lRaw = '') then
      Exit(False);
    TRdcCredentialsSettings.SplitLogon(RdcExpandUserVariables(lRaw), '', ADomain, AUserName);
    Exit(True);
  end;
  TRdcCredentialsSettings.SplitLogon(RdcExpandUserVariables(lLogon.UserName), RdcExpandUserVariables(lLogon.Domain), ADomain, AUserName);
  Result := True;
end;

function TRdcNode.IsDescendantOf(AGroup: TRdcGroup): Boolean;
var
  lNode: TRdcGroup;
begin
  lNode := FParent;
  while lNode <> nil do
  begin
    if lNode = AGroup then
      Exit(True);
    lNode := lNode.Parent;
  end;
  Result := False;
end;

function TRdcNode.PathSegment(ADuplicateSuffix: Boolean): string;
var
  lIndex: Integer;
  lOccurrence: Integer;
  lSibling: TRdcNode;
begin
  Result := Caption;
  if not ADuplicateSuffix or (FParent = nil) then
    Exit;
  lOccurrence := 1;
  for lIndex := 0 to FParent.Count - 1 do
  begin
    lSibling := FParent[lIndex];
    if lSibling = Self then
      Break;
    if SameText(lSibling.Caption, Result) then
      Inc(lOccurrence);
  end;
  if lOccurrence > 1 then
    Result := Result + '#' + IntToStr(lOccurrence);
end;

function TRdcNode.Path(ADuplicateSuffix: Boolean): string;
var
  lNode: TRdcNode;
begin
  Result := PathSegment(ADuplicateSuffix);
  lNode := FParent;
  while lNode <> nil do
  begin
    Result := lNode.PathSegment(ADuplicateSuffix) + '\' + Result;
    lNode := lNode.Parent;
  end;
end;

{ TRdcGroup }

constructor TRdcGroup.Create(const AName: string);
begin
  FChildren := TObjectList<TRdcNode>.Create(True);
  inherited Create(AName);
  // RDCMan schrijft bij een groep altijd <expanded> vóór <name>.
  if AName <> '' then
    SetExpanded(True);
end;

destructor TRdcGroup.Destroy;
begin
  FChildren.Free;
  inherited Destroy;
end;

function TRdcGroup.PropertyOrder: TArray<string>;
begin
  Result := ['expanded', 'name', 'comment']; // ONZEKER: positie van comment
end;

function TRdcGroup.GetExpanded: Boolean;
begin
  Result := RdcTextToBool(Properties.ChildText('expanded'), False);
end;

procedure TRdcGroup.SetExpanded(AValue: Boolean);
begin
  SetProperty('expanded', RdcBoolText(AValue));
end;

function TRdcGroup.Add(ANode: TRdcNode): TRdcNode;
begin
  Insert(FChildren.Count, ANode);
  Result := ANode;
end;

procedure TRdcGroup.Insert(AIndex: Integer; ANode: TRdcNode);
begin
  if ANode.FParent <> nil then
    raise EInvalidOpException.Create(_('Node zit al in een groep; gebruik MoveHere.'));
  FChildren.Insert(AIndex, ANode);
  ANode.FParent := Self;
end;

function TRdcGroup.Extract(ANode: TRdcNode): TRdcNode;
var
  lUnknown: TRdcUnknownElement;
begin
  // Onbekende elementen die aan deze node verankerd waren, schuiven door naar het vorige anker.
  for lUnknown in Unknown do
    if lUnknown.AnchorNode = ANode then
    begin
      if IndexOf(ANode) > 0 then
        lUnknown.AnchorNode := FChildren[IndexOf(ANode) - 1]
      else
      begin
        lUnknown.AnchorNode := nil;
        lUnknown.AnchorName := 'properties';
      end;
    end;
  Result := FChildren.Extract(ANode);
  if Result <> nil then
    Result.FParent := nil;
end;

procedure TRdcGroup.Delete(ANode: TRdcNode);
var
  lFile: TRdcFile;
begin
  lFile := RdcFile;
  if lFile <> nil then
    lFile.NodeRemoved(ANode);
  Extract(ANode).Free;
end;

function TRdcGroup.IndexOf(ANode: TRdcNode): Integer;
begin
  Result := FChildren.IndexOf(ANode);
end;

procedure TRdcGroup.MoveHere(ANode: TRdcNode; AIndex: Integer);
var
  lSource: TRdcFile;
begin
  if (ANode = Self) or ((ANode is TRdcGroup) and IsDescendantOf(TRdcGroup(ANode))) then
    raise EInvalidOpException.Create(_('Een groep kan niet in zichzelf of een eigen subgroep worden geplaatst.'));
  // To another file: the favorites and other lists of the source file must not keep pointing to the node.
  lSource := ANode.RdcFile;
  if (lSource <> nil) and (lSource <> RdcFile) then
    lSource.NodeRemoved(ANode);
  if ANode.FParent <> nil then
    ANode.FParent.Extract(ANode);
  if (AIndex < 0) or (AIndex > FChildren.Count) then
    AIndex := FChildren.Count;
  Insert(AIndex, ANode);
end;

procedure TRdcGroup.CollectServers(AList: TList<TRdcNode>);
var
  lChild: TRdcNode;
begin
  for lChild in FChildren do
    if lChild is TRdcServer then
      AList.Add(lChild)
    else if lChild is TRdcGroup then
      TRdcGroup(lChild).CollectServers(AList);
end;

procedure TRdcGroup.CollectNodes(AList: TList<TRdcNode>);
var
  lChild: TRdcNode;
begin
  for lChild in FChildren do
  begin
    AList.Add(lChild);
    if lChild is TRdcGroup then
      TRdcGroup(lChild).CollectNodes(AList);
  end;
end;

function TRdcGroup.FindChildByCaption(const ACaption: string; AOccurrence: Integer; APreferServer: Boolean): TRdcNode;
var
  lChild: TRdcNode;
  lFound: Integer;
  lPass: Integer;
begin
  // Eerst het voorkeurstype (server voor het laatste padsegment, groep anders), dan de rest.
  for lPass := 0 to 1 do
  begin
    lFound := 0;
    for lChild in FChildren do
      if ((lChild is TRdcServer) = (APreferServer xor (lPass = 1))) and SameText(lChild.Caption, ACaption) then
      begin
        Inc(lFound);
        if lFound = AOccurrence then
          Exit(lChild);
      end;
  end;
  Result := nil;
end;

function TRdcGroup.GetChild(AIndex: Integer): TRdcNode;
begin
  Result := FChildren[AIndex];
end;

function TRdcGroup.GetCount: Integer;
begin
  Result := FChildren.Count;
end;

{ TRdcServer }

function TRdcServer.PropertyOrder: TArray<string>;
begin
  Result := ['displayName', 'name', 'comment']; // ONZEKER: positie van comment
end;

function TRdcServer.Duplicate: TRdcServer;
var
  lCopy: TRdcUnknownElement;
  lUnknown: TRdcUnknownElement;
begin
  Result := TRdcServer.Create('');
  try
    Result.FProperties.Free;
    Result.FProperties := FProperties.Clone;
    Result.FElementAttributes.Free;
    Result.FElementAttributes := FElementAttributes.Clone;
    Result.Settings.Assign(Settings);
    Result.Settings.AdItem.Clear;
    Result.Settings.AdItem.Inherit := True;
    for lUnknown in FUnknown do
    begin
      lCopy := TRdcUnknownElement.Create;
      lCopy.Element := lUnknown.Element.Clone;
      lCopy.AnchorName := lUnknown.AnchorName;
      Result.FUnknown.Add(lCopy);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TRdcServer.Caption: string;
begin
  Result := DisplayName;
  if Result = '' then
    Result := Name;
end;

function TRdcServer.GetDisplayName: string;
begin
  Result := Properties.ChildText('displayName');
end;

procedure TRdcServer.SetDisplayName(const AValue: string);
begin
  if AValue = '' then
    Properties.RemoveChild('displayName') // RDCMan laat displayName weg als die leeg is
  else
    SetProperty('displayName', AValue);
end;

{ TRdcNodeRefList }

constructor TRdcNodeRefList.Create;
begin
  inherited Create;
  FItems := TList<TRdcNodeRef>.Create;
  FPresent := True;
end;

destructor TRdcNodeRefList.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

procedure TRdcNodeRefList.Add(ANode: TRdcNode);
begin
  AddPath('', ANode);
end;

procedure TRdcNodeRefList.AddPath(const APath: string; ANode: TRdcNode);
var
  lRef: TRdcNodeRef;
begin
  lRef.Path := APath;
  lRef.Node := ANode;
  FItems.Add(lRef);
end;

procedure TRdcNodeRefList.Clear;
begin
  FItems.Clear;
end;

function TRdcNodeRefList.Contains(ANode: TRdcNode): Boolean;
var
  lRef: TRdcNodeRef;
begin
  for lRef in FItems do
    if lRef.Node = ANode then
      Exit(True);
  Result := False;
end;

procedure TRdcNodeRefList.Remove(ANode: TRdcNode);
var
  lIndex: Integer;
begin
  for lIndex := FItems.Count - 1 downto 0 do
    if FItems[lIndex].Node = ANode then
      FItems.Delete(lIndex);
end;

function TRdcNodeRefList.CurrentPath(AIndex: Integer): string;
begin
  if FItems[AIndex].Node <> nil then
    Result := FItems[AIndex].Node.Path(False)
  else
    Result := FItems[AIndex].Path;
end;

function TRdcNodeRefList.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TRdcNodeRefList.GetItem(AIndex: Integer): TRdcNodeRef;
begin
  Result := FItems[AIndex];
end;

{ TRdcTailnetDef }

constructor TRdcTailnetDef.Create;
begin
  inherited Create;
  Ephemeral := True;
end;

procedure TRdcTailnetDef.Assign(ASource: TRdcTailnetDef);
begin
  Id := ASource.Id;
  Name := ASource.Name;
  NodeHostName := ASource.NodeHostName;
  Ephemeral := ASource.Ephemeral;
  ControlUrl := ASource.ControlUrl;
  LocalAddress := ASource.LocalAddress;
end;

{ TRdcGatewayDef }

constructor TRdcGatewayDef.Create;
begin
  inherited Create;
  Usage := guAlways;
  CredsMode := gcmSession;
  AuthMethod := glmNTLM;
end;

procedure TRdcGatewayDef.Assign(ASource: TRdcGatewayDef);
begin
  Id := ASource.Id;
  Name := ASource.Name;
  HostName := ASource.HostName;
  Port := ASource.Port;
  Usage := ASource.Usage;
  CredsMode := ASource.CredsMode;
  AuthMethod := ASource.AuthMethod;
  UserName := ASource.UserName;
  Domain := ASource.Domain;
  TailnetId := ASource.TailnetId;
end;

function TRdcGatewayDef.Address: string;
begin
  // ONZEKER: de control accepteert host:poort in GatewayHostname (zoals mstsc "gateway:4443").
  if (Port > 0) and (Port <> 443) then
    Result := System.SysUtils.Format('%s:%d', [Trim(HostName), Port])
  else
    Result := Trim(HostName);
end;

{ TRdcWireGuardDef }

procedure TRdcWireGuardDef.Assign(ASource: TRdcWireGuardDef);
begin
  Id := ASource.Id;
  Name := ASource.Name;
  Endpoint := ASource.Endpoint;
  ServerPublicKey := ASource.ServerPublicKey;
  Addresses := ASource.Addresses;
  AllowedIPs := ASource.AllowedIPs;
  Dns := ASource.Dns;
  KeepAlive := ASource.KeepAlive;
  Mtu := ASource.Mtu;
  LocalAddress := ASource.LocalAddress;
end;

{ TRdcSshJumpDef }

procedure TRdcSshJumpDef.Assign(ASource: TRdcSshJumpDef);
begin
  Id := ASource.Id;
  Name := ASource.Name;
  HostName := ASource.HostName;
  Port := ASource.Port;
  UserName := ASource.UserName;
  AuthMethod := ASource.AuthMethod;
  KeyFile := ASource.KeyFile;
  KeyPassphrase := ASource.KeyPassphrase;
  LocalAddress := ASource.LocalAddress;
end;

function TRdcSshJumpDef.Address: string;
var
  lHost: string;
  lPort: Integer;
begin
  lHost := Trim(HostName);
  if Pos(':', lHost) > 0 then
    lHost := '[' + lHost + ']';
  lPort := Port;
  if lPort <= 0 then
    lPort := 22;
  Result := System.SysUtils.Format('%s:%d', [lHost, lPort]);
end;

{ TRdcFile }

constructor TRdcFile.Create(const AName: string);
begin
  inherited Create(AName);
  FFormat := ffRdg;
  FXmlFormat := TRdcXmlFormat.RdcmanDefault;
  FRootElement := TRdcXmlNode.Create('RDCMan');
  FRootElement.SetAttribute('programVersion', '2.90');
  FRootElement.SetAttribute('schemaVersion', '3');
  FProfiles := TObjectList<TRdcCredentialProfile>.Create(True);
  FFavorites := TRdcNodeRefList.Create;
  FConnected := TRdcNodeRefList.Create;
  FRecentlyUsed := TRdcNodeRefList.Create;
  FRootUnknown := TObjectList<TRdcUnknownElement>.Create(True);
  FSidecarOrphans := TDictionary<string, string>.Create;
  FTailnets := TObjectList<TRdcTailnetDef>.Create(True);
  FGateways := TObjectList<TRdcGatewayDef>.Create(True);
  FWireGuards := TObjectList<TRdcWireGuardDef>.Create(True);
  FSshJumps := TObjectList<TRdcSshJumpDef>.Create(True);
  FWarnings := TStringList.Create;
end;

destructor TRdcFile.Destroy;
begin
  FWarnings.Free;
  FSshJumps.Free;
  FWireGuards.Free;
  FGateways.Free;
  FTailnets.Free;
  FSidecarOrphans.Free;
  FRootUnknown.Free;
  FRecentlyUsed.Free;
  FConnected.Free;
  FFavorites.Free;
  FProfilesElement.Free;
  FProfiles.Free;
  FRootElement.Free;
  inherited Destroy;
end;

function TRdcFile.FindTailnet(const AId: string): TRdcTailnetDef;
var
  lTailnet: TRdcTailnetDef;
begin
  for lTailnet in FTailnets do
    if SameText(lTailnet.Id, AId) then
      Exit(lTailnet);
  Result := nil;
end;

function TRdcFile.FindGateway(const AId: string): TRdcGatewayDef;
var
  lGateway: TRdcGatewayDef;
begin
  for lGateway in FGateways do
    if SameText(lGateway.Id, AId) then
      Exit(lGateway);
  Result := nil;
end;

function TRdcFile.FindWireGuard(const AId: string): TRdcWireGuardDef;
var
  lDef: TRdcWireGuardDef;
begin
  for lDef in FWireGuards do
    if SameText(lDef.Id, AId) then
      Exit(lDef);
  Result := nil;
end;

function TRdcFile.WireGuardUsageCount(const AId: string): Integer;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := 0;
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
      if not lNode.Settings.Route.Inherit and SameText(lNode.Settings.Route.RouteId, cRdcRouteWireGuard) and SameText(lNode.Settings.Route.WireGuardId, AId) then
        Inc(Result);
  finally
    lNodes.Free;
  end;
end;

function TRdcFile.FindSshJump(const AId: string): TRdcSshJumpDef;
var
  lDef: TRdcSshJumpDef;
begin
  for lDef in FSshJumps do
    if SameText(lDef.Id, AId) then
      Exit(lDef);
  Result := nil;
end;

function TRdcFile.SshJumpUsageCount(const AId: string): Integer;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := 0;
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
      if not lNode.Settings.Route.Inherit and SameText(lNode.Settings.Route.RouteId, cRdcRouteSshJump) and SameText(lNode.Settings.Route.SshJumpId, AId) then
        Inc(Result);
  finally
    lNodes.Free;
  end;
end;

function TRdcFile.TailnetUsageCount(const AId: string): Integer;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := 0;
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
      if not lNode.Settings.Route.Inherit and SameText(lNode.Settings.Route.RouteId, cRdcRouteTailscale) and SameText(lNode.Settings.Route.TailnetId, AId) then
        Inc(Result);
  finally
    lNodes.Free;
  end;
end;

function TRdcFile.GatewayUsageCount(const AId: string): Integer;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := 0;
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
      if not lNode.Settings.Route.Inherit and SameText(lNode.Settings.Route.RouteId, cRdcRouteGateway) and SameText(lNode.Settings.Route.GatewayId, AId) then
        Inc(Result);
  finally
    lNodes.Free;
  end;
end;

function TRdcFile.FindProfile(const AProfileName: string): TRdcCredentialProfile;
var
  lProfile: TRdcCredentialProfile;
begin
  for lProfile in FProfiles do
    if SameText(lProfile.ProfileName, AProfileName) then
      Exit(lProfile);
  Result := nil;
end;

function TRdcFile.AddProfile(const AProfileName, AUserName, ADomain: string): TRdcCredentialProfile;
begin
  Result := TRdcCredentialProfile.Create;
  try
    Result.Inherit := False;
    Result.Node.SetAttribute('inherit', cRdcInheritNone);
    Result.FillDefaults;
    Result.ProfileName := AProfileName;
    Result.UserName := AUserName;
    Result.Domain := ADomain;
  except
    Result.Free;
    raise;
  end;
  FProfiles.Add(Result);
end;

function ProfileReference(ASection: TRdcSettingsGroup; const AProfileName: string): TRdcXmlNode;
begin
  // Logon- en gateway-secties verwijzen met <profileName scope="File">naam</profileName> naar een bestandsprofiel.
  if ASection.Inherit then
    Exit(nil);
  Result := ASection.Node.FindChild('profileName');
  if (Result <> nil) and not (SameText(Result.GetAttribute('scope'), cRdcProfileScopeNames[psFile]) and SameText(Result.Text, AProfileName)) then
    Result := nil;
end;

function TRdcFile.ProfileUsageCount(const AProfileName: string): Integer;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := 0;
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
    begin
      if ProfileReference(lNode.Settings.Logon, AProfileName) <> nil then
        Inc(Result);
      if ProfileReference(lNode.Settings.Gateway, AProfileName) <> nil then
        Inc(Result);
    end;
  finally
    lNodes.Free;
  end;
end;

procedure TRdcFile.RenameProfileReferences(const AOldName, ANewName: string);
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
  lReference: TRdcXmlNode;
begin
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(Self);
    CollectNodes(lNodes);
    for lNode in lNodes do
    begin
      lReference := ProfileReference(lNode.Settings.Logon, AOldName);
      if lReference <> nil then
        lReference.Text := ANewName;
      lReference := ProfileReference(lNode.Settings.Gateway, AOldName);
      if lReference <> nil then
        lReference.Text := ANewName;
    end;
  finally
    lNodes.Free;
  end;
end;

function TRdcFile.FindByPath(const APath: string): TRdcNode;
var
  lCaption: string;
  lGroup: TRdcGroup;
  lHash: Integer;
  lIndex: Integer;
  lNode: TRdcNode;
  lOccurrence: Integer;
  lSegments: TArray<string>;
begin
  Result := nil;
  lSegments := APath.Split(['\']);
  if (Length(lSegments) = 0) or not SameText(lSegments[0], Caption) then
    Exit;
  lNode := Self;
  for lIndex := 1 to High(lSegments) do
  begin
    if not (lNode is TRdcGroup) then
      Exit(nil);
    lGroup := TRdcGroup(lNode);
    lCaption := lSegments[lIndex];
    lOccurrence := 1;
    // #n-suffix (sidecar) alleen als er daadwerkelijk zo'n n-de exemplaar bestaat.
    lHash := LastDelimiter('#', lCaption);
    if (lHash > 1) and TryStrToInt(Copy(lCaption, lHash + 1, MaxInt), lOccurrence) and (lOccurrence > 1) and (lGroup.FindChildByCaption(Copy(lCaption, 1, lHash - 1), lOccurrence, lIndex = High(lSegments)) <> nil) then
      lCaption := Copy(lCaption, 1, lHash - 1)
    else
      lOccurrence := 1;
    lNode := lGroup.FindChildByCaption(lCaption, lOccurrence, lIndex = High(lSegments));
    if lNode = nil then
      Exit(nil);
  end;
  Result := lNode;
end;

procedure TRdcFile.NodeRemoved(ANode: TRdcNode);
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  lNodes := TList<TRdcNode>.Create;
  try
    lNodes.Add(ANode);
    if ANode is TRdcGroup then
      TRdcGroup(ANode).CollectNodes(lNodes);
    for lNode in lNodes do
    begin
      FFavorites.Remove(lNode);
      FConnected.Remove(lNode);
      FRecentlyUsed.Remove(lNode);
    end;
  finally
    lNodes.Free;
  end;
end;

end.
