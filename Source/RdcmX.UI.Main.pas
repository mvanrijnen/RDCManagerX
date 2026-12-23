unit RdcmX.UI.Main;

{
  Hoofdvenster: links de boom (bestanden > groepen > servers), rechts een tabstrook met de open sessies en
  daaronder het sessiegebied.

  - De boom is voor navigeren en verbinden: dubbelklik/Enter verbindt (of activeert de tab als de sessie al
    open is). Een enkele klik in de boom verandert de zichtbare sessie niet. De boom is alfabetisch gesorteerd
    (groepen eerst); dat is alleen weergave, de volgorde in het bestand blijft ongewijzigd.
  - Elke open sessie heeft een tab; de actieve tab bepaalt welke sessie zichtbaar is. Na verbreken of een fout
    blijft de tab staan met de melding; sluiten met middelklik of het contextmenu van de tab.
  - Het sessiegebied (pnlSession) is een raster van 1..6 kolommen x 1..3 rijen met versleepbare splitters,
    elk vak met eigen tabs: RdcmX.UI.SessionPanes (Beeld: snelle keuzes, Aangepast..., Gelijk verdelen). De hosts blijven altijd kind van pnlSession en krijgen alleen een positie.
  - Vensterpositie/-grootte, gemaximaliseerd en boombreedte worden per monitorconfiguratie onthouden.
  - Het hoofdmenu staat niet over de volle breedte (Form.Menu is leeg) maar als werkbalk-menu (tbMenu.Menu =
    mmMain) boven de boom; zo begint het sessiegebied direct onder de titelbalk.

  Sneltoetsen werken alleen als de boom de focus heeft (HandleTreeKey) en staan bewust niet als ShortCut op
  de acties: VCL-sneltoetsen zouden anders ook toetsaanslagen in de remote sessie afvangen. De toets staat
  wel in het menu-opschrift (na een tab) als hint.

  Codeerregel: event-handlers en action-executes bevatten geen logica, ze roepen een benoemde methode aan.
}

interface

uses
  Winapi.CommCtrl, Winapi.Messages, Winapi.MultiMon, Winapi.Windows,
  System.Actions, System.Classes, System.DateUtils, System.Generics.Collections, System.ImageList, System.Math, System.StrUtils, System.SysUtils, System.Types, System.UITypes,
  Vcl.ActnList, Vcl.ComCtrls, Vcl.Controls, Vcl.Dialogs, Vcl.ExtCtrls, Vcl.Forms, Vcl.Graphics, Vcl.ImgList, Vcl.Menus, Vcl.StdCtrls, Vcl.WinXCtrls,
  mvr.Core.CallbackGuard, mvr.Core.Lang, mvr.Core.UpdateCheck, mvr.UI.Theme,
  RdcmX.AdLdap, RdcmX.AdSync, RdcmX.AppSettings, RdcmX.Credentials, RdcmX.LocalLogons, RdcmX.Model, RdcmX.Ping, RdcmX.Rdp.Session, RdcmX.Redirections, RdcmX.Routes, RdcmX.SessionBase, RdcmX.Sessions, RdcmX.Shortcuts, RdcmX.Storage, RdcmX.Tailscale, RdcmX.UI.CredentialPrompt, RdcmX.UI.SearchBox, RdcmX.UI.SessionPanes, RdcmX.UI.SessionWindow, RdcmX.UI.TreeView;

type
  TRdcTreeShortcutKind = (tskFavoritesHeader, tskRecentHeader, tskFavorite, tskRecent, tskConnectedHeader, tskConnected);

  /// <summary>Data van de boom-nodes onder Favorieten/Recent (gewone nodes hebben een TRdcNode als Data).</summary>
  TRdcTreeShortcut = class
  public
    Kind: TRdcTreeShortcutKind;
    /// <summary>De echte server (nil bij een kopje).</summary>
    Server: TRdcServer;
    /// <summary>Volgorde binnen Recent (0 = nieuwste).</summary>
    Order: Integer;
  end;

  TfrmMain = class(TForm, IRdcSecretAccess, IRdcLocalProfiles, IRdcLocalLogons)
    mmMain: TMainMenu;
    miFile: TMenuItem;
    miNewFile: TMenuItem;
    miOpen: TMenuItem;
    miRecent: TMenuItem;
    miFileSep1: TMenuItem;
    miSave: TMenuItem;
    miSaveAs: TMenuItem;
    miSaveAll: TMenuItem;
    miFileSep2: TMenuItem;
    miCloseFile: TMenuItem;
    miFileSepProfiles: TMenuItem;
    miProfiles: TMenuItem;
    miTailnets: TMenuItem;
    miGateways: TMenuItem;
    miWireGuards: TMenuItem;
    miFileSep3: TMenuItem;
    miExit: TMenuItem;
    miServer: TMenuItem;
    miConnect: TMenuItem;
    miDisconnect: TMenuItem;
    miConnectGroup: TMenuItem;
    miDisconnectGroup: TMenuItem;
    miWakeOnLan: TMenuItem;
    miFavorite: TMenuItem;
    miForgetPassword: TMenuItem;
    miOpenInWindowsTerminal: TMenuItem;
    miOptions: TMenuItem;
    miSep1: TMenuItem;
    miNewServer: TMenuItem;
    miNewGroup: TMenuItem;
    miSep2: TMenuItem;
    miRename: TMenuItem;
    miDelete: TMenuItem;
    miSep3: TMenuItem;
    miProperties: TMenuItem;
    miView: TMenuItem;
    miHelp: TMenuItem;
    miHelpOnline: TMenuItem;
    miGrid11: TMenuItem;
    miGrid21: TMenuItem;
    miGrid31: TMenuItem;
    miGrid41: TMenuItem;
    miGrid12: TMenuItem;
    miGrid22: TMenuItem;
    miGrid32: TMenuItem;
    miGrid42: TMenuItem;
    miGridCustom: TMenuItem;
    miGridSep: TMenuItem;
    miGridEqualize: TMenuItem;
    miViewSep1: TMenuItem;
    miTheme: TMenuItem;
    miThemeSystem: TMenuItem;
    miThemeLight: TMenuItem;
    miThemeDark: TMenuItem;
    alMain: TActionList;
    actConnect: TAction;
    actDisconnect: TAction;
    actNewServer: TAction;
    actNewGroup: TAction;
    actImportPutty: TAction;
    actDuplicateServer: TAction;
    miDuplicateServer: TMenuItem;
    pmiDuplicateServer: TMenuItem;
    miImportPutty: TMenuItem;
    pmiImportPutty: TMenuItem;
    actRename: TAction;
    actDelete: TAction;
    actProperties: TAction;
    actExit: TAction;
    actNewFile: TAction;
    actOpen: TAction;
    actSave: TAction;
    actSaveAs: TAction;
    actSaveAll: TAction;
    actCloseFile: TAction;
    actProfiles: TAction;
    actTailnets: TAction;
    actGateways: TAction;
    actWireGuards: TAction;
    actSshJumps: TAction;
    miSshJumps: TMenuItem;
    actWakeOnLan: TAction;
    actFavorite: TAction;
    actForgetPassword: TAction;
    actOpenInWindowsTerminal: TAction;
    actLockVault: TAction;
    actChangeMasterPassword: TAction;
    actConnectGroup: TAction;
    actTabDetach: TAction;
    actTabFullScreen: TAction;
    actTabDock: TAction;
    actDisconnectGroup: TAction;
    actAdRefresh: TAction;
    miAdRefresh: TMenuItem;
    pmiAdRefresh: TMenuItem;
    actOptions: TAction;
    actHelpOnline: TAction;
    actHelpCheckUpdates: TAction;
    actDebugLog: TAction;
    actDebugLogOpen: TAction;
    actDebugLogClear: TAction;
    miHelpSep1: TMenuItem;
    miHelpDebugLog: TMenuItem;
    miDebugLog: TMenuItem;
    miDebugLogOpen: TMenuItem;
    miDebugLogClear: TMenuItem;
    actGrid11: TAction;
    actGrid21: TAction;
    actGrid31: TAction;
    actGrid41: TAction;
    actGrid12: TAction;
    actGrid22: TAction;
    actGrid32: TAction;
    actGrid42: TAction;
    actGridCustom: TAction;
    actGridEqualize: TAction;
    actThemeSystem: TAction;
    actThemeLight: TAction;
    actThemeDark: TAction;
    actTabMoveToOtherPane: TAction;
    dlgOpen: TOpenDialog;
    dlgSave: TSaveDialog;
    actTabReconnect: TAction;
    actTabDisconnect: TAction;
    actTabClose: TAction;
    pmTree: TPopupMenu;
    pmiConnect: TMenuItem;
    pmiDisconnect: TMenuItem;
    pmiOpenInWindowsTerminal: TMenuItem;
    pmiConnectGroup: TMenuItem;
    pmiDisconnectGroup: TMenuItem;
    pmiWakeOnLan: TMenuItem;
    pmiFavorite: TMenuItem;
    pmiForgetPassword: TMenuItem;
    pmiSep1: TMenuItem;
    pmiNewServer: TMenuItem;
    pmiNewGroup: TMenuItem;
    pmiSep2: TMenuItem;
    pmiRename: TMenuItem;
    pmiDelete: TMenuItem;
    pmiSep3: TMenuItem;
    pmiProperties: TMenuItem;
    pmTabs: TPopupMenu;
    pmtReconnect: TMenuItem;
    pmtDisconnect: TMenuItem;
    pmtSep1: TMenuItem;
    pmtMoveToOtherPane: TMenuItem;
    pmtDetach: TMenuItem;
    pmtFullScreen: TMenuItem;
    pmtDock: TMenuItem;
    pmtScale: TMenuItem;
    pmtScaleAuto: TMenuItem;
    pmtScale100: TMenuItem;
    pmtScale125: TMenuItem;
    pmtScale150: TMenuItem;
    pmtScale175: TMenuItem;
    pmtScale200: TMenuItem;
    pmtScale250: TMenuItem;
    pmtScale300: TMenuItem;
    pmtSep2: TMenuItem;
    pmtClose: TMenuItem;
    ilNodes: TImageList;
    sbStatus: TStatusBar;
    pnlLeft: TPanel;
    tbMenu: TToolBar;
    sbSearch: TSearchBox;
    tvServers: TTreeView;
    splTree: TSplitter;
    pnlRight: TPanel;
    pnlSession: TPanel;
    lblPlaceholder: TLabel;
    tmrClose: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormAfterMonitorDpiChanged(Sender: TObject; OldDPI, NewDPI: Integer);
    procedure alMainUpdate(Action: TBasicAction; var Handled: Boolean);
    procedure actConnectExecute(Sender: TObject);
    procedure actDisconnectExecute(Sender: TObject);
    procedure actNewServerExecute(Sender: TObject);
    procedure actNewGroupExecute(Sender: TObject);
    procedure actImportPuttyExecute(Sender: TObject);
    procedure actDuplicateServerExecute(Sender: TObject);
    procedure actRenameExecute(Sender: TObject);
    procedure actDeleteExecute(Sender: TObject);
    procedure actPropertiesExecute(Sender: TObject);
    procedure actExitExecute(Sender: TObject);
    procedure actNewFileExecute(Sender: TObject);
    procedure actOpenExecute(Sender: TObject);
    procedure actSaveExecute(Sender: TObject);
    procedure actSaveAsExecute(Sender: TObject);
    procedure actSaveAllExecute(Sender: TObject);
    procedure actCloseFileExecute(Sender: TObject);
    procedure actProfilesExecute(Sender: TObject);
    procedure actTailnetsExecute(Sender: TObject);
    procedure actGatewaysExecute(Sender: TObject);
    procedure actWireGuardsExecute(Sender: TObject);
    procedure actSshJumpsExecute(Sender: TObject);
    procedure actWakeOnLanExecute(Sender: TObject);
    procedure actFavoriteExecute(Sender: TObject);
    procedure actForgetPasswordExecute(Sender: TObject);
    procedure actOpenInWindowsTerminalExecute(Sender: TObject);
    procedure actLockVaultExecute(Sender: TObject);
    procedure actChangeMasterPasswordExecute(Sender: TObject);
    procedure actConnectGroupExecute(Sender: TObject);
    procedure actTabDetachExecute(Sender: TObject);
    procedure actTabFullScreenExecute(Sender: TObject);
    procedure actTabDockExecute(Sender: TObject);
    procedure pmtScaleItemClick(Sender: TObject);
    procedure pmTabsPopup(Sender: TObject);
    procedure actDisconnectGroupExecute(Sender: TObject);
    procedure actAdRefreshExecute(Sender: TObject);
    procedure actOptionsExecute(Sender: TObject);
    procedure actHelpOnlineExecute(Sender: TObject);
    procedure actHelpCheckUpdatesExecute(Sender: TObject);
    procedure actDebugLogExecute(Sender: TObject);
    procedure actDebugLogOpenExecute(Sender: TObject);
    procedure actDebugLogClearExecute(Sender: TObject);
    procedure actTabReconnectExecute(Sender: TObject);
    procedure actTabDisconnectExecute(Sender: TObject);
    procedure actTabCloseExecute(Sender: TObject);
    procedure actTabMoveToOtherPaneExecute(Sender: TObject);
    procedure actGridPresetExecute(Sender: TObject);
    procedure actGridCustomExecute(Sender: TObject);
    procedure actGridEqualizeExecute(Sender: TObject);
    procedure actThemeSystemExecute(Sender: TObject);
    procedure actThemeLightExecute(Sender: TObject);
    procedure actThemeDarkExecute(Sender: TObject);
    procedure tvServersCompare(Sender: TObject; Node1, Node2: TTreeNode; Data: Integer; var Compare: Integer);
    procedure tvServersExpanded(Sender: TObject; Node: TTreeNode);
    procedure tvServersCollapsed(Sender: TObject; Node: TTreeNode);
    procedure tvServersDblClick(Sender: TObject);
    procedure tvServersMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure tvServersChange(Sender: TObject; Node: TTreeNode);
    procedure tvServersKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure tvServersMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure tvServersDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure tvServersDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure tvServersEditing(Sender: TObject; Node: TTreeNode; var AllowEdit: Boolean);
    procedure tvServersEdited(Sender: TObject; Node: TTreeNode; var S: string);
    procedure tvServersCancelEdit(Sender: TObject; Node: TTreeNode);
    procedure tvServersContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure sbStatusResize(Sender: TObject);
    procedure sbSearchChange(Sender: TObject);
    procedure sbSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure tmrCloseTimer(Sender: TObject);
  protected
    procedure DoCreate; override;
  private
    FAppSettings: TRdcAppSettings;
    FSettingsLoadState: TRdcSettingsLoadState; // at startup, for WarnIfSettingsNotLoaded
    FClosing: Boolean;
    FFiles: TObjectList<TRdcFile>;
    FFilesConfirmed: Boolean;
    FFilter: string;
    // Groep verbinden: één keer aanmeldgegevens vragen voor alle servers (wachtwoord alleen tijdens het verbinden).
    FSessionWindows: TDictionary<TRdcServer, TfrmSessionWindow>;
    FAutoSaveTimer: TTimer;
    /// <summary>Work that may free servers or files, held back until no dialog is open (RunWithoutDialog).</summary>
    FDeferred: TList<TProc>;
    FDeferredTimer: TTimer;
    FBatchActive: Boolean;
    /// <summary>Started with files on the command line (e.g. a shortcut per environment): only those files open, and
    /// the list of files reopened at a normal start is left alone at exit.</summary>
    FCommandLineFiles: TArray<string>;
    FBatchUserName: string;
    FBatchDomain: string;
    FBatchPassword: string;
    FBatchRemember: Boolean;
    /// <summary>Group connect: the LAPS reader account's password typed once, for this account + target only.</summary>
    FBatchLapsKey: string;
    FBatchLapsPassword: string;
    // Onthouden wachtwoorden (Windows Referentiebeheer): welk opgeslagen wachtwoord een verbinding gebruikte, zodat
    // een door de server geweigerd wachtwoord automatisch vergeten wordt.
    FStoredPasswordUsed: TDictionary<TRdcServer, string>;
    FReconnectServers: TList<TRdcServer>; // "Reconnect" on an open session: connect again once it has disconnected
    FAdGuard: ICallbackGuard;
    /// <summary>Hosts left unchecked in the group connect list: no second question, the normal prompt.</summary>
    FBatchDeclinedKeys: TStringList;
    FAdRefreshing: TDictionary<string, Boolean>;
    FSelectingFromTree: Boolean; // tab is activated from the tree: keep the keyboard focus in the tree
    FVault: TRdcPasswordVault;
    FTailnetManager: TRdcTailnetManager;
    // Bereikbaarheid (ping op de achtergrond): status per doel (host:poort), en de huidige doelen.
    FPinger: TRdcPinger;
    FPingStates: TDictionary<string, TRdcPingResult>;
    FPingSince: TDictionary<string, TDateTime>;
    FPingTargetKeys: string;
    FPingLastSeen: TDictionary<string, TDateTime>;  // laatste keer bereikbaar (deze sessie)
    FPingChecked: TDictionary<string, TDateTime>;   // laatste controle
    FHintTreeNode: TTreeNode;
    FVaultTimer: TTimer;
    FShortcuts: TRdcClientShortcuts;
    /// <summary>User name and domain only on this PC per server, group or file (issue #66).</summary>
    FLocalLogons: TRdcLocalLogons;
    FShortcutData: TObjectList<TRdcTreeShortcut>;
    FFavoritesHeader: TTreeNode;
    FRecentHeader: TTreeNode;
    FConnectedHeader: TTreeNode;
    FConnectedCollapsed: Boolean;
    /// <summary>Servers shown under "Connected" (rebuilt only when this set changes).</summary>
    FConnectedShown: TArray<TRdcServer>;
    FFavoritesCollapsed: Boolean;
    FRecentCollapsed: Boolean;
    FCollapsedFiles: TList<TRdcFile>; // bestanden waarvan de hoofdknoop ingeklapt is (bij starten: alle)
    FForceClose: Boolean;
    FPanes: TRdcSessionPanes;
    FRenaming: Boolean;
    FRestoredTreeWidth: Integer;
    FSessions: TRdcSessionManager;
    FShown: Boolean;
    FTreeNodes: TDictionary<TRdcNode, TTreeNode>;
    // Formulier
    procedure InitializeForm;
    procedure FinalizeForm;
    procedure FormShown;
    procedure HandleDpiChanged;
    function CanCloseApplication: Boolean;
    procedure ForceCloseAfterTimeout;
    procedure HideWhileDisconnecting;
    procedure OpenStartupFiles;
    function CommandLineFiles: TArray<string>;
    procedure ApplyTitleSuffix;
    procedure CollapseAllFiles;
    procedure ShowOnlineManual;
    procedure ToggleDebugLog;
    procedure OpenDebugLog;
    procedure ClearDebugLog;
    /// <summary>At startup, at most once a day and only with the option on (in the background, no question when
    /// nothing is new).</summary>
    procedure StartAutomaticUpdateCheck;
    /// <summary>Asks GitHub for the latest release in a background thread; AInteractive (Help menu) always reports
    /// the result.</summary>
    procedure CheckForUpdates(AInteractive: Boolean);
    procedure UpdateCheckFinished(AOk: Boolean; const ARelease: TReleaseInfo; const AError: string; AInteractive: Boolean);
    procedure WarnIfStartedFromDownloads;
    procedure WarnIfSettingsNotLoaded;
    procedure UpdatePingTargets;
    procedure PingResultsArrived(const AResults: TArray<TRdcPingResult>);
    function PingKeyOf(AServer: TRdcServer; out AKey: string): Boolean;
    /// <summary>The server's effective route reaches it by its own name (ping and name check make sense).</summary>
    function RouteReachesTargetDirectly(AServer: TRdcServer): Boolean;
    /// <summary>TCP port for the ping fallback: the SSH port for SSH servers, otherwise the RDP port.</summary>
    function PingPortOf(AServer: TRdcServer): Integer;
    function PingStateOf(AServer: TRdcServer): TRdcPingState;
    procedure ShowPingStatusOfSelected;
    procedure UpdateTreeHint(X, Y: Integer);
    function TreeNodeHint(ATreeNode: TTreeNode): string;
    function ServerHint(AServer: TRdcServer): string;
    // Layout
    function MonitorConfigKey: string;
    procedure RestoreWindowLayout;
    procedure StoreWindowLayout;
    function CurrentRectInWorkspace(var ARect: TRect): Boolean;
    procedure RestoreTreeWidth;
    // Boom
    function AddTreeNode(AParent: TTreeNode; ANode: TRdcNode): TTreeNode;
    procedure BuildTree;
    function CompareTreeNodes(ANode1, ANode2: TTreeNode): Integer;
    procedure ApplyTreeFilter;
    procedure SelectFirstFileTreeNode;
    // Favorieten en Recent (bovenaan de boom)
    function AddShortcutSection(AHeaderKind: TRdcTreeShortcutKind; const ACaption: string; AImageIndex: Integer; const AServers: TArray<TRdcServer>; AItemKind: TRdcTreeShortcutKind; ACollapsed: Boolean): TTreeNode;
    function NewShortcutData(AKind: TRdcTreeShortcutKind; AServer: TRdcServer; AOrder: Integer): TRdcTreeShortcut;
    function NodeOfTreeNode(ATreeNode: TTreeNode): TRdcNode;
    procedure TreeNodesRecreating(ASender: TObject);
    procedure TreeNodesRecreated(ASender: TObject);
    procedure RebuildShortcutNodes;
    function SortedConnectedServers: TArray<TRdcServer>;
    procedure UpdateConnectedSection;
    procedure RemoveSelectedShortcut;
    function SelectedShortcut: TRdcTreeShortcut;
    function ShortcutCaption(AServer: TRdcServer): string;
    function ShortcutOf(ATreeNode: TTreeNode): TRdcTreeShortcut;
    procedure StoreShortcuts;
    procedure ToggleFavoriteSelected;
    procedure UpdateShortcutImages(ANode: TRdcNode);
    procedure RefreshAfterRename;
    procedure ShowOptions;
    procedure AnnounceLanguageChange(ALanguage: TUiLanguage);
    procedure FocusSearch;
    function HandleSearchKey(AKey: Word): Boolean;
    function NodeMatchesFilter(ANode: TRdcNode): Boolean;
    function HandleTreeKey(AKey: Word; AShift: TShiftState): Boolean;
    function NodeImageIndex(ANode: TRdcNode): Integer;
    procedure RebuildImages;
    procedure RemoveTreeMapping(ANode: TRdcNode);
    function SelectedNode: TRdcNode;
    function SelectedServer: TRdcServer;
    procedure SelectNode(ANode: TRdcNode);
    procedure SetGroupExpanded(ATreeNode: TTreeNode; AExpanded: Boolean);
    procedure SortTree;
    function TargetGroup: TRdcGroup;
    procedure UpdateNodeCaption(ANode: TRdcNode);
    procedure UpdateNodeImage(ANode: TRdcNode);
    // Boom: bewerken
    procedure AddNewGroup;
    /// <summary>PuTTY's saved SSH sessions as servers in the subgroup PuTTY of the target group.</summary>
    procedure ImportPuttySessions;
    procedure AddNewServer;
    procedure DuplicateSelectedServer;
    procedure AddNodeToTree(AGroup: TRdcGroup; ANode: TRdcNode);
    function ApplyRename(ATreeNode: TTreeNode; const AText: string): string;
    procedure DeleteSelectedNode;
    procedure EditSelectedProperties;
    procedure ApplyScaleToOpenSessions(ANode: TRdcNode);
    procedure EditProfilesOfSelectedFile;
    procedure EditTailnetsOfSelectedFile;
    procedure EditGatewaysOfSelectedFile;
    procedure EditWireGuardsOfSelectedFile;
    procedure EditSshJumpsOfSelectedFile;
    function IdInOtherFile(AFile: TRdcFile; const AId: string): Boolean;
    // IRdcSecretAccess (kluis voor de beheerschermen van Tailscale-netwerken en gateways)
    function CanStoreSecrets: Boolean;
    function HasSecret(const ATarget: string): Boolean;
    function LoadSecret(const ATarget, AReason: string; out ASecret: string): Boolean;
    function SaveSecret(const ATarget, AAccount, ASecret, AReason: string): Boolean;
    procedure DeleteSecret(const ATarget: string);
    procedure DeleteSecretsWithPrefix(const APrefix: string);
    // IRdcLocalProfiles (local credential profiles in settings.json, issue #4)
    function IRdcLocalProfiles.Find = LocalProfileFind;
    procedure IRdcLocalProfiles.Store = LocalProfileStore;
    function IRdcLocalProfiles.Names = LocalProfileNames;
    function LocalProfileFind(const AName: string; out ALogon: string): Boolean;
    procedure LocalProfileStore(const AName, ALogon: string);
    function LocalProfileNames: TArray<string>;
    // IRdcLocalLogons (user name and domain only on this PC per server or group, issue #66)
    function IRdcLocalLogons.Find = LocalLogonFind;
    procedure IRdcLocalLogons.Store = StoreLocalLogon;
    function LocalLogonFind(ANode: TRdcNode; out ALogon: string): Boolean;
    procedure WakeSelectedServer;
    procedure OpenSelectedInWindowsTerminal;
    procedure StartRenameSelected;
    // Boom: slepen
    function CanDropAt(ASource: TObject; X, Y: Integer): Boolean;
    procedure DropSelectedNodeAt(X, Y: Integer);
    function DropTarget(ADragged: TRdcNode; X, Y: Integer; out ATargetGroup: TRdcGroup; out ABefore: TRdcNode): Boolean;
    procedure StartTreeDrag(AButton: TMouseButton; AShift: TShiftState; X, Y: Integer);
    procedure SelectNodeForContextMenu(const AMousePos: TPoint);
    // Bestanden
    procedure AddFile(AFile: TRdcFile);
    function CloseFile(AFile: TRdcFile; AAskSave: Boolean): Boolean;
    procedure CloseSelectedFile;
    function ConfirmSaveFile(AFile: TRdcFile): Boolean;
    function ExternalChangePrompt(AFile: TRdcFile): TRdcExternalChangeAction;
    function FileDisplayText(AFile: TRdcFile): string;
    procedure MarkModified(ANode: TRdcNode);
    procedure AutoSaveTimerFired(Sender: TObject);
    procedure AutoSaveModifiedFiles;
    procedure ScheduleAutoSave;
    function DialogOpen: Boolean;
    procedure RunWithoutDialog(const AProc: TProc);
    procedure DeferredTimerFired(Sender: TObject);
    procedure RunDeferred;
    procedure NewFile;
    procedure CloseUntouchedNewFiles;
    function OpenFile(const AFileName: string; AQuiet: Boolean = False): TRdcFile;
    procedure OpenFilesWithDialog;
    procedure OpenRecentFile(AIndex: Integer);
    procedure RecentFileClick(Sender: TObject);
    procedure ReloadFile(AFile: TRdcFile);
    procedure ShowLoadedFile(AFile: TRdcFile);
    function SessionCountOf(AFile: TRdcFile): Integer;
    procedure SaveAllFiles;
    function SaveFile(AFile: TRdcFile; ASaveAs: Boolean): Boolean;
    procedure SaveSelectedFile(ASaveAs: Boolean);
    function SelectedFile: TRdcFile;
    procedure ShowLoadWarnings(AFile: TRdcFile);
    procedure WarnAboutRedirections(AFile: TRdcFile);
    function AdRootOf(ANode: TRdcNode): TRdcGroup;
    function AdApprovalKey(AGroup: TRdcGroup): string;
    function ConfirmAdQuery(AGroup: TRdcGroup): Boolean;
    procedure RefreshSelectedAdGroup;
    procedure RefreshAdGroup(AGroup: TRdcGroup; AInteractive: Boolean);
    procedure AdQueryFinished(AFile: TRdcFile; const APath, AKey: string; AOk: Boolean; const AEntries: TArray<TRdcAdEntry>; const AError: string; AInteractive: Boolean);
    procedure RefreshAdGroupsOnOpen(AFile: TRdcFile);
    procedure ShowAdSyncSummary(AGroup: TRdcGroup; const AResult: TRdcAdSyncResult);
    procedure AcceptRedirectionsOf(AFile: TRdcFile);
    procedure UpdateFileNodeText(AFile: TRdcFile);
    procedure UpdateRecentMenu;
    // Sessies en tabs
    procedure ActivateServerTab(AServer: TRdcServer);
    procedure ActiveTabChanged;
    function ActiveServer: TRdcServer;
    procedure CloseServerTab(AServer: TRdcServer);
    procedure CloseTabServer;
    procedure ConnectNodeAtCursor;
    procedure ConnectSelectedServer;
    procedure ConnectServer(AServer: TRdcServer);
    procedure ConnectSelectedGroup;
    // Onthouden wachtwoorden
    function CredentialTargetFor(AServer: TRdcServer; const AUserName, ADomain: string): string;
    function LoadRememberedPassword(AServer: TRdcServer; const AContext: TRdcCredentialContext; const AUserName, ADomain: string; out APassword: string): TRdcLoadResult;
    procedure RememberPassword(AServer: TRdcServer; const AContext: TRdcCredentialContext; const AUserName, ADomain, APassword: string);
    function ConfirmHostApproval(const AAccount: string; const AMissing: TArray<TRdcHostRef>): Boolean;
    procedure RememberUserName(ANode: TRdcNode; const AUserName, ADomain: string; AWhere: TRdcRememberUser);
    /// <summary>Stores (empty: removes) the logon of ANode only on this PC (issue #66) and saves settings.json.</summary>
    procedure StoreLocalLogon(ANode: TRdcNode; const ALogon: string);
    function ApproveGroupHosts(const AServers: TArray<TRdcServer>; const AUserName, ADomain: string): Boolean;
    function HasRememberedPassword(AServer: TRdcServer; const AUserName, ADomain: string): Boolean;
    function AccountText(const AUserName, ADomain: string): string;
    // Wachtwoordkluis (hoofdwachtwoord)
    function CreateVault: Boolean;
    procedure ReportVaultUnreadable;
    procedure ReportVaultSaveFailed(const AWhat: string);
    function EnsureVaultUnlocked(const AReason: string): Boolean;
    procedure ResetVaultAfterForgotten;
    procedure LockVault;
    procedure ChangeMasterPassword;
    procedure VaultTimerFired(Sender: TObject);
    procedure AutoLockVault;
    procedure UpdateVaultStatus;
    procedure DropLegacyPasswords;
    procedure ForgetSelectedPassword;
    procedure HandleRejectedPassword(AServer: TRdcServer);
    procedure ApplicationException(Sender: TObject; E: Exception);
    procedure ReportUnexpectedException(E: Exception);
    function ConfirmForgetAllPasswords: Boolean;
    function ApplyRememberPasswordsOption(AWanted: Boolean): Boolean;
    // Losmaken (eigen venster / volledig scherm)
    procedure DetachServer(AServer: TRdcServer; AFullScreen: Boolean);
    // Schaal van een open sessie (tab-menu)
    procedure SetTabServerScale(APercent: Integer);
    procedure UpdateScaleMenu;
    procedure DockServer(AServer: TRdcServer);
    procedure DockAllServers;
    procedure FocusDetachedSession(AServer: TRdcServer);
    function SessionWindowOf(AServer: TRdcServer): TfrmSessionWindow;
    procedure SessionWindowActivated(ASender: TObject; AServer: TRdcServer);
    procedure SessionWindowDockRequest(ASender: TObject; AServer: TRdcServer);
    procedure SessionWindowFullScreenToggle(ASender: TObject; AServer: TRdcServer);
    procedure SessionWindowHostResized(ASender: TObject; AServer: TRdcServer);
    procedure DisconnectSelectedGroup;
    function SelectedGroupServers: TArray<TRdcServer>;
    function CredentialRequest(AServer: TRdcServer; const AContext: TRdcCredentialContext; var AUserName, ADomain: string; out APassword: string; out AFromVault: Boolean): Boolean;
    /// <summary>Asks once per PC whether a local shell's start command may run (it comes from the file).</summary>
    function ApproveStartCommand(AServer: TRdcServer): Boolean;
    function AskSshUser(AServer: TRdcServer; out AUserName: string): Boolean;
    function AskLapsPassword(AServer: TRdcServer; const AUserName, ATarget: string; out APassword: string): Boolean;
    procedure RememberSshUser(AServer: TRdcServer; const AUserName: string);
    function StartCommandKeyOf(ANode: TRdcNode): string;
    /// <summary>The user set or changed the start command in the properties dialog: that counts as approval.</summary>
    procedure ApproveEditedStartCommand(ANode: TRdcNode; const AKeyBefore: string);
    procedure TailnetOptions(ADef: TRdcTailnetDef; out AMatchHostName, AAllowShared: Boolean);
    procedure DisconnectSelectedServer;
    procedure ShowTabOfSelectedServer;
    function OpenSessionsCloseQuestion(AActive: Integer): string;
    procedure CloseTabAfterDisconnect(AServer: TRdcServer);
    procedure DisconnectTabServer;
    procedure MoveTabServerToOtherPane;
    procedure PanesActiveChanged(ASender: TObject);
    procedure PanesCloseRequest(ASender: TObject; AServer: TRdcServer);
    procedure PanesLayoutChanged(ASender: TObject);
    procedure PlaceNewHost(AServer: TRdcServer; AHost: TControl);
    procedure ReconnectTabServer;
    procedure ReconnectAfterDisconnect(AServer: TRdcServer);
    procedure RestoreGrid;
    procedure StoreGrid;
    procedure ApplyGridPreset(APresetTag: Integer);
    procedure ChooseCustomGrid;
    procedure EqualizeGrid;
    procedure SetGrid(AColumns, ARows: Integer);
    procedure UpdateGridActions;
    procedure SessionsActivated(ASender: TObject; AServer: TRdcServer);
    // Thema
    procedure SetTheme(ATheme: TUiTheme);
    procedure SwitchThemeNowOrLater(ATheme: TUiTheme; AAnnounce: Boolean);
    procedure SystemThemeChanged;
    procedure WMSettingChange(var AMessage: TWMSettingChange); message WM_SETTINGCHANGE;
    procedure SessionsDisplayChanged(ASender: TObject; AServer: TRdcServer);
    procedure SessionsStateChanged(ASender: TObject; AServer: TRdcServer);
    procedure SessionsPendingFreed(ASender: TObject);
    procedure ShowActiveSession;
    function TabImageFor(AServer: TRdcServer): Integer;
    function TabMenuServer: TRdcServer;
    procedure UpdateActionStates;
    procedure UpdateStatusBar;
    function AppVersionText: string;
    /// <summary>yyyy.mm.dd.xxx of this exe ('' without version info).</summary>
    function AppVersionNumber: string;
    procedure LayoutStatusBar;
    procedure UpdateTabImages;
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.dfm}

uses
  System.Generics.Defaults, System.IOUtils,
  mvr.Core.Version, mvr.Win.Shell, mvr.Win.UpdateCheck,
  RdcmX.Log, RdcmX.PuttyImport, RdcmX.Route.SshJump, RdcmX.Route.Tailscale, RdcmX.Route.WireGuard, RdcmX.Terminal.Commands, RdcmX.Terminal.Session, RdcmX.UI.Gateways, RdcmX.UI.HostApproval, RdcmX.UI.Icons, RdcmX.UI.MasterPassword, RdcmX.UI.Options, RdcmX.UI.Profiles, RdcmX.UI.Properties, RdcmX.UI.PuttyImport, RdcmX.UI.SshJumpPrompts, RdcmX.UI.SshJumps, RdcmX.UI.SshUserPrompt, RdcmX.UI.Tailnets, RdcmX.UI.WireGuards, RdcmX.WakeOnLan;

const
  cMinTreeWidth96 = 120;
  // GitHub repository of the update check (version.json asset first, then the API; mvr.Core.UpdateCheck).
  cRdcGitHubRepo: TGitHubRepo = (Owner: 'mvanrijnen'; Name: 'RDCManagerX');

{ Event-handlers: alleen doorverwijzen }

procedure TfrmMain.DoCreate;
begin
  // Translate the DFM texts before OnCreate. The toolbar menu copies the captions of mmMain into its buttons when
  // the menu is assigned, so assign it again to show the translated captions.
  TranslateComponent(Self);
  tbMenu.Menu := nil;
  tbMenu.Menu := mmMain;
  inherited;
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  InitializeForm;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  FinalizeForm;
end;

procedure TfrmMain.FormShow(Sender: TObject);
begin
  FormShown;
end;

procedure TfrmMain.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  StoreWindowLayout;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := CanCloseApplication;
end;

procedure TfrmMain.FormAfterMonitorDpiChanged(Sender: TObject; OldDPI, NewDPI: Integer);
begin
  HandleDpiChanged;
end;

procedure TfrmMain.tmrCloseTimer(Sender: TObject);
begin
  ForceCloseAfterTimeout;
end;

procedure TfrmMain.alMainUpdate(Action: TBasicAction; var Handled: Boolean);
begin
  UpdateActionStates;
  Handled := True;
end;

procedure TfrmMain.actConnectExecute(Sender: TObject);
begin
  ConnectSelectedServer;
end;

procedure TfrmMain.tvServersMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
begin
  UpdateTreeHint(X, Y);
end;

procedure TfrmMain.tvServersChange(Sender: TObject; Node: TTreeNode);
begin
  ShowTabOfSelectedServer;
  ShowPingStatusOfSelected;
end;

procedure TfrmMain.actDisconnectExecute(Sender: TObject);
begin
  DisconnectSelectedServer;
end;

procedure TfrmMain.actNewServerExecute(Sender: TObject);
begin
  AddNewServer;
end;

procedure TfrmMain.actNewGroupExecute(Sender: TObject);
begin
  AddNewGroup;
end;

procedure TfrmMain.actImportPuttyExecute(Sender: TObject);
begin
  ImportPuttySessions;
end;

procedure TfrmMain.actDuplicateServerExecute(Sender: TObject);
begin
  DuplicateSelectedServer;
end;

procedure TfrmMain.actRenameExecute(Sender: TObject);
begin
  StartRenameSelected;
end;

procedure TfrmMain.actDeleteExecute(Sender: TObject);
begin
  DeleteSelectedNode;
end;

procedure TfrmMain.actPropertiesExecute(Sender: TObject);
begin
  EditSelectedProperties;
end;

procedure TfrmMain.actExitExecute(Sender: TObject);
begin
  Close;
end;

procedure TfrmMain.actNewFileExecute(Sender: TObject);
begin
  NewFile;
end;

procedure TfrmMain.actOpenExecute(Sender: TObject);
begin
  OpenFilesWithDialog;
end;

procedure TfrmMain.actSaveExecute(Sender: TObject);
begin
  SaveSelectedFile(False);
end;

procedure TfrmMain.actSaveAsExecute(Sender: TObject);
begin
  SaveSelectedFile(True);
end;

procedure TfrmMain.actSaveAllExecute(Sender: TObject);
begin
  SaveAllFiles;
end;

procedure TfrmMain.actCloseFileExecute(Sender: TObject);
begin
  CloseSelectedFile;
end;

procedure TfrmMain.actProfilesExecute(Sender: TObject);
begin
  EditProfilesOfSelectedFile;
end;

procedure TfrmMain.actTailnetsExecute(Sender: TObject);
begin
  EditTailnetsOfSelectedFile;
end;

procedure TfrmMain.actGatewaysExecute(Sender: TObject);
begin
  EditGatewaysOfSelectedFile;
end;

procedure TfrmMain.actWireGuardsExecute(Sender: TObject);
begin
  EditWireGuardsOfSelectedFile;
end;

procedure TfrmMain.actSshJumpsExecute(Sender: TObject);
begin
  EditSshJumpsOfSelectedFile;
end;

procedure TfrmMain.actWakeOnLanExecute(Sender: TObject);
begin
  WakeSelectedServer;
end;

procedure TfrmMain.actFavoriteExecute(Sender: TObject);
begin
  ToggleFavoriteSelected;
end;

procedure TfrmMain.actLockVaultExecute(Sender: TObject);
begin
  LockVault;
end;

procedure TfrmMain.actChangeMasterPasswordExecute(Sender: TObject);
begin
  ChangeMasterPassword;
end;

procedure TfrmMain.actForgetPasswordExecute(Sender: TObject);
begin
  ForgetSelectedPassword;
end;

procedure TfrmMain.actOpenInWindowsTerminalExecute(Sender: TObject);
begin
  OpenSelectedInWindowsTerminal;
end;

procedure TfrmMain.actConnectGroupExecute(Sender: TObject);
begin
  ConnectSelectedGroup;
end;

procedure TfrmMain.actTabDetachExecute(Sender: TObject);
begin
  DetachServer(TabMenuServer, False);
end;

procedure TfrmMain.actTabFullScreenExecute(Sender: TObject);
begin
  DetachServer(TabMenuServer, True);
end;

procedure TfrmMain.actTabDockExecute(Sender: TObject);
begin
  DockServer(TabMenuServer);
end;

procedure TfrmMain.pmtScaleItemClick(Sender: TObject);
begin
  SetTabServerScale(TMenuItem(Sender).Tag);
end;

procedure TfrmMain.pmTabsPopup(Sender: TObject);
begin
  UpdateScaleMenu;
end;

procedure TfrmMain.actDisconnectGroupExecute(Sender: TObject);
begin
  DisconnectSelectedGroup;
end;

procedure TfrmMain.actAdRefreshExecute(Sender: TObject);
begin
  RefreshSelectedAdGroup;
end;

procedure TfrmMain.actHelpOnlineExecute(Sender: TObject);
begin
  ShowOnlineManual;
end;

procedure TfrmMain.actHelpCheckUpdatesExecute(Sender: TObject);
begin
  CheckForUpdates(True);
end;

procedure TfrmMain.actDebugLogExecute(Sender: TObject);
begin
  ToggleDebugLog;
end;

procedure TfrmMain.actDebugLogOpenExecute(Sender: TObject);
begin
  OpenDebugLog;
end;

procedure TfrmMain.actDebugLogClearExecute(Sender: TObject);
begin
  ClearDebugLog;
end;

procedure TfrmMain.actOptionsExecute(Sender: TObject);
begin
  ShowOptions;
end;

procedure TfrmMain.actTabReconnectExecute(Sender: TObject);
begin
  ReconnectTabServer;
end;

procedure TfrmMain.actTabDisconnectExecute(Sender: TObject);
begin
  DisconnectTabServer;
end;


procedure TfrmMain.actTabCloseExecute(Sender: TObject);
begin
  CloseTabServer;
end;

procedure TfrmMain.actTabMoveToOtherPaneExecute(Sender: TObject);
begin
  MoveTabServerToOtherPane;
end;

procedure TfrmMain.actGridPresetExecute(Sender: TObject);
begin
  ApplyGridPreset(TAction(Sender).Tag);
end;

procedure TfrmMain.actGridCustomExecute(Sender: TObject);
begin
  ChooseCustomGrid;
end;

procedure TfrmMain.actGridEqualizeExecute(Sender: TObject);
begin
  EqualizeGrid;
end;

procedure TfrmMain.actThemeSystemExecute(Sender: TObject);
begin
  SetTheme(TUiTheme.System);
end;

procedure TfrmMain.actThemeLightExecute(Sender: TObject);
begin
  SetTheme(TUiTheme.Light);
end;

procedure TfrmMain.actThemeDarkExecute(Sender: TObject);
begin
  SetTheme(TUiTheme.Dark);
end;

procedure TfrmMain.WMSettingChange(var AMessage: TWMSettingChange);
begin
  inherited;
  if (AMessage.Section <> nil) and SameText(AMessage.Section, 'ImmersiveColorSet') then
    SystemThemeChanged;
end;

procedure TfrmMain.tvServersCompare(Sender: TObject; Node1, Node2: TTreeNode; Data: Integer; var Compare: Integer);
begin
  Compare := CompareTreeNodes(Node1, Node2);
end;

procedure TfrmMain.tvServersExpanded(Sender: TObject; Node: TTreeNode);
begin
  SetGroupExpanded(Node, True);
end;

procedure TfrmMain.tvServersCollapsed(Sender: TObject; Node: TTreeNode);
begin
  SetGroupExpanded(Node, False);
end;

procedure TfrmMain.tvServersDblClick(Sender: TObject);
begin
  ConnectNodeAtCursor;
end;

procedure TfrmMain.tvServersKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if HandleTreeKey(Key, Shift) then
    Key := 0;
end;

procedure TfrmMain.tvServersMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  StartTreeDrag(Button, Shift, X, Y);
end;

procedure TfrmMain.tvServersContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
begin
  SelectNodeForContextMenu(MousePos);
end;

procedure TfrmMain.sbStatusResize(Sender: TObject);
begin
  LayoutStatusBar;
end;

procedure TfrmMain.sbSearchChange(Sender: TObject);
begin
  ApplyTreeFilter;
end;

procedure TfrmMain.sbSearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if HandleSearchKey(Key) then
    Key := 0;
end;

procedure TfrmMain.tvServersDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Accept := CanDropAt(Source, X, Y);
end;

procedure TfrmMain.tvServersDragDrop(Sender, Source: TObject; X, Y: Integer);
begin
  if CanDropAt(Source, X, Y) then
    DropSelectedNodeAt(X, Y);
end;

procedure TfrmMain.tvServersEditing(Sender: TObject; Node: TTreeNode; var AllowEdit: Boolean);
begin
  AllowEdit := FRenaming and (TObject(Node.Data) is TRdcNode);
end;

procedure TfrmMain.tvServersEdited(Sender: TObject; Node: TTreeNode; var S: string);
begin
  S := ApplyRename(Node, S);
end;

procedure TfrmMain.tvServersCancelEdit(Sender: TObject; Node: TTreeNode);
begin
  FRenaming := False;
end;

procedure TfrmMain.RecentFileClick(Sender: TObject);
begin
  OpenRecentFile(TMenuItem(Sender).Tag);
end;

{ Formulier }

procedure TfrmMain.InitializeForm;
begin
  Application.OnException := ApplicationException;
  ApplyTitleSuffix;
  FFiles := TObjectList<TRdcFile>.Create(True);
  FTreeNodes := TDictionary<TRdcNode, TTreeNode>.Create;
  FAppSettings := TRdcAppSettings.Create;
  FAppSettings.Load;
  FSettingsLoadState := FAppSettings.LoadState;
  FShortcutData := TObjectList<TRdcTreeShortcut>.Create(True);
  FCollapsedFiles := TList<TRdcFile>.Create;
  FShortcuts := TRdcClientShortcuts.Create;
  FShortcuts.MaxRecent := FAppSettings.RecentServerCount;
  TRdcTerminalSession.SetCopyOnSelect(FAppSettings.TerminalCopyOnSelect);
  FShortcuts.LoadFrom(FAppSettings.Favorites, FAppSettings.RecentServers);
  FLocalLogons := TRdcLocalLogons.Create;
  FLocalLogons.LoadFrom(FAppSettings.LocalLogons);

  tvServers.OnNodesRecreating := TreeNodesRecreating;
  tvServers.OnNodesRecreated := TreeNodesRecreated;

  FSessions := TRdcSessionManager.Create(pnlSession);
  FSessions.OnStateChanged := SessionsStateChanged;
  FSessions.OnDisplayChanged := SessionsDisplayChanged;
  FSessions.OnPendingFreed := SessionsPendingFreed;
  FSessions.OnCredentialRequest := CredentialRequest;
  FSessions.OnApproveStartCommand := ApproveStartCommand;
  FSessions.OnAskSshUser := AskSshUser;
  FSessions.OnAskLapsPassword := AskLapsPassword;
  FSessions.OnPlaceHost := PlaceNewHost;
  FSessionWindows := TDictionary<TRdcServer, TfrmSessionWindow>.Create;
  FStoredPasswordUsed := TDictionary<TRdcServer, string>.Create;
  FReconnectServers := TList<TRdcServer>.Create;
  FAdRefreshing := TDictionary<string, Boolean>.Create;
  FBatchDeclinedKeys := TStringList.Create;
  FBatchDeclinedKeys.CaseSensitive := False;
  FAdGuard := NewCallbackGuard;
  FVault := TRdcPasswordVault.Create(TRdcWindowsBlobStore.Create);
  FTailnetManager := TRdcTailnetManager.Create;
  FPingStates := TDictionary<string, TRdcPingResult>.Create;
  FPingSince := TDictionary<string, TDateTime>.Create;
  FPingLastSeen := TDictionary<string, TDateTime>.Create;
  FPingChecked := TDictionary<string, TDateTime>.Create;
  Application.HintHidePause := 10000; // tooltips met meerdere regels: tijd om te lezen
  FPinger := TRdcPinger.Create(PingResultsArrived);
  FPinger.SetInterval(FAppSettings.PingIntervalSec * 1000);
  RdcTailscaleRoute.Manager := FTailnetManager;
  RdcWireGuardRoute.Manager := FTailnetManager;
  RdcSshJumpRoute.Manager := FTailnetManager;
  RdcSshJumpRoute.OnApproveHostKey := RdcApproveSshHostKey;
  RdcSshJumpRoute.OnAskSecret := RdcAskSshJumpSecret;
  RdcTailscaleRoute.OnOptions := TailnetOptions;
  RdcLocalProfiles := Self;
  RdcLocalLogons := Self;
  FSessions.Secrets := Self;
  FVaultTimer := TTimer.Create(Self);
  FVaultTimer.Interval := 30000;
  FVaultTimer.OnTimer := VaultTimerFired;
  DropLegacyPasswords;
  FDeferred := TList<TProc>.Create;
  FDeferredTimer := TTimer.Create(Self);
  FDeferredTimer.Enabled := False;
  FDeferredTimer.Interval := 250;
  FDeferredTimer.OnTimer := DeferredTimerFired;
  FAutoSaveTimer := TTimer.Create(Self);
  FAutoSaveTimer.Enabled := False;
  FAutoSaveTimer.Interval := 2000;
  FAutoSaveTimer.OnTimer := AutoSaveTimerFired;
  FSessions.OnActivated := SessionsActivated;

  FPanes := TRdcSessionPanes.Create(pnlSession, lblPlaceholder, ilNodes, pmTabs);
  FPanes.EmptyText := _('Geen open sessies.'#13#10#13#10'Dubbelklik op een server in de boom (of selecteer hem en druk op Enter) om te verbinden.');
  FPanes.EmptyPaneText := _('Leeg vak'#13#10#13#10'Sleep een tab hierheen of klik hier en dubbelklik op een server.');
  FPanes.ApplyColors(IsActiveStyleDark);
  FPanes.OnActiveChanged := PanesActiveChanged;
  FPanes.OnCloseRequest := PanesCloseRequest;
  FPanes.OnLayoutChanged := PanesLayoutChanged;
  FPanes.OnTabImage := TabImageFor;
  RestoreGrid;

  RestoreWindowLayout;
  RebuildImages;
  sbStatus.Panels[3].Text := AppVersionText;
  LayoutStatusBar;
  BuildTree;
  UpdateRecentMenu;
  ShowActiveSession;
  // Bestanden pas openen als het venster er staat (meldingen hebben een eigenaar nodig).
  TThread.ForceQueue(nil, OpenStartupFiles);
end;

procedure TfrmMain.FinalizeForm;
var
  lFile: TRdcFile;
begin
  // AD queries still running in the background must not deliver into a closing form.
  if FAdGuard <> nil then
    FAdGuard.Invalidate;
  if FAppSettings <> nil then
  begin
    // A start with files on the command line is its own environment: the normal start keeps its own files.
    if Length(FCommandLineFiles) = 0 then
    begin
      FAppSettings.OpenFiles.Clear;
      if FFiles <> nil then
        for lFile in FFiles do
          if lFile.FileName <> '' then
            FAppSettings.OpenFiles.Add(lFile.FileName);
    end;
    StoreGrid;
    StoreShortcuts;
    FAppSettings.Save;
  end;
  // Losgemaakte sessies eerst terug: een host mag niet met zijn (Win32-)venster mee verdwijnen.
  DockAllServers;
  FreeAndNil(FPinger); // wacht op de lopende ronde; nog niet afgeleverde resultaten vervallen
  FreeAndNil(FPingStates);
  FreeAndNil(FPingSince);
  FreeAndNil(FPingLastSeen);
  FreeAndNil(FPingChecked);
  FreeAndNil(FSessionWindows);
  FreeAndNil(FStoredPasswordUsed);
  FreeAndNil(FReconnectServers);
  FreeAndNil(FAdRefreshing);
  if FDeferredTimer <> nil then
    FDeferredTimer.Enabled := False;
  FreeAndNil(FDeferred);
  FreeAndNil(FBatchDeclinedKeys);
  if FVaultTimer <> nil then
    FVaultTimer.Enabled := False;
  FreeAndNil(FVault); // vergrendelt en wist de sleutel
  FreeAndNil(FPanes);
  FreeAndNil(FShortcuts);
  FreeAndNil(FShortcutData);
  FreeAndNil(FCollapsedFiles);
  FreeAndNil(FSessions);
  RdcTailscaleRoute.Manager := nil;
  RdcWireGuardRoute.Manager := nil;
  RdcSshJumpRoute.Manager := nil;
  RdcSshJumpRoute.OnApproveHostKey := nil;
  RdcSshJumpRoute.OnAskSecret := nil;
  RdcTailscaleRoute.OnOptions := nil;
  RdcLocalProfiles := nil;
  RdcLocalLogons := nil;
  FreeAndNil(FLocalLogons);
  FreeAndNil(FTailnetManager); // na de sessies: sluit alle Tailscale-netwerken (ephemeral nodes melden zich af)
  FreeAndNil(FTreeNodes);
  FreeAndNil(FFiles);
  FreeAndNil(FAppSettings);
end;

procedure TfrmMain.FormShown;
begin
  // Pas nu is de schaal voor de monitor bekend (Per-Monitor V2).
  RebuildImages;
  LayoutStatusBar;
  if not FShown then
  begin
    FShown := True;
    RestoreTreeWidth;
    TThread.ForceQueue(nil, WarnIfStartedFromDownloads);
    TThread.ForceQueue(nil, WarnIfSettingsNotLoaded);
    TThread.ForceQueue(nil, StartAutomaticUpdateCheck);
  end;
end;

procedure TfrmMain.WarnIfStartedFromDownloads;
begin
  // Static imports of the Delphi RTL/VCL (version.dll, winspool.drv, wtsapi32.dll) are still looked up in the
  // exe's folder first; a Downloads folder may contain such a planted DLL (security review). Advise a folder of
  // its own.
  if TShellHelper.IsRunningFromDownloads then
    MessageDlg(_('RDCManagerX draait vanuit de map Downloads. Zet de exe liever in een eigen map (bijv. %LOCALAPPDATA%\Programs\RDCManagerX): in Downloads kunnen andere gedownloade bestanden, zoals een kwaadaardige DLL, worden meegeladen.'), mtWarning, [mbOK], 0);
end;

procedure TfrmMain.WarnIfSettingsNotLoaded;
begin
  case FSettingsLoadState of
    slsUnreadable:
      MessageDlg(Format(_('De instellingen konden niet worden gelezen (%s). RDCManagerX gebruikt nu de standaardinstellingen; wijzigingen in de instellingen worden pas na opnieuw starten weer bewaard.'), [FAppSettings.FileName]), mtWarning, [mbOK], 0);
    slsDamaged:
      MessageDlg(Format(_('Het bestand met instellingen is beschadigd (%s). RDCManagerX begint met de standaardinstellingen; het beschadigde bestand blijft bewaard als "settings.json.damaged".'), [FAppSettings.FileName]), mtWarning, [mbOK], 0);
  end;
end;

procedure TfrmMain.ApplyTitleSuffix;
const
  cSwitch = 'title:';
  cMaxLength = 80;
var
  lChar: Char;
  lIndex: Integer;
  lParam: string;
  lSuffix: string;
begin
  // /title:"Customer A" (user request: a shortcut per environment shows which one it is in the title bar and on the
  // taskbar). Without it, files on the command line give their names without folder and extension. Display only:
  // control characters dropped, length limited.
  lSuffix := '';
  for lIndex := 1 to ParamCount do
  begin
    lParam := ParamStr(lIndex);
    if (Length(lParam) > Length(cSwitch) + 1) and CharInSet(lParam[1], ['/', '-']) and SameText(Copy(lParam, 2, Length(cSwitch)), cSwitch) then
      lSuffix := Copy(lParam, Length(cSwitch) + 2, MaxInt);
  end;
  if lSuffix = '' then
    for lParam in CommandLineFiles do
    begin
      if lSuffix <> '' then
        lSuffix := lSuffix + ', ';
      lSuffix := lSuffix + TPath.GetFileNameWithoutExtension(lParam);
    end;
  lParam := '';
  for lChar in lSuffix do
    if lChar >= ' ' then
      lParam := lParam + lChar;
  lSuffix := Trim(Copy(lParam, 1, cMaxLength));
  if lSuffix = '' then
    Exit;
  Caption := 'RDCManagerX - ' + lSuffix;
  Application.Title := Caption;
end;

function TfrmMain.CommandLineFiles: TArray<string>;
var
  lIndex: Integer;
  lParam: string;
begin
  // Everything that is not a switch (/debuglog, -x) is a file name.
  Result := [];
  for lIndex := 1 to ParamCount do
  begin
    lParam := ParamStr(lIndex);
    if (lParam <> '') and not CharInSet(lParam[1], ['/', '-']) then
      Result := Result + [ExpandFileName(lParam)];
  end;
end;

procedure TfrmMain.OpenStartupFiles;
var
  lFileName: string;
begin
  FCommandLineFiles := CommandLineFiles;
  // Niet zichtbaar opbouwen: pas tekenen als alles geopend en ingeklapt is.
  tvServers.Items.BeginUpdate;
  try
    // Files on the command line (a shortcut per environment, or "Open with" in Explorer): only those. Otherwise the
    // files that were open at the last normal exit.
    if Length(FCommandLineFiles) > 0 then
      for lFileName in FCommandLineFiles do
        OpenFile(lFileName)
    else
      for lFileName in FAppSettings.OpenFiles.ToStringArray do
        OpenFile(lFileName, True);
    // Bij starten: alleen Favorieten en Recent open, de rest ingeklapt (gebruikerswens).
    CollapseAllFiles;
    UpdatePingTargets;
    // Geen bestanden: lege boom (Bestand > Nieuw bestand of Openen); geen automatisch leeg "Nieuw bestand" meer.
    if tvServers.Items.Count > 0 then
      tvServers.Items[0].Selected := True;
  finally
    tvServers.Items.EndUpdate;
  end;
end;

function TfrmMain.PingKeyOf(AServer: TRdcServer; out AKey: string): Boolean;
begin
  // Only for a route that reaches the server by its own name (Direct): through Tailscale or a gateway the server is
  // not directly reachable from this PC.
  AKey := '';
  Result := AServer.EffectiveRoute.PingEnabled and RouteReachesTargetDirectly(AServer) and (Trim(AServer.Name) <> '');
  if Result then
    AKey := TRdcPingTarget.Create(AServer.Name, PingPortOf(AServer)).Key;
end;

function TfrmMain.PingPortOf(AServer: TRdcServer): Integer;
begin
  if AServer.Settings.Protocol.IsSsh then
    Result := AServer.EffectiveSsh.Port
  else if AServer.Settings.Protocol.IsPsRemoting then
    Result := AServer.EffectivePsRemoting.Port
  else
    Result := AServer.EffectiveConnection.Port;
end;

function TfrmMain.RouteReachesTargetDirectly(AServer: TRdcServer): Boolean;
var
  lError: string;
  lProvider: TRdcRouteProvider;
begin
  // A local shell has no target to reach.
  if AServer.Settings.Protocol.IsShell then
    Exit(False);
  lProvider := RdcRouteProviderOf(AServer, lError);
  Result := (lProvider <> nil) and lProvider.ReachesTargetDirectly;
end;

function TfrmMain.PingStateOf(AServer: TRdcServer): TRdcPingState;
var
  lKey: string;
  lResult: TRdcPingResult;
begin
  if (FPingStates = nil) or not PingKeyOf(AServer, lKey) or not FPingStates.TryGetValue(lKey, lResult) then
    Exit(psUnknown);
  if lResult.Online and lResult.Mismatch then
    Result := psWrongHost
  else if lResult.Online then
    Result := psOnline
  else
    Result := psOffline;
end;

procedure TfrmMain.UpdatePingTargets;
var
  lFile: TRdcFile;
  lKey: string;
  lKeys: TStringList;
  lNode: TRdcNode;
  lServers: TList<TRdcNode>;
  lTargets: TArray<TRdcPingTarget>;
begin
  if FPinger = nil then
    Exit;
  lTargets := [];
  lKeys := TStringList.Create;
  lServers := TList<TRdcNode>.Create;
  try
    lKeys.Sorted := True;
    lKeys.Duplicates := dupIgnore;
    for lFile in FFiles do
    begin
      lServers.Clear;
      lFile.CollectServers(lServers);
      for lNode in lServers do
        if PingKeyOf(TRdcServer(lNode), lKey) and (lKeys.IndexOf(lKey) < 0) then
        begin
          lKeys.Add(lKey);
          lTargets := lTargets + [TRdcPingTarget.Create(lNode.Name, PingPortOf(TRdcServer(lNode)))];
        end;
    end;
    // Alleen doorgeven als de lijst echt veranderd is (anders start elke wijziging een nieuwe ronde).
    if lKeys.Text = FPingTargetKeys then
      Exit;
    FPingTargetKeys := lKeys.Text;
  finally
    lServers.Free;
    lKeys.Free;
  end;
  FPinger.SetTargets(lTargets);
end;

procedure TfrmMain.PingResultsArrived(const AResults: TArray<TRdcPingResult>);
var
  lChanged: Boolean;
  lNode: TRdcNode;
  lOld: TRdcPingResult;
  lResult: TRdcPingResult;
begin
  if FClosing or (FPingStates = nil) then
    Exit;
  lChanged := False;
  for lResult in AResults do
  begin
    if not FPingStates.TryGetValue(lResult.Key, lOld) or (lOld.Online <> lResult.Online) then
    begin
      FPingSince.AddOrSetValue(lResult.Key, Now);
      lChanged := True;
    end
    else if (lOld.Mismatch <> lResult.Mismatch) or not SameText(lOld.ActualName, lResult.ActualName) then
      lChanged := True;
    FPingStates.AddOrSetValue(lResult.Key, lResult);
    FPingChecked.AddOrSetValue(lResult.Key, Now);
    if lResult.Online then
      FPingLastSeen.AddOrSetValue(lResult.Key, Now);
  end;
  // Tooltip die nu zichtbaar is bijwerken bij de volgende muisbeweging.
  FHintTreeNode := nil;
  if lChanged then
    for lNode in FTreeNodes.Keys.ToArray do
      if lNode is TRdcServer then
        UpdateNodeImage(lNode);
  ShowPingStatusOfSelected;
end;

procedure TfrmMain.UpdateTreeHint(X, Y: Integer);
var
  lTreeNode: TTreeNode;
begin
  // Tooltip per knoop: alleen opnieuw opbouwen als de muis naar een andere knoop gaat.
  lTreeNode := tvServers.GetNodeAt(X, Y);
  if lTreeNode = FHintTreeNode then
    Exit;
  FHintTreeNode := lTreeNode;
  if lTreeNode = nil then
    tvServers.Hint := ''
  else
    tvServers.Hint := TreeNodeHint(lTreeNode);
  Application.CancelHint;
end;

function TfrmMain.TreeNodeHint(ATreeNode: TTreeNode): string;
var
  lCount: Integer;
  lNode: TRdcNode;
  lOnline: Integer;
  lServers: TList<TRdcNode>;
  lShortcut: TRdcTreeShortcut;
  lState: TRdcPingState;
begin
  lShortcut := ShortcutOf(ATreeNode);
  if (lShortcut <> nil) and (lShortcut.Kind = tskFavoritesHeader) then
    Exit(_('Favoriete servers (Server > Aan favorieten toevoegen)'));
  if (lShortcut <> nil) and (lShortcut.Kind = tskRecentHeader) then
    Exit(_('Laatst verbonden servers, nieuwste bovenaan (aantal: Bestand > Opties)'));
  if (lShortcut <> nil) and (lShortcut.Kind = tskConnectedHeader) then
    Exit(_('Servers met een open sessie; ze verdwijnen hier weer bij verbreken'));
  lNode := NodeOfTreeNode(ATreeNode);
  if lNode is TRdcServer then
    Exit(ServerHint(TRdcServer(lNode)));
  if not (lNode is TRdcGroup) then
    Exit('');
  // Groep of bestand: aantal servers en, met ping, hoeveel er bereikbaar zijn.
  lServers := TList<TRdcNode>.Create;
  try
    TRdcGroup(lNode).CollectServers(lServers);
    lCount := lServers.Count;
    lOnline := 0;
    for lNode in lServers do
    begin
      lState := PingStateOf(TRdcServer(lNode));
      if lState in [psOnline, psWrongHost] then
        Inc(lOnline);
    end;
  finally
    lServers.Free;
  end;
  if TObject(ATreeNode.Data) is TRdcFile then
    Result := Format(_('%s'#13#10'%d server(s)'), [IfThen(TRdcFile(ATreeNode.Data).FileName <> '', TRdcFile(ATreeNode.Data).FileName, _('Nog niet opgeslagen')), lCount])
  else
    Result := Format(_('%s'#13#10'%d server(s)'), [TRdcNode(ATreeNode.Data).Caption, lCount]);
  if lOnline > 0 then
    Result := Result + Format(_(', %d bereikbaar'), [lOnline]);
end;

function TfrmMain.ServerHint(AServer: TRdcServer): string;

  function SessionText(AState: TRdcSessionState): string;
  begin
    case AState of
      rssConnecting:
        Result := _('Verbinden...');
      rssConnected:
        Result := _('Verbonden');
      rssLoggedIn:
        Result := _('Aangemeld');
      rssDisconnecting:
        Result := _('Verbreken...');
    else
      Result := '';
    end;
  end;

var
  lChecked: TDateTime;
  lKey: string;
  lLines: TStringList;
  lLocalLogon: string;
  lLocalSource: TRdcNode;
  lResult: TRdcPingResult;
  lSeen: TDateTime;
  lSince: TDateTime;
begin
  lLines := TStringList.Create;
  try
    lLines.Add(AServer.Caption);
    if not SameText(AServer.Caption, AServer.Name) then
      lLines.Add(Format(_('Server: %s'), [AServer.Name]));
    // Issue #66: a user name only on this PC wins over the file, so say where it comes from.
    if AServer.LocalLogonSource(lLocalSource, lLocalLogon) then
    begin
      if lLocalSource = AServer then
        lLines.Add(Format(_('Aanmelden: %s (alleen op deze pc)'), [lLocalLogon]))
      else
        lLines.Add(Format(_('Aanmelden: %s (alleen op deze pc, van "%s")'), [lLocalLogon, lLocalSource.Caption]));
    end;
    // Sessie
    if FSessions.StateOf(AServer) <> rssDisconnected then
      lLines.Add(Format(_('Sessie: %s'), [SessionText(FSessions.StateOf(AServer))]))
    else if FSessions.HasError(AServer) then
      lLines.Add(_('Sessie: fout bij de laatste verbinding'));
    // Bereikbaarheid
    if not PingKeyOf(AServer, lKey) then
    begin
      if not RouteReachesTargetDirectly(AServer) then
        lLines.Add(_('Bereikbaarheid: niet gecontroleerd (de route gaat niet rechtstreeks naar de server)'))
      else
        lLines.Add(_('Bereikbaarheid: niet gecontroleerd (zet aan via Eigenschappen > Route)'));
    end
    else if not FPingStates.TryGetValue(lKey, lResult) then
      lLines.Add(_('Bereikbaarheid: nog niet gecontroleerd'))
    else
    begin
      if lResult.Online and lResult.Mismatch then
        lLines.Add(Format(_('Bereikbaarheid: op %s antwoordt %s, niet deze server (DNS-record verouderd?)'), [lResult.Address, lResult.ActualName]))
      else if lResult.Online then
        lLines.Add(Format(_('Bereikbaarheid: online (%d ms, %s)'), [lResult.RoundTripMs, lResult.Address]))
      else if FPingSince.TryGetValue(lKey, lSince) then
        lLines.Add(Format(_('Bereikbaarheid: niet bereikbaar sinds %s'), [FormatDateTime('dd-mm hh:nn', lSince)]))
      else
        lLines.Add(_('Bereikbaarheid: niet bereikbaar'));
      if FPingLastSeen.TryGetValue(lKey, lSeen) then
        lLines.Add(Format(_('Laatst gezien: %s'), [FormatDateTime('dd-mm-yyyy hh:nn:ss', lSeen)]))
      else
        lLines.Add(_('Laatst gezien: niet sinds de start van RDCManagerX'));
      if FPingChecked.TryGetValue(lKey, lChecked) then
        lLines.Add(Format(_('Laatste controle: %s'), [FormatDateTime('hh:nn:ss', lChecked)]));
    end;
    if AServer.Comment <> '' then
      lLines.Add(Format(_('Opmerking: %s'), [AServer.Comment]));
    Result := lLines.Text.TrimRight;
  finally
    lLines.Free;
  end;
end;

procedure TfrmMain.ShowPingStatusOfSelected;
var
  lKey: string;
  lResult: TRdcPingResult;
  lServer: TRdcServer;
  lSince: TDateTime;
begin
  // Alleen voor een niet-verbonden server met ping aan (anders laat de statusbalk zijn eigen meldingen staan).
  lServer := SelectedServer;
  if (lServer = nil) or (FSessions.StateOf(lServer) <> rssDisconnected) or not PingKeyOf(lServer, lKey) or not FPingStates.TryGetValue(lKey, lResult) then
    Exit;
  if lResult.Online and lResult.Mismatch then
    sbStatus.Panels[0].Text := Format(_('Op %s antwoordt %s, niet %s (DNS-record verouderd?)'), [lResult.Address, lResult.ActualName, lServer.Name])
  else if lResult.Online then
    sbStatus.Panels[0].Text := Format(_('%s is online (%d ms)'), [lServer.Caption, lResult.RoundTripMs])
  else if FPingSince.TryGetValue(lKey, lSince) then
    sbStatus.Panels[0].Text := Format(_('%s is niet bereikbaar (sinds %s)'), [lServer.Caption, FormatDateTime('hh:nn', lSince)])
  else
    sbStatus.Panels[0].Text := Format(_('%s is niet bereikbaar'), [lServer.Caption]);
end;

procedure TfrmMain.ShowOnlineManual;
const
  cOnlineManual = 'https://mvanrijnen.github.io/RDCManagerX/';
begin
  // The manual site in the UI language (fixed https URL, opened in the default browser).
  if UiLanguageCode = 'en' then
    TShellHelper.OpenHttpsUrl(cOnlineManual + 'en/')
  else
    TShellHelper.OpenHttpsUrl(cOnlineManual + 'nl/');
end;

procedure TfrmMain.ToggleDebugLog;
begin
  // Stored, so the log is already on at the next start (an exception right after startup is logged too).
  TRdcLog.SetEnabled(not TRdcLog.Enabled);
  FAppSettings.DebugLog := TRdcLog.Enabled;
  FAppSettings.Save;
end;

procedure TfrmMain.OpenDebugLog;
begin
  TShellHelper.OpenFile(TRdcLog.FileName);
end;

procedure TfrmMain.ClearDebugLog;
begin
  if not TRdcLog.Clear then
    MessageDlg(Format(_('De debuglog kon niet worden geleegd. Is het bestand nog geopend in een ander programma?'#13#10#13#10'%s'), [TRdcLog.FileName]), mtWarning, [mbOK], 0);
end;

procedure TfrmMain.StartAutomaticUpdateCheck;
begin
  if FAppSettings.CheckForUpdates and (FAppSettings.LastUpdateCheck <> FormatDateTime('yyyy-mm-dd', Date)) then
    CheckForUpdates(False);
end;

procedure TfrmMain.CheckForUpdates(AInteractive: Boolean);
var
  lGuard: ICallbackGuard;
begin
  lGuard := FAdGuard; // valid as long as the form lives
  if AInteractive then
    sbStatus.Panels[0].Text := _('Controleren op een nieuwe versie...');
  TThread.CreateAnonymousThread(
    procedure
    var
      lError: string;
      lOk: Boolean;
      lRelease: TReleaseInfo;
    begin
      lOk := TWinUpdateCheck.FetchLatestRelease(cRdcGitHubRepo, 'RDCManagerX', lRelease, lError);
      TThread.Queue(nil,
        procedure
        begin
          if lGuard.IsValid then
            UpdateCheckFinished(lOk, lRelease, lError, AInteractive);
        end);
    end).Start;
end;

procedure TfrmMain.UpdateCheckFinished(AOk: Boolean; const ARelease: TReleaseInfo; const AError: string; AInteractive: Boolean);
var
  lCurrent: string;
begin
  if FClosing then
    Exit;
  if not AOk then
  begin
    TRdcLog.Write('Update check failed: ' + AError);
    if AInteractive then
    begin
      sbStatus.Panels[0].Text := '';
      MessageDlg(Format(_('Controleren op een nieuwe versie is mislukt: %s'), [AError]), mtWarning, [mbOK], 0);
    end;
    Exit;
  end;
  FAppSettings.LastUpdateCheck := FormatDateTime('yyyy-mm-dd', Date);
  lCurrent := AppVersionNumber;
  TRdcLog.Write(Format('Update check: latest %s, this %s', [ARelease.Version, lCurrent]));
  if (lCurrent <> '') and not TAppVersion.IsNewer(ARelease.Version, lCurrent) then
  begin
    if AInteractive then
    begin
      sbStatus.Panels[0].Text := '';
      MessageDlg(Format(_('U hebt de nieuwste versie (%s).'), [lCurrent]), mtInformation, [mbOK], 0);
    end;
    Exit;
  end;
  sbStatus.Panels[0].Text := Format(_('Nieuwe versie %s beschikbaar (Help > Controleren op updates)'), [ARelease.Version]);
  // At startup only once per version; from the Help menu always.
  if not AInteractive and SameText(FAppSettings.AnnouncedVersion, ARelease.Version) then
    Exit;
  FAppSettings.AnnouncedVersion := ARelease.Version;
  if MessageDlg(Format(_('Versie %s van RDCManagerX is beschikbaar (u hebt %s).'#13#10#13#10'De downloadpagina openen? Er wordt niets automatisch gedownload of geïnstalleerd.'), [ARelease.Version, lCurrent]), mtInformation, [mbYes, mbNo], 0, mbYes) = mrYes then
    TShellHelper.OpenHttpsUrl(ARelease.PageUrl); // always a github.com release page (TUpdateCheck.ParseRelease)
end;

procedure TfrmMain.CollapseAllFiles;
var
  lFile: TRdcFile;
  lGroup: TRdcNode;
  lNodes: TList<TRdcNode>;
  lTreeNode: TTreeNode;
begin
  // Ook in het model (zonder "gewijzigd"), zodat een latere herbouw van de boom (bijv. na zoeken) ingeklapt blijft.
  lNodes := TList<TRdcNode>.Create;
  try
    for lFile in FFiles do
    begin
      lNodes.Clear;
      lFile.CollectNodes(lNodes);
      for lGroup in lNodes do
        if (lGroup is TRdcGroup) and TRdcGroup(lGroup).Expanded then
          TRdcGroup(lGroup).Expanded := False;
      if not FCollapsedFiles.Contains(lFile) then
        FCollapsedFiles.Add(lFile);
      if FTreeNodes.TryGetValue(lFile, lTreeNode) then
        lTreeNode.Collapse(True);
    end;
  finally
    lNodes.Free;
  end;
end;

procedure TfrmMain.HandleDpiChanged;
begin
  RebuildImages;
  FSessions.NotifyDpiChanged;
  UpdateStatusBar;
end;

function TfrmMain.OpenSessionsCloseQuestion(AActive: Integer): string;
const
  cMaxListed = 10;
var
  lCount: Integer;
  lNames: string;
  lServer: TRdcServer;
begin
  // Vraag bij afsluiten met de namen van de open sessies (maximaal cMaxListed).
  lNames := '';
  lCount := 0;
  for lServer in FSessions.ActiveServers do
  begin
    Inc(lCount);
    if lCount <= cMaxListed then
      lNames := lNames + #13#10'  - ' + lServer.Caption;
  end;
  if lCount > cMaxListed then
    lNames := lNames + #13#10 + Format(_('  ... en nog %d'), [lCount - cMaxListed]);
  Result := Format(_('Er zijn nog %d open sessie(s):%s'#13#10#13#10'Weet u zeker dat u RDCManagerX wilt afsluiten? Alle sessies worden verbroken (niet afgemeld).'), [AActive, lNames]);
end;

function TfrmMain.CanCloseApplication: Boolean;
var
  lActive: Integer;
  lFile: TRdcFile;
begin
  Result := True;
  if FForceClose then
    Exit;
  // Eerst niet-opgeslagen wijzigingen (één keer vragen, ook als het sluiten daarna op sessies wacht).
  if not FFilesConfirmed then
  begin
    for lFile in FFiles do
      if not ConfirmSaveFile(lFile) then
        Exit(False);
    FFilesConfirmed := True;
  end;
  lActive := FSessions.ActiveCount;
  if lActive = 0 then
    Exit;
  Result := False;
  if FClosing then
    Exit;
  if MessageDlg(OpenSessionsCloseQuestion(lActive), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    FFilesConfirmed := False;
    Exit;
  end;
  // Netjes verbreken; sluiten gebeurt zodra alles verbroken is (of na de time-out van tmrClose).
  FClosing := True;
  tmrClose.Enabled := True;
  FSessions.DisconnectAll;
  HideWhileDisconnecting;
end;

procedure TfrmMain.HideWhileDisconnecting;
begin
  // Het verbreken (wachten op OnDisconnected, max. tmrClose) gebeurt onzichtbaar; layout nu vastleggen, verborgen klopt die niet meer.
  StoreWindowLayout;
  Hide;
end;

procedure TfrmMain.ForceCloseAfterTimeout;
begin
  tmrClose.Enabled := False;
  FForceClose := True;
  Close;
end;

{ Layout }

function TfrmMain.MonitorConfigKey: string;
var
  lIndex: Integer;
  lMonitor: TMonitor;
begin
  // Aantal monitoren + positie/afmeting/DPI van elk: laptop los en laptop in docking krijgen elk een eigen layout.
  Result := '';
  for lIndex := 0 to Screen.MonitorCount - 1 do
  begin
    lMonitor := Screen.Monitors[lIndex];
    Result := Result + Format('%d,%d,%d,%d@%d;', [lMonitor.BoundsRect.Left, lMonitor.BoundsRect.Top, lMonitor.BoundsRect.Right, lMonitor.BoundsRect.Bottom, lMonitor.PixelsPerInch]);
  end;
end;

procedure TfrmMain.RestoreWindowLayout;
var
  lLayout: TRdcWindowLayout;
  lPlacement: TWindowPlacement;
  lRect: TRect;
begin
  lLayout := FAppSettings.GetLayout(MonitorConfigKey);
  FRestoredTreeWidth := lLayout.TreeWidth;
  if not lLayout.Valid or (lLayout.Width <= 0) or (lLayout.Height <= 0) then
    Exit;
  lRect := Rect(lLayout.Left, lLayout.Top, lLayout.Left + lLayout.Width, lLayout.Top + lLayout.Height);
  // Alleen herstellen als het venster op een bestaande monitor valt (anders: standaardpositie).
  if MonitorFromRect(@lRect, MONITOR_DEFAULTTONULL) = 0 then
    Exit;
  Position := poDesigned;
  FillChar(lPlacement, SizeOf(lPlacement), 0);
  lPlacement.length := SizeOf(lPlacement);
  GetWindowPlacement(Handle, @lPlacement);
  lPlacement.rcNormalPosition := lRect;
  lPlacement.showCmd := SW_HIDE;
  // Twee keer: de eerste keer kan een DPI-wissel (andere monitor) de afmeting nog aanpassen.
  SetWindowPlacement(Handle, @lPlacement);
  SetWindowPlacement(Handle, @lPlacement);
  if lLayout.Maximized then
    WindowState := wsMaximized;
end;

function TfrmMain.CurrentRectInWorkspace(var ARect: TRect): Boolean;
var
  lMonitor: HMONITOR;
  lMonitorInfo: TMonitorInfo;
  lWindowRect: TRect;
begin
  // WINDOWPLACEMENT werkt in werkgebied-coördinaten (verschoven als de taakbalk links/boven staat).
  Result := False;
  if not GetWindowRect(Handle, lWindowRect) then
    Exit;
  lMonitor := MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST);
  lMonitorInfo.cbSize := SizeOf(lMonitorInfo);
  if not GetMonitorInfo(lMonitor, @lMonitorInfo) then
    Exit;
  lWindowRect.Offset(-(lMonitorInfo.rcWork.Left - lMonitorInfo.rcMonitor.Left), -(lMonitorInfo.rcWork.Top - lMonitorInfo.rcMonitor.Top));
  ARect := lWindowRect;
  Result := True;
end;

procedure TfrmMain.StoreWindowLayout;
var
  lLayout: TRdcWindowLayout;
  lPlacement: TWindowPlacement;
begin
  // Verborgen = al vastgelegd in HideWhileDisconnecting.
  if (FAppSettings = nil) or not HandleAllocated or not Visible then
    Exit;
  FillChar(lPlacement, SizeOf(lPlacement), 0);
  lPlacement.length := SizeOf(lPlacement);
  if not GetWindowPlacement(Handle, @lPlacement) then
    Exit;
  // Gesnapt (Snap-indeling, Win+pijl, slepen naar de rand) telt voor Windows als "normaal", maar rcNormalPosition
  // is dan de positie van vóór het snappen. Daarom bij een normaal venster de werkelijke positie nemen.
  if not IsIconic(Handle) and not IsZoomed(Handle) then
    CurrentRectInWorkspace(lPlacement.rcNormalPosition);
  lLayout.Valid := True;
  lLayout.Left := lPlacement.rcNormalPosition.Left;
  lLayout.Top := lPlacement.rcNormalPosition.Top;
  lLayout.Width := lPlacement.rcNormalPosition.Width;
  lLayout.Height := lPlacement.rcNormalPosition.Height;
  // Geminimaliseerd afgesloten: herstellen zoals het vóór minimaliseren was.
  lLayout.Maximized := (WindowState = wsMaximized) or ((WindowState = wsMinimized) and (lPlacement.flags and WPF_RESTORETOMAXIMIZED <> 0));
  lLayout.TreeWidth := MulDiv(pnlLeft.Width, 96, CurrentPPI);
  FAppSettings.SetLayout(MonitorConfigKey, lLayout);
end;

procedure TfrmMain.RestoreTreeWidth;
var
  lWidth: Integer;
begin
  if FRestoredTreeWidth < cMinTreeWidth96 then
    Exit;
  lWidth := MulDiv(FRestoredTreeWidth, CurrentPPI, 96);
  pnlLeft.Width := Min(lWidth, Max(ClientWidth - MulDiv(200, CurrentPPI, 96), MulDiv(cMinTreeWidth96, CurrentPPI, 96)));
end;

procedure TfrmMain.RebuildImages;
begin
  BuildNodeImages(ilNodes, CurrentPPI);
  // Opnieuw toewijzen zodat boom en tabs de hoogte aan de nieuwe icoongrootte aanpassen.
  tvServers.Images := nil;
  tvServers.Images := ilNodes;
  // Ruimere, modernere rijen (ook na een handle-recreate, bijv. thema- of DPI-wissel).
  TreeView_SetItemHeight(tvServers.Handle, MulDiv(26, CurrentPPI, 96));
  if FPanes <> nil then
  begin
    FPanes.SetImages(ilNodes);
    FPanes.Layout;
  end;
end;

{ Boom }

function TfrmMain.AddTreeNode(AParent: TTreeNode; ANode: TRdcNode): TTreeNode;
var
  lIndex: Integer;
begin
  Result := nil;
  // Met een zoekfilter alleen wat overeenkomt (plus de groepen erboven); bestanden blijven altijd staan.
  if (FFilter <> '') and not (ANode is TRdcFile) and not NodeMatchesFilter(ANode) then
    Exit;
  if ANode is TRdcFile then
    Result := tvServers.Items.AddChildObject(AParent, FileDisplayText(TRdcFile(ANode)), ANode)
  else
    Result := tvServers.Items.AddChildObject(AParent, ANode.Caption, ANode);
  FTreeNodes.AddOrSetValue(ANode, Result);
  Result.ImageIndex := NodeImageIndex(ANode);
  Result.SelectedIndex := Result.ImageIndex;
  if ANode is TRdcGroup then
  begin
    for lIndex := 0 to TRdcGroup(ANode).Count - 1 do
      AddTreeNode(Result, TRdcGroup(ANode)[lIndex]);
    // Uitklapstand uit het bestand (RDCMan: <expanded>); een bestand staat open tenzij de gebruiker het inklapte
    // (of bij starten); bij zoeken alles open.
    if (FFilter <> '') or ((ANode is TRdcFile) and not FCollapsedFiles.Contains(TRdcFile(ANode))) or (not (ANode is TRdcFile) and TRdcGroup(ANode).Expanded) then
      Result.Expand(False);
  end;
end;

procedure TfrmMain.BuildTree;
var
  lFile: TRdcFile;
begin
  tvServers.Items.BeginUpdate;
  try
    tvServers.Items.Clear;
    FTreeNodes.Clear;
    FFavoritesHeader := nil;
    FRecentHeader := nil;
    FConnectedHeader := nil;
    FShortcutData.Clear;
    for lFile in FFiles do
      AddTreeNode(nil, lFile);
  finally
    tvServers.Items.EndUpdate;
  end;
  RebuildShortcutNodes;
end;

function TfrmMain.CompareTreeNodes(ANode1, ANode2: TTreeNode): Integer;
const
  // Volgorde bovenin de boom: Verbonden, Recent, dan Favorieten (items only compare among siblings).
  cShortcutKindOrder: array[TRdcTreeShortcutKind] of Integer = (2, 1, 4, 3, 0, 5);
var
  lNode1: TRdcNode;
  lNode2: TRdcNode;
  lShortcut1: TRdcTreeShortcut;
  lShortcut2: TRdcTreeShortcut;
begin
  // Alleen de weergave wordt gesorteerd; de volgorde in het bestand blijft ongewijzigd (round-trip met RDCMan).
  // Recent en Favorieten bovenaan (Recent eerst, gebruikerswens); favorieten alfabetisch, recent nieuwste eerst.
  lShortcut1 := ShortcutOf(ANode1);
  lShortcut2 := ShortcutOf(ANode2);
  if (lShortcut1 <> nil) or (lShortcut2 <> nil) then
  begin
    if lShortcut1 = nil then
      Exit(1);
    if lShortcut2 = nil then
      Exit(-1);
    if lShortcut1.Kind <> lShortcut2.Kind then
      Exit(cShortcutKindOrder[lShortcut1.Kind] - cShortcutKindOrder[lShortcut2.Kind]);
    if lShortcut1.Kind = tskRecent then
      Exit(lShortcut1.Order - lShortcut2.Order);
    Exit(CompareText(ANode1.Text, ANode2.Text));
  end;
  lNode1 := TRdcNode(ANode1.Data);
  lNode2 := TRdcNode(ANode2.Data);
  if (lNode1 is TRdcFile) and (lNode2 is TRdcFile) then
    Exit(FFiles.IndexOf(TRdcFile(lNode1)) - FFiles.IndexOf(TRdcFile(lNode2))); // bestanden: volgorde van openen
  if (lNode1 is TRdcGroup) <> (lNode2 is TRdcGroup) then
  begin
    // Groepen vóór servers.
    if lNode1 is TRdcGroup then
      Exit(-1);
    Exit(1);
  end;
  Result := CompareText(lNode1.Caption, lNode2.Caption);
  if Result = 0 then
    Result := CompareStr(lNode1.Caption, lNode2.Caption);
end;

function TfrmMain.NodeMatchesFilter(ANode: TRdcNode): Boolean;
var
  lIndex: Integer;
begin
  // Server: weergavenaam of hostnaam bevat de zoektekst. Groep: naam bevat hem, of een node eronder.
  Result := ContainsText(ANode.Caption, FFilter) or ((ANode is TRdcServer) and ContainsText(ANode.Name, FFilter));
  if not Result and (ANode is TRdcGroup) then
    for lIndex := 0 to TRdcGroup(ANode).Count - 1 do
      if NodeMatchesFilter(TRdcGroup(ANode)[lIndex]) then
        Exit(True);
end;

procedure TfrmMain.ApplyTreeFilter;
var
  lSelected: TRdcNode;
begin
  lSelected := SelectedNode;
  FFilter := Trim(sbSearch.Text);
  BuildTree;
  SelectNode(lSelected);
  if tvServers.Selected = nil then
    SelectFirstFileTreeNode;
end;

procedure TfrmMain.SelectFirstFileTreeNode;
var
  lIndex: Integer;
begin
  // The first node of a file, not a shortcut header (Connected/Recent/Favorites may stay at the top while searching).
  for lIndex := 0 to tvServers.Items.Count - 1 do
    if TObject(tvServers.Items[lIndex].Data) is TRdcNode then
    begin
      tvServers.Items[lIndex].Selected := True;
      Exit;
    end;
  if tvServers.Items.Count > 0 then
    tvServers.Items[0].Selected := True;
end;

procedure TfrmMain.FocusSearch;
begin
  sbSearch.SetFocus;
  sbSearch.SelectAll;
end;

function TfrmMain.HandleSearchKey(AKey: Word): Boolean;
var
  lIndex: Integer;
begin
  // Esc: zoeken wissen; pijl omlaag/Enter: naar de eerste gevonden server in de boom; F1: handleiding.
  Result := True;
  case AKey of
    VK_F1:
      ShowOnlineManual;
    VK_ESCAPE:
      begin
        sbSearch.Text := '';
        tvServers.SetFocus;
      end;
    VK_DOWN, VK_RETURN:
      begin
        for lIndex := 0 to tvServers.Items.Count - 1 do
          if TObject(tvServers.Items[lIndex].Data) is TRdcServer then
          begin
            tvServers.Items[lIndex].Selected := True;
            Break;
          end;
        tvServers.SetFocus;
      end;
  else
    Result := False;
  end;
end;

{ Favorieten en Recent }

function TfrmMain.NodeOfTreeNode(ATreeNode: TTreeNode): TRdcNode;
begin
  if ATreeNode = nil then
    Result := nil
  else if TObject(ATreeNode.Data) is TRdcNode then
    Result := TRdcNode(ATreeNode.Data)
  else if TObject(ATreeNode.Data) is TRdcTreeShortcut then
    Result := TRdcTreeShortcut(ATreeNode.Data).Server // nil bij een kopje
  else
    Result := nil;
end;

procedure TfrmMain.TreeNodesRecreating(ASender: TObject);
begin
  if FTreeNodes = nil then
    Exit;
  // The VCL is about to free every TTreeNode (window recreate, e.g. WM_SYSCOLORCHANGE when the PC is taken over
  // through RDP): drop the references, otherwise state changes and ping results write into freed nodes.
  FTreeNodes.Clear;
  FFavoritesHeader := nil;
  FRecentHeader := nil;
  FConnectedHeader := nil;
  FHintTreeNode := nil;
end;

procedure TfrmMain.TreeNodesRecreated(ASender: TObject);
var
  lTreeNode: TTreeNode;
begin
  if FTreeNodes = nil then
    Exit;
  // New TTreeNode objects with the same Data: map the model nodes and section headers again.
  FTreeNodes.Clear;
  FFavoritesHeader := nil;
  FRecentHeader := nil;
  FConnectedHeader := nil;
  FHintTreeNode := nil;
  for lTreeNode in tvServers.Items do
    if TObject(lTreeNode.Data) is TRdcNode then
      FTreeNodes.AddOrSetValue(TRdcNode(lTreeNode.Data), lTreeNode)
    else if TObject(lTreeNode.Data) is TRdcTreeShortcut then
      case TRdcTreeShortcut(lTreeNode.Data).Kind of
        tskFavoritesHeader:
          FFavoritesHeader := lTreeNode;
        tskRecentHeader:
          FRecentHeader := lTreeNode;
        tskConnectedHeader:
          FConnectedHeader := lTreeNode;
      end;
  // A new window also forgets the row height (see RebuildImages).
  TreeView_SetItemHeight(tvServers.Handle, MulDiv(26, CurrentPPI, 96));
end;

function TfrmMain.ShortcutOf(ATreeNode: TTreeNode): TRdcTreeShortcut;
begin
  if (ATreeNode <> nil) and (TObject(ATreeNode.Data) is TRdcTreeShortcut) then
    Result := TRdcTreeShortcut(ATreeNode.Data)
  else
    Result := nil;
end;

function TfrmMain.SelectedShortcut: TRdcTreeShortcut;
begin
  Result := ShortcutOf(tvServers.Selected);
end;

function TfrmMain.NewShortcutData(AKind: TRdcTreeShortcutKind; AServer: TRdcServer; AOrder: Integer): TRdcTreeShortcut;
begin
  Result := TRdcTreeShortcut.Create;
  Result.Kind := AKind;
  Result.Server := AServer;
  Result.Order := AOrder;
  FShortcutData.Add(Result);
end;

function TfrmMain.ShortcutCaption(AServer: TRdcServer): string;
begin
  // Bij meerdere open bestanden het bestand erachter, anders is niet te zien waar een server bij hoort.
  if (FFiles.Count > 1) and (AServer.RdcFile <> nil) then
    Result := Format('%s  (%s)', [AServer.Caption, AServer.RdcFile.Caption])
  else
    Result := AServer.Caption;
end;

function TfrmMain.AddShortcutSection(AHeaderKind: TRdcTreeShortcutKind; const ACaption: string; AImageIndex: Integer; const AServers: TArray<TRdcServer>; AItemKind: TRdcTreeShortcutKind; ACollapsed: Boolean): TTreeNode;
var
  lIndex: Integer;
  lItem: TTreeNode;
begin
  Result := nil;
  if Length(AServers) = 0 then
    Exit;
  Result := tvServers.Items.AddObjectFirst(nil, ACaption, NewShortcutData(AHeaderKind, nil, 0));
  Result.ImageIndex := AImageIndex;
  Result.SelectedIndex := AImageIndex;
  for lIndex := 0 to High(AServers) do
  begin
    lItem := tvServers.Items.AddChildObject(Result, ShortcutCaption(AServers[lIndex]), NewShortcutData(AItemKind, AServers[lIndex], lIndex));
    lItem.ImageIndex := NodeImageIndex(AServers[lIndex]);
    lItem.SelectedIndex := lItem.ImageIndex;
  end;
  if not ACollapsed then
    Result.Expand(False);
end;

procedure TfrmMain.RebuildShortcutNodes;
begin
  if (FShortcuts = nil) or (FShortcutData = nil) then
    Exit;
  tvServers.Items.BeginUpdate;
  try
    if FFavoritesHeader <> nil then
      FFavoritesHeader.Delete;
    if FRecentHeader <> nil then
      FRecentHeader.Delete;
    if FConnectedHeader <> nil then
      FConnectedHeader.Delete;
    FFavoritesHeader := nil;
    FRecentHeader := nil;
    FConnectedHeader := nil;
    FShortcutData.Clear;
    FConnectedShown := SortedConnectedServers;
    // While searching the sections are shown in full, never filtered on the search text (option, on by default:
    // user request); with the option off they are hidden and only matches in the files count.
    if (FFilter = '') or FAppSettings.SearchShowsShortcuts then
    begin
      FFavoritesHeader := AddShortcutSection(tskFavoritesHeader, _('Favorieten'), ciFavorites, FShortcuts.FavoriteServers, tskFavorite, FFavoritesCollapsed);
      FRecentHeader := AddShortcutSection(tskRecentHeader, _('Recent'), ciRecent, FShortcuts.RecentServers, tskRecent, FRecentCollapsed);
      // User request: every server with an open session, gone again at disconnect.
      FConnectedHeader := AddShortcutSection(tskConnectedHeader, _('Verbonden'), ciServerOnline, FConnectedShown, tskConnected, FConnectedCollapsed);
    end;
  finally
    tvServers.Items.EndUpdate;
  end;
  SortTree;
end;

function TfrmMain.SortedConnectedServers: TArray<TRdcServer>;
begin
  Result := nil;
  if FSessions = nil then
    Exit;
  Result := FSessions.ConnectedServers;
  TArray.Sort<TRdcServer>(Result, TComparer<TRdcServer>.Construct(
    function(const ALeft, ARight: TRdcServer): Integer
    begin
      Result := CompareText(ALeft.Caption, ARight.Caption);
    end));
end;

procedure TfrmMain.UpdateConnectedSection;
var
  lCurrent: TArray<TRdcServer>;
  lIndex: Integer;
  lSame: Boolean;
begin
  // Rebuild the shortcut sections only when the set of connected servers changed (no flicker on other states).
  lCurrent := SortedConnectedServers;
  lSame := Length(lCurrent) = Length(FConnectedShown);
  if lSame then
    for lIndex := 0 to High(lCurrent) do
      lSame := lSame and (lCurrent[lIndex] = FConnectedShown[lIndex]);
  if not lSame then
    RebuildShortcutNodes;
end;

procedure TfrmMain.UpdateShortcutImages(ANode: TRdcNode);
var
  lHeader: TTreeNode;
  lItem: TTreeNode;
begin
  for lHeader in [FFavoritesHeader, FRecentHeader, FConnectedHeader] do
  begin
    if lHeader = nil then
      Continue;
    lItem := lHeader.getFirstChild;
    while lItem <> nil do
    begin
      if NodeOfTreeNode(lItem) = ANode then
      begin
        lItem.ImageIndex := NodeImageIndex(ANode);
        lItem.SelectedIndex := lItem.ImageIndex;
      end;
      lItem := lItem.getNextSibling;
    end;
  end;
end;

procedure TfrmMain.StoreShortcuts;
var
  lFavorites: TArray<TRdcStoredShortcut>;
  lRecent: TArray<TRdcStoredShortcut>;
begin
  if (FShortcuts = nil) or (FAppSettings = nil) then
    Exit;
  FShortcuts.SaveTo(lFavorites, lRecent);
  FAppSettings.Favorites := lFavorites;
  FAppSettings.RecentServers := lRecent;
  // Local logons (issue #66) are bound to file + path like the shortcuts: refreshed at the same moments.
  if FLocalLogons <> nil then
    FAppSettings.LocalLogons := FLocalLogons.SaveTo;
end;

procedure TfrmMain.ToggleFavoriteSelected;
var
  lServer: TRdcServer;
begin
  lServer := SelectedServer;
  if lServer = nil then
    Exit;
  if FShortcuts.IsFavorite(lServer) then
    FShortcuts.RemoveFavorite(lServer)
  else
    FShortcuts.AddFavorite(lServer);
  StoreShortcuts;
  FAppSettings.Save;
  RebuildShortcutNodes;
end;

procedure TfrmMain.RemoveSelectedShortcut;
var
  lShortcut: TRdcTreeShortcut;
begin
  lShortcut := SelectedShortcut;
  if lShortcut = nil then
    Exit;
  if lShortcut.Kind = tskFavorite then
    FShortcuts.RemoveFavorite(lShortcut.Server)
  else if lShortcut.Kind = tskRecent then
    FShortcuts.RemoveRecent(lShortcut.Server);
  StoreShortcuts;
  FAppSettings.Save;
  RebuildShortcutNodes;
end;

procedure TfrmMain.RefreshAfterRename;
begin
  SortTree;
  RebuildShortcutNodes;
end;

procedure TfrmMain.ShowOptions;
var
  lOldLanguage: TUiLanguage;
  lOldTheme: TUiTheme;
  lOptions: TRdcOptions;
begin
  lOptions.Language := UiLanguageFromName(FAppSettings.Language);
  lOptions.RecentServerCount := FAppSettings.RecentServerCount;
  lOptions.Theme := UiThemeFromName(FAppSettings.Theme);
  lOptions.AutoSave := FAppSettings.AutoSave;
  lOptions.RememberPasswords := FAppSettings.RememberPasswords;
  lOptions.AutoLockMinutes := FAppSettings.AutoLockMinutes;
  lOptions.PingIntervalSec := FAppSettings.PingIntervalSec;
  lOptions.CheckForUpdates := FAppSettings.CheckForUpdates;
  lOptions.SearchShowsShortcuts := FAppSettings.SearchShowsShortcuts;
  lOptions.TerminalCopyOnSelect := FAppSettings.TerminalCopyOnSelect;
  lOldTheme := lOptions.Theme;
  lOldLanguage := lOptions.Language;
  if not TfrmOptions.Execute(lOptions, FAppSettings.RememberPasswords and FVault.IsInitialized,
    procedure
    begin
      ChangeMasterPassword;
    end) then
    Exit;
  FAppSettings.Language := cUiLanguageNames[lOptions.Language];
  FAppSettings.RecentServerCount := lOptions.RecentServerCount;
  FAppSettings.AutoSave := lOptions.AutoSave;
  FAppSettings.AutoLockMinutes := lOptions.AutoLockMinutes;
  FAppSettings.PingIntervalSec := lOptions.PingIntervalSec;
  FAppSettings.CheckForUpdates := lOptions.CheckForUpdates;
  FAppSettings.SearchShowsShortcuts := lOptions.SearchShowsShortcuts;
  FAppSettings.TerminalCopyOnSelect := lOptions.TerminalCopyOnSelect;
  TRdcTerminalSession.SetCopyOnSelect(lOptions.TerminalCopyOnSelect);
  FPinger.SetInterval(lOptions.PingIntervalSec * 1000);
  lOptions.RememberPasswords := ApplyRememberPasswordsOption(lOptions.RememberPasswords);
  FAppSettings.RememberPasswords := lOptions.RememberPasswords;
  FShortcuts.MaxRecent := lOptions.RecentServerCount;
  // Net aangezet: wat nu al gewijzigd is meteen opslaan.
  if lOptions.AutoSave then
    ScheduleAutoSave;
  StoreShortcuts;
  FAppSettings.Save;
  RebuildShortcutNodes;
  if lOptions.Theme <> lOldTheme then
    SetTheme(lOptions.Theme);
  if lOptions.Language <> lOldLanguage then
    AnnounceLanguageChange(lOptions.Language);
end;

procedure TfrmMain.AnnounceLanguageChange(ALanguage: TUiLanguage);
begin
  // The language is applied at startup only (forms translate while loading), like a theme with open sessions.
  if ResolveLanguageCode(ALanguage) <> UiLanguageCode then
    MessageDlg(_('De nieuwe taal wordt gebruikt vanaf de volgende start van RDCManagerX.'), mtInformation, [mbOK], 0);
end;

function TfrmMain.ApplyRememberPasswordsOption(AWanted: Boolean): Boolean;
begin
  // Uitzetten: kluis wissen na bevestiging (annuleren laat de optie aan).
  if FAppSettings.RememberPasswords and not AWanted then
    Exit(not ConfirmForgetAllPasswords);
  // Aanzetten zonder kluis: eerst een hoofdwachtwoord instellen; annuleren laat de optie uit.
  if AWanted and (FVault.State = rvsUnknown) then
  begin
    ReportVaultUnreadable;
    Exit(FAppSettings.RememberPasswords);
  end;
  if AWanted and not FVault.IsInitialized then
  begin
    Result := CreateVault;
    UpdateVaultStatus;
    Exit;
  end;
  Result := AWanted;
end;

procedure TfrmMain.SortTree;
begin
  tvServers.AlphaSort(True);
end;

procedure TfrmMain.SetGroupExpanded(ATreeNode: TTreeNode; AExpanded: Boolean);
begin
  // Uitklapstand bijhouden (RDCMan bewaart die ook), zonder het bestand als gewijzigd te markeren.
  // The shortcut headers are the user's choice, also while searching (they are not expanded by the filter).
  if ShortcutOf(ATreeNode) <> nil then
  begin
    // Kopjes Favorieten/Recent: alleen in het geheugen onthouden (zolang het programma draait).
    if ShortcutOf(ATreeNode).Kind = tskFavoritesHeader then
      FFavoritesCollapsed := not AExpanded
    else if ShortcutOf(ATreeNode).Kind = tskRecentHeader then
      FRecentCollapsed := not AExpanded
    else if ShortcutOf(ATreeNode).Kind = tskConnectedHeader then
      FConnectedCollapsed := not AExpanded;
    Exit;
  end;
  // Not while searching: then every group is open without the user choosing that.
  if FFilter <> '' then
    Exit;
  if TObject(ATreeNode.Data) is TRdcFile then
  begin
    // Hoofdknoop van een bestand: alleen in het geheugen (komt niet in het bestand).
    if AExpanded then
      FCollapsedFiles.Remove(TRdcFile(ATreeNode.Data))
    else if not FCollapsedFiles.Contains(TRdcFile(ATreeNode.Data)) then
      FCollapsedFiles.Add(TRdcFile(ATreeNode.Data));
  end
  else if TObject(ATreeNode.Data) is TRdcGroup then
    TRdcGroup(ATreeNode.Data).Expanded := AExpanded;
end;

function TfrmMain.HandleTreeKey(AKey: Word; AShift: TShiftState): Boolean;
begin
  Result := False;
  if tvServers.IsEditing then
    Exit;
  Result := True;
  if (AKey = VK_RETURN) and (AShift = [ssAlt]) then
    actProperties.Execute
  else if (AKey = VK_RETURN) and (AShift = []) then
    ConnectSelectedServer
  else if (AKey = VK_DELETE) and (AShift = []) then
    actDelete.Execute
  else if (AKey = VK_F2) and (AShift = []) then
    actRename.Execute
  else if (AKey = Ord('N')) and (AShift = [ssCtrl]) then
    actNewServer.Execute
  else if (AKey = Ord('G')) and (AShift = [ssCtrl]) then
    actNewGroup.Execute
  else if (AKey = Ord('D')) and (AShift = [ssCtrl]) then
    actDisconnect.Execute
  else if (AKey = Ord('D')) and (AShift = [ssCtrl, ssShift]) then
    actDuplicateServer.Execute
  else if (AKey = Ord('S')) and (AShift = [ssCtrl]) then
    actSave.Execute
  else if (AKey = Ord('O')) and (AShift = [ssCtrl]) then
    actOpen.Execute
  else if (AKey = VK_F1) and (AShift = []) then
  begin
    ShowOnlineManual;
    Result := True;
  end
  else if (AKey = Ord('F')) and (AShift = [ssCtrl]) then
    FocusSearch
  else
    Result := False;
end;

procedure TfrmMain.RemoveTreeMapping(ANode: TRdcNode);
var
  lIndex: Integer;
begin
  FTreeNodes.Remove(ANode);
  if ANode is TRdcGroup then
    for lIndex := 0 to TRdcGroup(ANode).Count - 1 do
      RemoveTreeMapping(TRdcGroup(ANode)[lIndex]);
end;

function TfrmMain.NodeImageIndex(ANode: TRdcNode): Integer;
var
  lServer: TRdcServer;
begin
  if not (ANode is TRdcServer) then
    Exit(ciGroup);
  lServer := TRdcServer(ANode);
  case FSessions.StateOf(lServer) of
    rssConnecting, rssConnected, rssDisconnecting:
      Result := ciServerConnecting;
    rssLoggedIn:
      Result := ciServerConnected;
  else
    if FSessions.HasError(lServer) then
      Result := ciServerError
    else
      case PingStateOf(lServer) of
        psOnline:
          Result := ciServerOnline;
        psOffline:
          Result := ciServerOffline;
        psWrongHost:
          Result := ciServerWrongHost;
      else
        Result := ciServer; // geen ping, of nog geen resultaat
      end;
  end;
end;

procedure TfrmMain.UpdateNodeImage(ANode: TRdcNode);
var
  lTreeNode: TTreeNode;
begin
  if FTreeNodes.TryGetValue(ANode, lTreeNode) then
  begin
    lTreeNode.ImageIndex := NodeImageIndex(ANode);
    lTreeNode.SelectedIndex := lTreeNode.ImageIndex;
  end;
  UpdateShortcutImages(ANode);
end;

procedure TfrmMain.UpdateNodeCaption(ANode: TRdcNode);
begin
  if ANode is TRdcFile then
    UpdateFileNodeText(TRdcFile(ANode))
  else if FTreeNodes.ContainsKey(ANode) then
    FTreeNodes[ANode].Text := ANode.Caption;
  if ANode is TRdcServer then
  begin
    FPanes.UpdateCaption(TRdcServer(ANode));
    if SessionWindowOf(TRdcServer(ANode)) <> nil then
      SessionWindowOf(TRdcServer(ANode)).UpdateCaption;
  end;
  RebuildShortcutNodes;
end;

function TfrmMain.SelectedNode: TRdcNode;
begin
  // Een favoriet of recente server staat voor de echte server (verbinden, eigenschappen, WOL werken gewoon).
  Result := NodeOfTreeNode(tvServers.Selected);
end;

function TfrmMain.SelectedServer: TRdcServer;
var
  lNode: TRdcNode;
begin
  lNode := SelectedNode;
  if lNode is TRdcServer then
    Result := TRdcServer(lNode)
  else
    Result := nil;
end;

procedure TfrmMain.SelectNode(ANode: TRdcNode);
var
  lTreeNode: TTreeNode;
begin
  if (ANode <> nil) and FTreeNodes.TryGetValue(ANode, lTreeNode) then
  begin
    lTreeNode.MakeVisible;
    lTreeNode.Selected := True;
  end;
end;

function TfrmMain.TargetGroup: TRdcGroup;
var
  lNode: TRdcNode;
begin
  lNode := SelectedNode;
  if lNode is TRdcGroup then
    Result := TRdcGroup(lNode)
  else if lNode <> nil then
    Result := lNode.Parent
  else if FFiles.Count > 0 then
    Result := FFiles[0]
  else
    Result := nil;
end;

{ Boom: bewerken }

procedure TfrmMain.AddNodeToTree(AGroup: TRdcGroup; ANode: TRdcNode);
begin
  AGroup.Add(ANode);
  AddTreeNode(FTreeNodes[AGroup], ANode);
  FTreeNodes[AGroup].Expand(False);
  MarkModified(ANode);
  SortTree;
  SelectNode(ANode);
end;

procedure TfrmMain.AddNewServer;
var
  lGroup: TRdcGroup;
  lServer: TRdcServer;
begin
  lGroup := TargetGroup;
  if lGroup = nil then
    Exit;
  lServer := TRdcServer.Create('');
  if TfrmProperties.Execute(lServer, lGroup) then
  begin
    ApproveEditedStartCommand(lServer, '');
    AddNodeToTree(lGroup, lServer);
  end
  else
    lServer.Free;
end;

procedure TfrmMain.DuplicateSelectedServer;
var
  lCopy: TRdcServer;
  lGroup: TRdcGroup;
  lKeyBefore: string;
  lServer: TRdcServer;
begin
  // A copy with all settings, opened in the properties dialog to change the host name (user request): OK adds it to
  // the same group, Cancel leaves nothing behind. Favorites and recent entries are not copied (client settings).
  lServer := SelectedServer;
  if (lServer = nil) or (lServer.Parent = nil) then
    Exit;
  lGroup := lServer.Parent;
  lCopy := lServer.Duplicate;
  // A start command copied from someone else's file stays unapproved unless it is changed in the dialog.
  lKeyBefore := StartCommandKeyOf(lServer);
  if TfrmProperties.Execute(lCopy, lGroup) then
  begin
    ApproveEditedStartCommand(lCopy, lKeyBefore);
    AddNodeToTree(lGroup, lCopy);
  end
  else
    lCopy.Free;
end;

procedure TfrmMain.ImportPuttySessions;
const
  cPuttyGroup = 'PuTTY';
var
  lAdded: Integer;
  lExisting: Integer;
  lGroup: TRdcGroup;
  lIndex: Integer;
  lNotes: string;
  lPutty: TRdcGroup;
  lSelected: TArray<TRdcPuttySession>;
  lSession: TRdcPuttySession;
  lSessions: TArray<TRdcPuttySession>;
begin
  lGroup := TargetGroup;
  if lGroup = nil then
    Exit;
  lSessions := RdcReadPuttySessions;
  if Length(lSessions) = 0 then
  begin
    MessageDlg(_('Er zijn geen opgeslagen PuTTY-sessies gevonden (voor deze Windows-gebruiker).'), mtInformation, [mbOK], 0);
    Exit;
  end;
  if not RdcSelectPuttySessions(lSessions, lSelected) or (Length(lSelected) = 0) then
    Exit;
  // One subgroup PuTTY in the target group; an earlier import is reused, so importing again adds only new sessions.
  lPutty := nil;
  for lIndex := 0 to lGroup.Count - 1 do
    if (lGroup[lIndex] is TRdcGroup) and SameText(lGroup[lIndex].Name, cPuttyGroup) then
    begin
      lPutty := TRdcGroup(lGroup[lIndex]);
      Break;
    end;
  if lPutty = nil then
  begin
    lPutty := TRdcGroup.Create(cPuttyGroup);
    AddNodeToTree(lGroup, lPutty);
  end;
  lAdded := 0;
  lExisting := 0;
  lNotes := '';
  for lSession in lSelected do
    if RdcPuttyAlreadyIn(lPutty, lSession) then
      Inc(lExisting)
    else
    begin
      AddNodeToTree(lPutty, RdcPuttyCreateServer(lSession));
      Inc(lAdded);
      if lSession.Notes <> '' then
        lNotes := lNotes + sLineBreak + Format(_('%s: %s'), [lSession.Name, lSession.Notes]);
    end;
  TRdcLog.Write(Format('PuTTY import: %d added, %d already present', [lAdded, lExisting]));
  if lNotes <> '' then
    lNotes := sLineBreak + sLineBreak + _('Let op:') + lNotes;
  MessageDlg(Format(_('%d sessie(s) toegevoegd aan de groep %s, %d stond(en) er al.'), [lAdded, cPuttyGroup, lExisting]) + lNotes, mtInformation, [mbOK], 0);
end;

procedure TfrmMain.AddNewGroup;
var
  lGroup: TRdcGroup;
  lNewGroup: TRdcGroup;
begin
  lGroup := TargetGroup;
  if lGroup = nil then
    Exit;
  lNewGroup := TRdcGroup.Create(_('Nieuwe groep'));
  if TfrmProperties.Execute(lNewGroup, lGroup) then
    AddNodeToTree(lGroup, lNewGroup)
  else
    lNewGroup.Free;
end;

procedure TfrmMain.StartRenameSelected;
begin
  if tvServers.Selected = nil then
    Exit;
  FRenaming := True;
  tvServers.SetFocus;
  tvServers.Selected.EditText;
end;

function TfrmMain.ApplyRename(ATreeNode: TTreeNode; const AText: string): string;
var
  lNode: TRdcNode;
begin
  FRenaming := False;
  Result := Trim(AText);
  if Result = '' then
    Exit(ATreeNode.Text);
  lNode := TRdcNode(ATreeNode.Data);
  if lNode is TRdcServer then
  begin
    // Server: de weergavenaam wijzigt, de hostnaam (Name) niet.
    TRdcServer(lNode).DisplayName := Result;
    FPanes.UpdateCaption(TRdcServer(lNode));
  end
  else
    lNode.Name := Result;
  MarkModified(lNode);
  if lNode is TRdcFile then
    Result := FileDisplayText(TRdcFile(lNode));
  // De nieuwe tekst staat pas na het Edited-event in de boom; daarna opnieuw sorteren (en favorieten/recent bijwerken).
  TThread.ForceQueue(nil, RefreshAfterRename);
end;

procedure TfrmMain.DeleteSelectedNode;
var
  lMessage: string;
  lNode: TRdcNode;
  lServer: TRdcNode;
  lServers: TList<TRdcNode>;
  lTreeNode: TTreeNode;
begin
  // Favoriet/recent item: alleen uit die lijst halen, nooit de server zelf verwijderen.
  if (SelectedShortcut <> nil) and (SelectedShortcut.Kind in [tskFavorite, tskRecent]) then
  begin
    RemoveSelectedShortcut;
    Exit;
  end;
  lNode := SelectedNode;
  if (lNode = nil) or (lNode is TRdcFile) then
    Exit;
  lServers := TList<TRdcNode>.Create;
  try
    if lNode is TRdcGroup then
    begin
      TRdcGroup(lNode).CollectServers(lServers);
      lMessage := Format(_('Groep "%s" met %d server(s) verwijderen?'), [lNode.Caption, lServers.Count]);
    end
    else
    begin
      lServers.Add(lNode);
      lMessage := Format(_('Server "%s" verwijderen?'), [lNode.Caption]);
    end;
    if MessageDlg(lMessage, mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
    for lServer in lServers do
      CloseServerTab(TRdcServer(lServer));
  finally
    lServers.Free;
  end;
  FShortcuts.NodeRemoved(lNode);
  FLocalLogons.NodeRemoved(lNode);
  lTreeNode := FTreeNodes[lNode];
  RemoveTreeMapping(lNode);
  lTreeNode.Delete;
  MarkModified(lNode.Parent);
  lNode.Parent.Delete(lNode);
  StoreShortcuts;
  RebuildShortcutNodes;
end;

procedure TfrmMain.EditProfilesOfSelectedFile;
var
  lFile: TRdcFile;
begin
  lFile := SelectedFile;
  if (lFile <> nil) and TfrmProfiles.Execute(lFile) then
    MarkModified(lFile);
end;

function TfrmMain.IdInOtherFile(AFile: TRdcFile; const AId: string): Boolean;
var
  lFile: TRdcFile;
begin
  // Zelfde netwerk/gateway (id) in een ander open bestand (bijv. een kopie): dan de geheimen laten staan.
  for lFile in FFiles do
    if (lFile <> AFile) and ((lFile.FindTailnet(AId) <> nil) or (lFile.FindGateway(AId) <> nil) or (lFile.FindWireGuard(AId) <> nil) or (lFile.FindSshJump(AId) <> nil)) then
      Exit(True);
  Result := False;
end;

procedure TfrmMain.EditTailnetsOfSelectedFile;
var
  lFile: TRdcFile;
begin
  lFile := SelectedFile;
  if lFile = nil then
    Exit;
  if TfrmTailnets.Execute(lFile, Self, FTailnetManager, FAppSettings,
    function(AId: string): Boolean
    begin
      Result := IdInOtherFile(lFile, AId);
    end) then
    MarkModified(lFile);
  UpdateVaultStatus;
end;

procedure TfrmMain.EditGatewaysOfSelectedFile;
var
  lFile: TRdcFile;
begin
  lFile := SelectedFile;
  if lFile = nil then
    Exit;
  if TfrmGateways.Execute(lFile, Self,
    function(AId: string): Boolean
    begin
      Result := IdInOtherFile(lFile, AId);
    end) then
    MarkModified(lFile);
  UpdateVaultStatus;
end;

procedure TfrmMain.EditWireGuardsOfSelectedFile;
var
  lFile: TRdcFile;
begin
  lFile := SelectedFile;
  if lFile = nil then
    Exit;
  if TfrmWireGuards.Execute(lFile, Self,
    function(AId: string): Boolean
    begin
      Result := IdInOtherFile(lFile, AId);
    end) then
    MarkModified(lFile);
  UpdateVaultStatus;
end;

procedure TfrmMain.EditSshJumpsOfSelectedFile;
var
  lFile: TRdcFile;
begin
  lFile := SelectedFile;
  if lFile = nil then
    Exit;
  if TfrmSshJumps.Execute(lFile, Self,
    function(AId: string): Boolean
    begin
      Result := IdInOtherFile(lFile, AId);
    end) then
    MarkModified(lFile);
  UpdateVaultStatus;
end;

function TfrmMain.LocalProfileFind(const AName: string; out ALogon: string): Boolean;
var
  lIndex: Integer;
begin
  lIndex := FAppSettings.LocalProfiles.IndexOfName(AName);
  Result := lIndex >= 0;
  if Result then
    ALogon := FAppSettings.LocalProfiles.ValueFromIndex[lIndex]
  else
    ALogon := '';
end;

procedure TfrmMain.LocalProfileStore(const AName, ALogon: string);
var
  lIndex: Integer;
begin
  if (Trim(AName) = '') or (Pos('=', AName) > 0) then
    Exit;
  lIndex := FAppSettings.LocalProfiles.IndexOfName(AName);
  if Trim(ALogon) = '' then
  begin
    if lIndex >= 0 then
      FAppSettings.LocalProfiles.Delete(lIndex);
  end
  else if lIndex >= 0 then
    FAppSettings.LocalProfiles.ValueFromIndex[lIndex] := Trim(ALogon)
  else
    FAppSettings.LocalProfiles.Add(Trim(AName) + '=' + Trim(ALogon));
  FAppSettings.Save;
  TRdcLog.Write(Format('Lokaal profiel %s opgeslagen', [AName]));
end;

function TfrmMain.LocalProfileNames: TArray<string>;
var
  lIndex: Integer;
begin
  Result := [];
  for lIndex := 0 to FAppSettings.LocalProfiles.Count - 1 do
    Result := Result + [FAppSettings.LocalProfiles.Names[lIndex]];
end;

function TfrmMain.CanStoreSecrets: Boolean;
begin
  Result := FAppSettings.RememberPasswords and FVault.IsInitialized;
end;

function TfrmMain.HasSecret(const ATarget: string): Boolean;
begin
  Result := FVault.HasPassword(ATarget);
end;

function TfrmMain.LoadSecret(const ATarget, AReason: string; out ASecret: string): Boolean;
begin
  ASecret := '';
  Result := FVault.HasPassword(ATarget) and EnsureVaultUnlocked(AReason) and FVault.TryLoad(ATarget, ASecret);
end;

function TfrmMain.SaveSecret(const ATarget, AAccount, ASecret, AReason: string): Boolean;
begin
  if not CanStoreSecrets or not EnsureVaultUnlocked(AReason) then
    Exit(False);
  Result := FVault.Save(ATarget, AAccount, ASecret);
  if Result then
    TRdcLog.Write('Geheim opgeslagen in de kluis: ' + ATarget)
  else
    ReportVaultSaveFailed(AAccount);
end;

procedure TfrmMain.DeleteSecret(const ATarget: string);
begin
  if FVault.HasPassword(ATarget) then
  begin
    FVault.Delete(ATarget);
    TRdcLog.Write('Geheim verwijderd uit de kluis: ' + ATarget);
  end;
end;

procedure TfrmMain.DeleteSecretsWithPrefix(const APrefix: string);
begin
  FVault.DeleteByPrefix(APrefix);
  TRdcLog.Write('Geheimen verwijderd uit de kluis: ' + APrefix + '*');
end;

procedure TfrmMain.WakeSelectedServer;
var
  lServer: TRdcServer;
begin
  lServer := SelectedServer;
  if (lServer = nil) or lServer.Settings.Host.Inherit then
    Exit;
  try
    TRdcWakeOnLan.Send(lServer.Settings.Host.MacAddress, lServer.Settings.Host.WolBroadcast, lServer.Settings.Host.WolPort);
    sbStatus.Panels[0].Text := Format(_('Wake-on-LAN verstuurd naar %s (%s via %s)'), [lServer.Caption, lServer.Settings.Host.MacAddress, lServer.Settings.Host.WolBroadcast]);
  except
    on E: Exception do
      MessageDlg(Format(_('Wake-on-LAN naar %s mislukt: %s'), [lServer.Caption, E.Message]), mtError, [mbOK], 0);
  end;
end;

procedure TfrmMain.OpenSelectedInWindowsTerminal;
var
  lError: string;
  lServer: TRdcServer;
begin
  lServer := SelectedServer;
  if (lServer = nil) or not lServer.Settings.Protocol.IsTerminal then
    Exit;
  if FSessions.OpenInWindowsTerminal(lServer, lError) then
    sbStatus.Panels[0].Text := Format(_('%s geopend in Windows Terminal'), [lServer.Caption])
  else if lError <> '' then
    MessageDlg(Format(_('%s openen in Windows Terminal is mislukt: %s'), [lServer.Caption, lError]), mtError, [mbOK], 0);
end;

procedure TfrmMain.ApplyScaleToOpenSessions(ANode: TRdcNode);
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  // De schaal kan zonder opnieuw verbinden worden aangepast: geldt meteen voor open sessies onder deze node.
  lNodes := TList<TRdcNode>.Create;
  try
    if ANode is TRdcGroup then
      TRdcGroup(ANode).CollectServers(lNodes)
    else
      lNodes.Add(ANode);
    for lNode in lNodes do
      if (lNode is TRdcServer) and (FSessions.DesktopScaleOf(TRdcServer(lNode)) >= 0) and (FSessions.DesktopScaleOf(TRdcServer(lNode)) <> lNode.EffectiveExtras.DesktopScale) then
        FSessions.SetDesktopScale(TRdcServer(lNode), Cardinal(lNode.EffectiveExtras.DesktopScale));
  finally
    lNodes.Free;
  end;
  UpdateStatusBar;
end;

procedure TfrmMain.EditSelectedProperties;
var
  lKeyBefore: string;
  lNode: TRdcNode;
begin
  lNode := SelectedNode;
  if lNode = nil then
    Exit;
  lKeyBefore := StartCommandKeyOf(lNode);
  if not TfrmProperties.Execute(lNode, lNode.Parent) then
    Exit;
  ApproveEditedStartCommand(lNode, lKeyBefore);
  MarkModified(lNode);
  UpdateNodeCaption(lNode);
  SortTree;
  ApplyScaleToOpenSessions(lNode);
end;

{ Boom: slepen }

procedure TfrmMain.SelectNodeForContextMenu(const AMousePos: TPoint);
var
  lHit: TTreeNode;
begin
  // Echt selecteren: met RightClickSelect markeert de VCL de node maar tijdelijk en voert het menu de actie
  // daarna uit op de vorige selectie (bijv. nieuwe server in de verkeerde groep, of de verkeerde node verwijderen).
  // MousePos (-1,-1) = contextmenu via het toetsenbord: dan geldt de huidige selectie.
  if (AMousePos.X = -1) and (AMousePos.Y = -1) then
    Exit;
  lHit := tvServers.GetNodeAt(AMousePos.X, AMousePos.Y);
  if lHit <> nil then
    tvServers.Selected := lHit;
end;

procedure TfrmMain.StartTreeDrag(AButton: TMouseButton; AShift: TShiftState; X, Y: Integer);
var
  lHit: TTreeNode;
begin
  // Handmatig slepen met drempel, zodat gewone klikken en dubbelklikken niet als slepen beginnen.
  if (AButton <> mbLeft) or (ssDouble in AShift) then
    Exit;
  lHit := tvServers.GetNodeAt(X, Y);
  // Bestanden en de items onder Favorieten/Recent worden niet gesleept.
  if (lHit <> nil) and (TObject(lHit.Data) is TRdcNode) and not (TObject(lHit.Data) is TRdcFile) then
    tvServers.BeginDrag(False, Mouse.DragThreshold);
end;

function TfrmMain.DropTarget(ADragged: TRdcNode; X, Y: Integer; out ATargetGroup: TRdcGroup; out ABefore: TRdcNode): Boolean;
var
  lHit: TTreeNode;
  lHitNode: TRdcNode;
begin
  Result := False;
  ATargetGroup := nil;
  ABefore := nil;
  lHit := tvServers.GetNodeAt(X, Y);
  if (lHit = nil) or (ADragged = nil) or (ADragged is TRdcFile) or not (TObject(lHit.Data) is TRdcNode) then
    Exit;
  lHitNode := TRdcNode(lHit.Data);
  if lHitNode = ADragged then
    Exit;
  if lHitNode is TRdcGroup then
    ATargetGroup := TRdcGroup(lHitNode)
  else
  begin
    // Neerzetten op een server: in dezelfde groep (in het bestand vóór die server).
    ATargetGroup := lHitNode.Parent;
    ABefore := lHitNode;
  end;
  if ATargetGroup = nil then
    Exit;
  if (ADragged is TRdcGroup) and ((ATargetGroup = ADragged) or ATargetGroup.IsDescendantOf(TRdcGroup(ADragged))) then
    Exit;
  Result := True;
end;

function TfrmMain.CanDropAt(ASource: TObject; X, Y: Integer): Boolean;
var
  lBefore: TRdcNode;
  lGroup: TRdcGroup;
begin
  Result := (ASource = tvServers) and DropTarget(SelectedNode, X, Y, lGroup, lBefore);
end;

procedure TfrmMain.DropSelectedNodeAt(X, Y: Integer);
var
  lBefore: TRdcNode;
  lDragged: TRdcNode;
  lDraggedTree: TTreeNode;
  lGroup: TRdcGroup;
  lIndex: Integer;
  lTargetTree: TTreeNode;
begin
  lDragged := SelectedNode;
  if not DropTarget(lDragged, X, Y, lGroup, lBefore) then
    Exit;
  lDraggedTree := FTreeNodes[lDragged];
  MarkModified(lDragged); // bronbestand

  if lBefore <> nil then
  begin
    // The index once the node has left its old place: one less when it came before the target in the same group.
    lIndex := lGroup.IndexOf(lBefore);
    if (lDragged.Parent = lGroup) and (lGroup.IndexOf(lDragged) < lIndex) then
      Dec(lIndex);
    lGroup.MoveHere(lDragged, lIndex);
    lTargetTree := FTreeNodes[lBefore];
    lDraggedTree.MoveTo(lTargetTree, naInsert);
  end
  else
  begin
    lGroup.MoveHere(lDragged);
    lTargetTree := FTreeNodes[lGroup];
    lDraggedTree.MoveTo(lTargetTree, naAddChild);
    lTargetTree.Expand(False);
  end;
  MarkModified(lDragged); // doelbestand
  SortTree;
  RebuildShortcutNodes;
  lDraggedTree.Selected := True;
end;

{ Bestanden }

function TfrmMain.FileDisplayText(AFile: TRdcFile): string;
begin
  Result := AFile.Caption;
  if AFile.Modified then
    Result := Result + ' *';
end;

procedure TfrmMain.UpdateFileNodeText(AFile: TRdcFile);
var
  lTreeNode: TTreeNode;
begin
  if FTreeNodes.TryGetValue(AFile, lTreeNode) then
    lTreeNode.Text := FileDisplayText(AFile);
end;

procedure TfrmMain.MarkModified(ANode: TRdcNode);
var
  lFile: TRdcFile;
begin
  if ANode = nil then
    Exit;
  lFile := ANode.RdcFile;
  if lFile = nil then
    Exit;
  lFile.Modified := True;
  UpdateFileNodeText(lFile);
  ScheduleAutoSave;
  UpdatePingTargets; // instelling, hostnaam of route kan gewijzigd zijn
end;

procedure TfrmMain.AutoSaveTimerFired(Sender: TObject);
begin
  AutoSaveModifiedFiles;
end;

procedure TfrmMain.ScheduleAutoSave;
begin
  // Na een korte rustpauze opslaan, zodat een reeks wijzigingen (slepen, hernoemen) één keer wordt weggeschreven.
  if not FAppSettings.AutoSave then
    Exit;
  FAutoSaveTimer.Enabled := False;
  FAutoSaveTimer.Enabled := True;
end;

function TfrmMain.DialogOpen: Boolean;
begin
  // ModalLevel covers forms and MessageDlg; a task dialog or a file dialog only disables this window.
  Result := (Application.ModalLevel > 0) or (HandleAllocated and not IsWindowEnabled(Handle));
end;

procedure TfrmMain.RunWithoutDialog(const AProc: TProc);
begin
  // A dialog works on servers and files of the model (e.g. Properties): nothing may free those behind it.
  if not DialogOpen and (FDeferred.Count = 0) then
  begin
    AProc();
    Exit;
  end;
  FDeferred.Add(AProc);
  FDeferredTimer.Enabled := True;
end;

procedure TfrmMain.DeferredTimerFired(Sender: TObject);
begin
  RunDeferred;
end;

procedure TfrmMain.RunDeferred;
var
  lProc: TProc;
begin
  // One per tick: the work itself may show a dialog, and then the rest waits for that one.
  if FClosing or DialogOpen then
    Exit;
  if FDeferred.Count > 0 then
  begin
    lProc := FDeferred[0];
    FDeferred.Delete(0);
    lProc();
  end;
  if (FDeferred <> nil) and (FDeferred.Count = 0) then
    FDeferredTimer.Enabled := False;
end;

procedure TfrmMain.AutoSaveModifiedFiles;
var
  lFile: TRdcFile;
begin
  FAutoSaveTimer.Enabled := False;
  // Niet tijdens het hernoemen in de boom (de wijziging is dan nog niet compleet); straks opnieuw. Nor behind an open
  // dialog: an external change can lead to Reload, which frees the server the dialog is editing.
  if tvServers.IsEditing or DialogOpen then
  begin
    ScheduleAutoSave;
    Exit;
  end;
  // Alleen bestanden met een naam: een nieuw bestand krijgt pas bij "Opslaan als" (of bij sluiten) een naam.
  // Reloading one file can close another one (an untouched new file), so check that it is still there.
  for lFile in FFiles.ToArray do
    if FFiles.Contains(lFile) and lFile.Modified and (lFile.FileName <> '') then
      SaveFile(lFile, False);
end;

function TfrmMain.SelectedFile: TRdcFile;
begin
  if SelectedNode <> nil then
    Result := SelectedNode.RdcFile
  else if FFiles.Count = 1 then
    Result := FFiles[0]
  else
    Result := nil;
end;

procedure TfrmMain.AddFile(AFile: TRdcFile);
begin
  FFiles.Add(AFile);
  FShortcuts.FileOpened(AFile);
  FLocalLogons.FileOpened(AFile);
  AddTreeNode(nil, AFile);
  RebuildShortcutNodes;
  SelectNode(AFile);
  UpdatePingTargets;
end;

procedure TfrmMain.NewFile;
begin
  AddFile(TRdcFile.Create(_('Nieuw bestand')));
end;

procedure TfrmMain.CloseUntouchedNewFiles;
var
  lIndex: Integer;
begin
  // Een leeg, nooit gewijzigd en nooit opgeslagen "Nieuw bestand" heeft geen waarde meer zodra er een echt bestand opengaat.
  for lIndex := FFiles.Count - 1 downto 0 do
    if (FFiles[lIndex].FileName = '') and not FFiles[lIndex].Modified and (FFiles[lIndex].Count = 0) and (FFiles[lIndex].Profiles.Count = 0) then
      CloseFile(FFiles[lIndex], False);
end;

function TfrmMain.OpenFile(const AFileName: string; AQuiet: Boolean): TRdcFile;
var
  lFile: TRdcFile;
begin
  Result := nil;
  for lFile in FFiles do
    if SameFileName(lFile.FileName, AFileName) then
    begin
      SelectNode(lFile);
      Exit(lFile);
    end;
  if not FileExists(AFileName) then
  begin
    if not AQuiet then
      MessageDlg(Format(_('Het bestand "%s" bestaat niet (meer).'), [AFileName]), mtWarning, [mbOK], 0);
    Exit;
  end;
  try
    Result := TRdcStorage.Load(AFileName);
  except
    on E: Exception do
    begin
      MessageDlg(Format(_('Kan "%s" niet openen:'#13#10#13#10'%s'), [AFileName, E.Message]), mtError, [mbOK], 0);
      Exit(nil);
    end;
  end;
  ShowLoadedFile(Result);
end;

procedure TfrmMain.ShowLoadedFile(AFile: TRdcFile);
begin
  CloseUntouchedNewFiles;
  AddFile(AFile);
  FAppSettings.AddRecent(AFile.FileName);
  UpdateRecentMenu;
  ShowLoadWarnings(AFile);
  WarnAboutRedirections(AFile);
  RefreshAdGroupsOnOpen(AFile);
end;

{ Active Directory }

function TfrmMain.AdRootOf(ANode: TRdcNode): TRdcGroup;
begin
  // The linked group itself, or the nearest linked group above (a sub-OU group refreshes its whole AD group).
  Result := nil;
  while ANode <> nil do
  begin
    if (ANode is TRdcGroup) and ANode.Settings.Ad.IsLinked then
      Exit(TRdcGroup(ANode));
    ANode := ANode.Parent;
  end;
end;

function TfrmMain.AdApprovalKey(AGroup: TRdcGroup): string;
begin
  Result := LowerCase(AGroup.Settings.Ad.Server) + '|' + RdcAdNormalizeDn(AGroup.Settings.Ad.OuDn);
end;

function TfrmMain.ConfirmAdQuery(AGroup: TRdcGroup): Boolean;
var
  lDefault: TMsgDlgBtn;
  lPcDomain: string;
  lServer: string;
  lTarget: TRdcAdTarget;
  lWarning: string;
begin
  // Once per domain controller + OU on this PC: a file from someone else could name an LDAP server of an attacker,
  // to which Windows might authenticate with this account (NTLM). The server comes first and gets a warning when it
  // is an IP address or outside this PC's domain.
  if FAppSettings.AdApprovals.IndexOf(AdApprovalKey(AGroup)) >= 0 then
    Exit(True);
  lPcDomain := RdcThisPcDomain;
  lTarget := RdcAdTargetOf(AGroup.Settings.Ad.Server, AGroup.Settings.Ad.OuDn, lPcDomain);
  if lTarget.ServerGiven then
    lServer := lTarget.Target
  else
    lServer := Format(_('%s (een domeincontroller van dit domein, gevonden via DNS)'), [lTarget.Target]);
  lWarning := '';
  if lTarget.IsIpAddress then
    lWarning := _('LET OP: de server is een IP-adres; Kerberos werkt dan niet en Windows meldt zich met NTLM aan bij dat adres.') + #13#10#13#10
  else if lTarget.OutsidePcDomain then
  begin
    if lPcDomain = '' then
      lWarning := _('LET OP: deze pc zit niet in een domein; controleer of u deze server kent.') + #13#10#13#10
    else
      lWarning := Format(_('LET OP: deze server hoort niet bij het domein van deze pc (%s). Windows meldt zich daar met uw account aan.'), [lPcDomain]) + #13#10#13#10;
  end;
  if lWarning <> '' then
    lDefault := mbNo
  else
    lDefault := mbYes;
  Result := MessageDlg(Format(_('Computers ophalen uit Active Directory?'#13#10#13#10'Server: %s'#13#10'OU: %s'#13#10#13#10'%sDit gebruikt uw Windows-account. Kies alleen Ja als u deze server vertrouwt; het antwoord wordt op deze pc onthouden.'), [lServer, AGroup.Settings.Ad.OuDn, lWarning]), mtConfirmation, [mbYes, mbNo], 0, lDefault) = mrYes;
  if Result then
    FAppSettings.AdApprovals.Add(AdApprovalKey(AGroup));
end;

function TfrmMain.StartCommandKeyOf(ANode: TRdcNode): string;
var
  lProtocol: TRdcxProtocolSettings;
begin
  Result := '';
  if not (ANode is TRdcServer) then
    Exit;
  lProtocol := ANode.Settings.Protocol;
  if lProtocol.IsShell and ((lProtocol.StartCommand <> '') or lProtocol.RunAsAdmin) then
    Result := RdcShellApprovalKey(lProtocol.Shell, lProtocol.StartCommand, lProtocol.StartFolder, lProtocol.RunAsAdmin);
end;

procedure TfrmMain.ApproveEditedStartCommand(ANode: TRdcNode; const AKeyBefore: string);
var
  lKey: string;
begin
  // Only a command the user just entered or changed; an unchanged command from someone else's file still asks.
  lKey := StartCommandKeyOf(ANode);
  if (lKey <> '') and (lKey <> AKeyBefore) then
    FAppSettings.ApproveShellCommand(lKey);
end;

function TfrmMain.ApproveStartCommand(AServer: TRdcServer): Boolean;
var
  lCommand: string;
  lFileName: string;
  lFolder: string;
  lKey: string;
  lProtocol: TRdcxProtocolSettings;
begin
  // A start command runs on this PC with this account. The file may come from someone else, so it runs only after the
  // user saw it once on this PC (or entered it here). The answer is remembered per shell + command + folder.
  lProtocol := AServer.Settings.Protocol;
  lKey := StartCommandKeyOf(AServer);
  if (lKey = '') or (FAppSettings.ShellCommandApprovals.IndexOf(lKey) >= 0) then
    Exit(True);
  lFileName := '';
  if AServer.RdcFile <> nil then
    lFileName := AServer.RdcFile.FileName;
  lFolder := lProtocol.StartFolder;
  if lFolder = '' then
    lFolder := _('(je profielmap)');
  if lProtocol.RunAsAdmin then
  begin
    lCommand := lProtocol.StartCommand;
    if lCommand = '' then
      lCommand := _('(geen, alleen de prompt)');
    Result := MessageDlg(Format(_('Deze shell als administrator starten op deze pc?'#13#10#13#10'Item: %s'#13#10'Bestand: %s'#13#10'Shell: %s'#13#10'Opdracht: %s'#13#10'Map: %s'#13#10#13#10'De instelling "Als administrator" komt uit het bestand. Alles wat in deze shell draait heeft beheerdersrechten op deze pc. Kies alleen Ja als je dit item herkent; het antwoord wordt op deze pc onthouden. Windows vraagt daarna bij elke start nog om toestemming (UAC).'),
      [AServer.Caption, lFileName, RdcShellCaption(lProtocol.Shell), lCommand, lFolder]), mtWarning, [mbYes, mbNo], 0, mbNo) = mrYes;
    if Result then
      FAppSettings.ApproveShellCommand(lKey);
    Exit;
  end;
  Result := MessageDlg(Format(_('Deze opdracht uitvoeren op deze pc?'#13#10#13#10'%s'#13#10#13#10'Item: %s'#13#10'Bestand: %s'#13#10'Shell: %s'#13#10'Map: %s'#13#10#13#10'De opdracht komt uit het bestand en draait met jouw Windows-account. Kies alleen Ja als je hem herkent; het antwoord wordt op deze pc onthouden.'),
    [lProtocol.StartCommand, AServer.Caption, lFileName, RdcShellCaption(lProtocol.Shell), lFolder]), mtConfirmation, [mbYes, mbNo], 0, mbNo) = mrYes;
  if Result then
    FAppSettings.ApproveShellCommand(lKey);
end;

function TfrmMain.AskLapsPassword(AServer: TRdcServer; const AUserName, ATarget: string; out APassword: string): Boolean;
var
  lRemember: Boolean;
begin
  // Group connect: once per account + target (the prompt showed that target).
  if FBatchActive and (FBatchLapsKey <> '') and SameText(FBatchLapsKey, AUserName + '|' + ATarget) then
  begin
    APassword := FBatchLapsPassword;
    Exit(True);
  end;
  // Shows where the password goes (the domain or DC), so a foreign file cannot send it somewhere unseen.
  Result := RdcAskSshJumpSecret(Format(_('LAPS voor %s'), [AServer.Caption]),
    Format(_('Wachtwoord van %s om het LAPS-wachtwoord te lezen bij %s:'), [AUserName, ATarget]), False, APassword, lRemember);
  if Result and FBatchActive then
  begin
    WipeString(FBatchLapsPassword);
    FBatchLapsKey := AUserName + '|' + ATarget;
    FBatchLapsPassword := APassword;
  end;
end;

function TfrmMain.AskSshUser(AServer: TRdcServer; out AUserName: string): Boolean;
var
  lRemember: Boolean;
begin
  // Group connect: the user name typed once for the group, if it is a valid SSH user name.
  if FBatchActive and RdcSshIsValidUser(FBatchUserName) then
  begin
    AUserName := FBatchUserName;
    Exit(True);
  end;
  Result := RdcAskSshUserName(AServer.Caption, AServer.Name, AUserName, lRemember);
  if Result and lRemember then
    RememberSshUser(AServer, AUserName);
end;

procedure TfrmMain.RememberSshUser(AServer: TRdcServer; const AUserName: string);
var
  lEffective: TRdcxSshSettings;
  lElement: string;
  lOwn: TRdcxSshSettings;
begin
  // Into the server's own SSH section; when it inherited, start from the inherited values (port, key, jump host).
  lOwn := AServer.Settings.Ssh;
  if lOwn.Inherit then
  begin
    lEffective := AServer.EffectiveSsh;
    lOwn.Inherit := False;
    for lElement in TRdcxSshSettings.ElementOrder do
      if lEffective.Values[lElement] <> '' then
        lOwn.Values[lElement] := lEffective.Values[lElement];
  end;
  lOwn.Values['userName'] := AUserName;
  MarkModified(AServer);
  TRdcLog.Write(Format('%s: SSH-gebruikersnaam onthouden (%s)', [AServer.Caption, AUserName]));
end;

procedure TfrmMain.RefreshSelectedAdGroup;
var
  lGroup: TRdcGroup;
begin
  lGroup := AdRootOf(SelectedNode);
  if lGroup <> nil then
    RefreshAdGroup(lGroup, True);
end;

procedure TfrmMain.RefreshAdGroup(AGroup: TRdcGroup; AInteractive: Boolean);
var
  lFile: TRdcFile;
  lGuard: ICallbackGuard;
  lKey: string;
  lOu: string;
  lPath: string;
  lServer: string;
begin
  lFile := AGroup.RdcFile;
  if lFile = nil then
    Exit;
  if AInteractive and not ConfirmAdQuery(AGroup) then
    Exit;
  if not AInteractive and (FAppSettings.AdApprovals.IndexOf(AdApprovalKey(AGroup)) < 0) then
    Exit;
  // Found back by path after the query: the group may have been deleted or the file closed meanwhile.
  if AGroup = lFile then
    lPath := ''
  else
    lPath := AGroup.Path(True);
  lKey := AdApprovalKey(AGroup);
  if FAdRefreshing.ContainsKey(lKey) then
    Exit;
  FAdRefreshing.Add(lKey, True);
  lServer := AGroup.Settings.Ad.Server;
  lOu := AGroup.Settings.Ad.OuDn;
  lGuard := FAdGuard;
  sbStatus.Panels[0].Text := Format(_('%s: ophalen uit Active Directory...'), [AGroup.Caption]);
  TThread.CreateAnonymousThread(
    procedure
    var
      lEntries: TArray<TRdcAdEntry>;
      lError: string;
      lOk: Boolean;
    begin
      lOk := RdcAdQuery(lServer, lOu, lEntries, lError);
      TThread.Queue(nil,
        procedure
        begin
          // The refresh removes servers that are gone from AD: not behind an open dialog.
          if lGuard.IsValid then
            RunWithoutDialog(
              procedure
              begin
                if lGuard.IsValid then
                  AdQueryFinished(lFile, lPath, lKey, lOk, lEntries, lError, AInteractive);
              end);
        end);
    end).Start;
end;

procedure TfrmMain.AdQueryFinished(AFile: TRdcFile; const APath, AKey: string; AOk: Boolean; const AEntries: TArray<TRdcAdEntry>; const AError: string; AInteractive: Boolean);
var
  lGroup: TRdcGroup;
  lNode: TRdcNode;
  lResult: TRdcAdSyncResult;
begin
  FAdRefreshing.Remove(AKey);
  if not FFiles.Contains(AFile) then
    Exit;
  if APath = '' then
    lNode := AFile
  else
    lNode := AFile.FindByPath(APath);
  if not (lNode is TRdcGroup) or not lNode.Settings.Ad.IsLinked or (AdApprovalKey(TRdcGroup(lNode)) <> AKey) then
    Exit; // deleted, moved or relinked meanwhile
  lGroup := TRdcGroup(lNode);
  if not AOk then
  begin
    sbStatus.Panels[0].Text := Format(_('%s: ophalen uit Active Directory mislukt.'), [lGroup.Caption]);
    TRdcLog.Write(Format('%s: AD-query mislukt: %s', [lGroup.Caption, AError]));
    if AInteractive then
      MessageDlg(Format(_('Ophalen uit Active Directory mislukt:'#13#10#13#10'%s'), [AError]), mtError, [mbOK], 0);
    Exit;
  end;
  lResult := RdcAdSync(lGroup, AEntries,
    function(AServer: TRdcServer): Boolean
    begin
      Result := FPanes.Contains(AServer) or (FSessions.StateOf(AServer) <> rssDisconnected);
    end,
    procedure(ANode: TRdcNode)
    begin
      FShortcuts.NodeRemoved(ANode);
      FLocalLogons.NodeRemoved(ANode);
      if ANode is TRdcServer then
        FStoredPasswordUsed.Remove(TRdcServer(ANode));
    end);
  if lResult.InvalidFilter then
  begin
    sbStatus.Panels[0].Text := Format(_('%s: het naamfilter "%s" is ongeldig; er is niets gewijzigd.'), [lGroup.Caption, lGroup.Settings.Ad.NameFilter]);
    if AInteractive then
      MessageDlg(Format(_('Het naamfilter "%s" is ongeldig (gebruik * en ?; [ ] alleen als paar). Er is niets gewijzigd; pas het filter aan in Eigenschappen > Active Directory.'), [lGroup.Settings.Ad.NameFilter]), mtWarning, [mbOK], 0);
    Exit;
  end;
  if lResult.Added + lResult.Updated + lResult.Removed > 0 then
  begin
    BuildTree;
    MarkModified(lGroup);
    StoreShortcuts;
    UpdatePingTargets;
  end;
  sbStatus.Panels[0].Text := Format(_('%s: Active Directory ververst (%d nieuw, %d bijgewerkt, %d verwijderd, %d behouden).'), [lGroup.Caption, lResult.Added, lResult.Updated, lResult.Removed, lResult.Kept]);
  if Length(lResult.SkippedNames) > 0 then
    TRdcLog.Write(Format('%s: AD overgeslagen: %s', [lGroup.Caption, string.Join('; ', lResult.SkippedNames)]));
  // Never silent: a manual refresh shows what changed (renamed servers need a new approval for the vault).
  if AInteractive and (Length(lResult.AddedNames) + Length(lResult.RenamedNames) + Length(lResult.RemovedNames) + Length(lResult.SkippedNames) > 0) then
    ShowAdSyncSummary(lGroup, lResult);
  TRdcLog.Write(Format('%s: AD ververst: %d nieuw, %d bijgewerkt, %d verwijderd, %d behouden', [lGroup.Caption, lResult.Added, lResult.Updated, lResult.Removed, lResult.Kept]));
end;

procedure TfrmMain.ShowAdSyncSummary(AGroup: TRdcGroup; const AResult: TRdcAdSyncResult);
const
  cMaxLines = 12;
var
  lText: string;

  procedure AddSection(const ATitle: string; const ANames: TArray<string>);
  var
    lIndex: Integer;
  begin
    if Length(ANames) = 0 then
      Exit;
    lText := lText + #13#10 + Format('%s (%d):', [ATitle, Length(ANames)]) + #13#10;
    for lIndex := 0 to Min(High(ANames), cMaxLines - 1) do
      lText := lText + '  ' + ANames[lIndex] + #13#10;
    if Length(ANames) > cMaxLines then
      lText := lText + '  ' + Format(_('... en nog %d'), [Length(ANames) - cMaxLines]) + #13#10;
  end;

begin
  lText := Format(_('Active Directory ververst voor "%s".'), [AGroup.Caption]) + #13#10;
  AddSection(_('Nieuw'), AResult.AddedNames);
  AddSection(_('Hernoemd (vraagt opnieuw om goedkeuring voor een onthouden wachtwoord)'), AResult.RenamedNames);
  AddSection(_('Verwijderd'), AResult.RemovedNames);
  AddSection(_('Overgeslagen (ongeldige hostnaam)'), AResult.SkippedNames);
  MessageDlg(lText, mtInformation, [mbOK], 0);
end;

procedure TfrmMain.RefreshAdGroupsOnOpen(AFile: TRdcFile);

  procedure Visit(AGroup: TRdcGroup);
  var
    lIndex: Integer;
  begin
    if AGroup.Settings.Ad.IsLinked and AGroup.Settings.Ad.RefreshOnOpen then
      RefreshAdGroup(AGroup, False); // only already approved OUs (RefreshAdGroup checks)
    for lIndex := 0 to AGroup.Count - 1 do
      if AGroup[lIndex] is TRdcGroup then
        Visit(TRdcGroup(AGroup[lIndex]));
  end;

begin
  Visit(AFile);
end;

procedure TfrmMain.WarnAboutRedirections(AFile: TRdcFile);
var
  lFindings: TArray<TRdcRedirectionFinding>;
  lFingerprint: string;
begin
  // Once per set of risky settings: a file from someone else can switch on drive/port redirection or a start
  // program, which is applied silently at connect.
  lFindings := RdcRiskyRedirections(AFile);
  lFingerprint := RdcRedirectionFingerprint(AFile, lFindings);
  if (lFingerprint = '') or (FAppSettings.AcceptedRedirections.IndexOf(lFingerprint) >= 0) then
    Exit;
  FAppSettings.AcceptRedirections(lFingerprint);
  MessageDlg(RdcRedirectionWarning(AFile, lFindings), mtWarning, [mbOK], 0);
end;

procedure TfrmMain.AcceptRedirectionsOf(AFile: TRdcFile);
begin
  // Saved by the user: the current settings are theirs, no warning at the next open.
  FAppSettings.AcceptRedirections(RdcRedirectionFingerprint(AFile, RdcRiskyRedirections(AFile)));
end;

procedure TfrmMain.ShowLoadWarnings(AFile: TRdcFile);
const
  cMaxShown = 15;
var
  lKey: string;
  lMissing: TArray<string>;
  lWarnings: string;
begin
  if AFile.Warnings.Count = 0 then
    Exit;
  lWarnings := AFile.Warnings.Text;
  if AFile.Warnings.Count > cMaxShown then
    lWarnings := string.Join(sLineBreak, Copy(AFile.Warnings.ToStringArray, 0, cMaxShown)) + sLineBreak + Format(_('... en nog %d melding(en).'), [AFile.Warnings.Count - cMaxShown]);
  // Sidecar entries whose server or group is gone are kept (it may have been renamed outside RDCManagerX), but then
  // they would warn forever after the user deleted the node: offer to clean them up (user report 2026-12-08).
  lMissing := [];
  for lKey in AFile.SidecarOrphans.Keys do
    if AFile.FindByPath(lKey) = nil then
      lMissing := lMissing + [lKey];
  if Length(lMissing) = 0 then
  begin
    MessageDlg(Format(_('Meldingen bij het openen van "%s":'#13#10#13#10'%s'), [ExtractFileName(AFile.FileName), lWarnings]), mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg(Format(_('Meldingen bij het openen van "%s":'#13#10#13#10'%s'#13#10'%d sidecar-entry(s) horen bij een server of groep die niet meer bestaat (verwijderd, of hernoemd buiten RDCManagerX). Opruimen? Hun RDCManagerX-instellingen gaan dan verloren; het bestand wordt bij de volgende keer opslaan bijgewerkt.'),
    [ExtractFileName(AFile.FileName), lWarnings, Length(lMissing)]), mtConfirmation, [mbYes, mbNo], 0, mbNo) <> mrYes then
    Exit;
  for lKey in lMissing do
    AFile.SidecarOrphans.Remove(lKey);
  MarkModified(AFile);
end;

procedure TfrmMain.OpenFilesWithDialog;
var
  lFileName: string;
begin
  if not dlgOpen.Execute(Handle) then
    Exit;
  for lFileName in dlgOpen.Files do
    OpenFile(lFileName);
end;

procedure TfrmMain.OpenRecentFile(AIndex: Integer);
begin
  if (AIndex >= 0) and (AIndex < FAppSettings.RecentFiles.Count) then
    OpenFile(FAppSettings.RecentFiles[AIndex]);
end;

function TfrmMain.ExternalChangePrompt(AFile: TRdcFile): TRdcExternalChangeAction;
const
  cReload = 100;
  cOverwrite = 101;
var
  lButton: TTaskDialogBaseButtonItem;
  lDialog: TTaskDialog;
  lSessions: Integer;
begin
  lSessions := SessionCountOf(AFile);
  lDialog := TTaskDialog.Create(nil);
  try
    lDialog.Caption := _('Bestand gewijzigd');
    lDialog.Title := _('Het bestand is buiten RDCManX gewijzigd');
    lDialog.Text := Format(_('"%s" is gewijzigd sinds het werd geopend (bijvoorbeeld in RDCMan).'), [AFile.FileName]);
    if lSessions > 0 then
      lDialog.Text := lDialog.Text + #13#10#13#10 + Format(_('Bij herladen worden de open tabs van dit bestand gesloten (%d).'), [lSessions]);
    lDialog.MainIcon := tdiWarning;
    lDialog.CommonButtons := [];
    lDialog.Flags := [tfAllowDialogCancellation];
    lButton := lDialog.Buttons.Add;
    lButton.Caption := _('Herladen (mijn wijzigingen vervallen)');
    lButton.ModalResult := cReload;
    lButton := lDialog.Buttons.Add;
    lButton.Caption := _('Overschrijven');
    lButton.ModalResult := cOverwrite;
    lButton := lDialog.Buttons.Add;
    lButton.Caption := _('Annuleren');
    lButton.ModalResult := mrCancel;
    if not lDialog.Execute(Handle) then
      Exit(ecaCancel);
    case lDialog.ModalResult of
      cReload:
        Result := ecaReload;
      cOverwrite:
        Result := ecaOverwrite;
    else
      Result := ecaCancel;
    end;
  finally
    lDialog.Free;
  end;
end;

function TfrmMain.SaveFile(AFile: TRdcFile; ASaveAs: Boolean): Boolean;
var
  lFileName: string;
  lResult: TRdcSaveResult;
begin
  Result := False;
  lFileName := AFile.FileName;
  if ASaveAs or (lFileName = '') then
  begin
    if lFileName <> '' then
      dlgSave.FileName := ChangeFileExt(ExtractFileName(lFileName), '')
    else
      dlgSave.FileName := AFile.Caption;
    // Nieuw bestand: standaard .rdcx (gebruikerswens); een bestaand bestand houdt zijn eigen formaat.
    if (lFileName = '') or (AFile.Format = ffRdcx) then
    begin
      dlgSave.FilterIndex := 2;
      dlgSave.DefaultExt := 'rdcx';
    end
    else
    begin
      dlgSave.FilterIndex := 1;
      dlgSave.DefaultExt := 'rdg';
    end;
    if not dlgSave.Execute(Handle) then
      Exit;
    lFileName := dlgSave.FileName;
    if ExtractFileExt(lFileName) = '' then
    begin
      if dlgSave.FilterIndex = 2 then
        lFileName := lFileName + '.rdcx'
      else
        lFileName := lFileName + '.rdg';
    end;
  end;
  try
    lResult := TRdcStorage.Save(AFile, lFileName, ExternalChangePrompt);
  except
    on E: Exception do
    begin
      MessageDlg(Format(_('Opslaan van "%s" mislukt:'#13#10#13#10'%s'), [lFileName, E.Message]), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  case lResult of
    srSaved:
      begin
        UpdateFileNodeText(AFile);
        AcceptRedirectionsOf(AFile);
        FAppSettings.AddRecent(AFile.FileName);
        UpdateRecentMenu;
        Result := True;
      end;
    srReloadRequested:
      ReloadFile(AFile);
  end;
end;

procedure TfrmMain.SaveSelectedFile(ASaveAs: Boolean);
begin
  if SelectedFile <> nil then
    SaveFile(SelectedFile, ASaveAs);
end;

procedure TfrmMain.SaveAllFiles;
var
  lFile: TRdcFile;
  lFiles: TArray<TRdcFile>;
begin
  lFiles := FFiles.ToArray;
  for lFile in lFiles do
    if lFile.Modified and not SaveFile(lFile, False) then
      Exit;
end;

function TfrmMain.ConfirmSaveFile(AFile: TRdcFile): Boolean;
begin
  Result := True;
  if not AFile.Modified then
    Exit;
  case MessageDlg(Format(_('Wijzigingen in "%s" opslaan?'), [AFile.Caption]), mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
    mrYes:
      Result := SaveFile(AFile, False);
    mrNo:
      Result := True;
  else
    Result := False;
  end;
end;

function TfrmMain.CloseFile(AFile: TRdcFile; AAskSave: Boolean): Boolean;
var
  lServer: TRdcNode;
  lServers: TList<TRdcNode>;
  lTreeNode: TTreeNode;
begin
  Result := False;
  if AAskSave and not ConfirmSaveFile(AFile) then
    Exit;
  // Open sessies van dit bestand sluiten (verbreken + tab weg).
  lServers := TList<TRdcNode>.Create;
  try
    AFile.CollectServers(lServers);
    for lServer in lServers do
      CloseServerTab(TRdcServer(lServer));
  finally
    lServers.Free;
  end;
  FShortcuts.FileClosing(AFile);
  FLocalLogons.FileClosing(AFile);
  StoreShortcuts;
  if FTreeNodes.TryGetValue(AFile, lTreeNode) then
  begin
    RemoveTreeMapping(AFile);
    lTreeNode.Delete;
  end;
  FCollapsedFiles.Remove(AFile);
  FFiles.Remove(AFile);
  RebuildShortcutNodes;
  UpdatePingTargets;
  Result := True;
end;

procedure TfrmMain.CloseSelectedFile;
begin
  if SelectedFile <> nil then
    CloseFile(SelectedFile, True);
end;

procedure TfrmMain.ReloadFile(AFile: TRdcFile);
var
  lNew: TRdcFile;
begin
  // Read the new version first: when that fails, the copy in memory may be the only one left (#80).
  try
    lNew := TRdcStorage.Load(AFile.FileName);
  except
    on E: Exception do
    begin
      MessageDlg(Format(_('Kan "%s" niet herladen; de geopende versie blijft open:'#13#10#13#10'%s'), [AFile.FileName, E.Message]), mtError, [mbOK], 0);
      Exit;
    end;
  end;
  CloseFile(AFile, False);
  ShowLoadedFile(lNew);
end;

function TfrmMain.SessionCountOf(AFile: TRdcFile): Integer;
var
  lServer: TRdcServer;
begin
  Result := 0;
  for lServer in FSessions.ActiveServers do
    if lServer.RdcFile = AFile then
      Inc(Result);
end;

procedure TfrmMain.UpdateRecentMenu;
var
  lFileName: string;
  lIndex: Integer;
  lItem: TMenuItem;
begin
  miRecent.Clear;
  lIndex := 0;
  for lFileName in FAppSettings.RecentFiles do
  begin
    lItem := TMenuItem.Create(miRecent);
    Inc(lIndex);
    lItem.Caption := Format('&%d  %s', [lIndex mod 10, lFileName]);
    lItem.Tag := lIndex - 1;
    lItem.OnClick := RecentFileClick;
    miRecent.Add(lItem);
  end;
  miRecent.Enabled := miRecent.Count > 0;
end;

{ Sessies en tabs }

function TfrmMain.ActiveServer: TRdcServer;
begin
  Result := FPanes.ActiveServer;
end;

procedure TfrmMain.ActivateServerTab(AServer: TRdcServer);
begin
  FPanes.Activate(AServer);
  ShowActiveSession;
end;

procedure TfrmMain.ActiveTabChanged;
begin
  if (ActiveServer <> nil) and FSessions.IsDetached(ActiveServer) and not FSelectingFromTree then
    FocusDetachedSession(ActiveServer);
  // The tree keeps its selection: following the active tab made it jump around (user decision 2026-12-02).
  ShowActiveSession;
end;

procedure TfrmMain.CloseServerTab(AServer: TRdcServer);
begin
  DockServer(AServer);
  // Release verbreekt (indien nodig) en geeft de sessie daarna uitgesteld vrij.
  FReconnectServers.Remove(AServer);
  FSessions.Release(AServer);
  FPanes.Remove(AServer);
  UpdateNodeImage(AServer);
  ShowActiveSession;
end;

procedure TfrmMain.ShowActiveSession;
var
  lPane: Integer;
  lRects: TArray<TRect>;
  lServers: TArray<TRdcServer>;
begin
  // Per vak de geselecteerde sessie op de plek van dat vak; alle andere sessies verborgen.
  // Een losgemaakte sessie staat in zijn eigen venster; het vak toont dan alleen een melding.
  SetLength(lServers, FPanes.PaneCount);
  SetLength(lRects, FPanes.PaneCount);
  for lPane := 0 to FPanes.PaneCount - 1 do
  begin
    lServers[lPane] := FPanes.ServerOf(lPane);
    lRects[lPane] := FPanes.HostRect(lPane);
    if (lServers[lPane] <> nil) and FSessions.IsDetached(lServers[lPane]) then
    begin
      FPanes.SetPaneNote(lPane, Format(_('%s staat in een eigen venster.'#13#10#13#10'Klik op de tab om het venster te tonen, of kies "Terugzetten in hoofdvenster" in het tab-menu.'), [lServers[lPane].Caption]));
      lServers[lPane] := nil;
    end
    else
      FPanes.SetPaneNote(lPane, '');
  end;
  FSessions.ShowServers(lServers, lRects);
  UpdateStatusBar;
end;

procedure TfrmMain.UpdateTabImages;
begin
  FPanes.UpdateImages;
end;

function TfrmMain.TabImageFor(AServer: TRdcServer): Integer;
begin
  Result := NodeImageIndex(AServer);
end;

function TfrmMain.TabMenuServer: TRdcServer;
begin
  if (FPanes.MenuServer <> nil) and FPanes.Contains(FPanes.MenuServer) then
    Result := FPanes.MenuServer
  else
    Result := ActiveServer;
end;

procedure TfrmMain.MoveTabServerToOtherPane;
begin
  if TabMenuServer <> nil then
    FPanes.MoveToNextPane(TabMenuServer);
end;

procedure TfrmMain.PanesActiveChanged(ASender: TObject);
begin
  ActiveTabChanged;
end;

procedure TfrmMain.PanesCloseRequest(ASender: TObject; AServer: TRdcServer);
begin
  CloseServerTab(AServer);
end;

procedure TfrmMain.PanesLayoutChanged(ASender: TObject);
begin
  ShowActiveSession;
end;

procedure TfrmMain.SessionsActivated(ASender: TObject; AServer: TRdcServer);
begin
  FPanes.ActivatePaneOf(AServer);
end;

procedure TfrmMain.PlaceNewHost(AServer: TRdcServer; AHost: TControl);
var
  lPane: Integer;
begin
  // Een nieuwe sessie opent in het actieve vak (of in het vak waar zijn tab al staat): daar de beginresolutie op afstemmen.
  lPane := FPanes.PaneOf(AServer);
  if lPane < 0 then
    lPane := FPanes.ActivePane;
  AHost.BoundsRect := FPanes.HostRect(lPane);
end;

procedure TfrmMain.SetGrid(AColumns, ARows: Integer);
begin
  FPanes.SetGrid(AColumns, ARows);
  StoreGrid;
end;

procedure TfrmMain.ApplyGridPreset(APresetTag: Integer);
begin
  // Tag van een indelingsactie = kolommen * 10 + rijen.
  SetGrid(APresetTag div 10, APresetTag mod 10);
end;

procedure TfrmMain.ChooseCustomGrid;
var
  lColumns: Integer;
  lRows: Integer;
  lValues: array of string;
begin
  lValues := [IntToStr(FPanes.Columns), IntToStr(FPanes.Rows)];
  if not InputQuery(_('Indeling sessievakken'), [Format(_('Kolommen (1-%d)'), [cRdcMaxColumns]), Format(_('Rijen (1-%d)'), [cRdcMaxRows])], lValues) then
    Exit;
  if not TryStrToInt(Trim(lValues[0]), lColumns) or not TryStrToInt(Trim(lValues[1]), lRows) or not InRange(lColumns, 1, cRdcMaxColumns) or not InRange(lRows, 1, cRdcMaxRows) then
  begin
    MessageDlg(Format(_('Kies 1 tot %d kolommen en 1 tot %d rijen.'), [cRdcMaxColumns, cRdcMaxRows]), mtWarning, [mbOK], 0);
    Exit;
  end;
  SetGrid(lColumns, lRows);
end;

procedure TfrmMain.EqualizeGrid;
begin
  FPanes.Equalize;
  StoreGrid;
end;

procedure TfrmMain.StoreGrid;
begin
  if (FPanes = nil) or (FAppSettings = nil) then
    Exit;
  FAppSettings.GridColumns := FPanes.Columns;
  FAppSettings.GridRows := FPanes.Rows;
  FAppSettings.ColumnRatios := FPanes.ColumnRatios;
  FAppSettings.RowRatios := FPanes.RowRatios;
end;

procedure TfrmMain.UpdateGridActions;
var
  lAction: TAction;
  lMatched: Boolean;
begin
  lMatched := False;
  for lAction in [actGrid11, actGrid21, actGrid31, actGrid41, actGrid12, actGrid22, actGrid32, actGrid42] do
  begin
    lAction.Checked := lAction.Tag = FPanes.Columns * 10 + FPanes.Rows;
    lMatched := lMatched or lAction.Checked;
  end;
  actGridCustom.Checked := not lMatched;
  actGridEqualize.Enabled := FPanes.IsSplit;
end;

procedure TfrmMain.SetTheme(ATheme: TUiTheme);
begin
  FAppSettings.Theme := cUiThemeNames[ATheme];
  FAppSettings.Save;
  SwitchThemeNowOrLater(ATheme, True);
end;

procedure TfrmMain.SystemThemeChanged;
begin
  // Windows wisselde tussen licht en donker; alleen relevant bij thema "Systeem".
  if UiThemeFromName(FAppSettings.Theme) = TUiTheme.System then
    SwitchThemeNowOrLater(TUiTheme.System, False);
end;

procedure TfrmMain.SwitchThemeNowOrLater(ATheme: TUiTheme; AAnnounce: Boolean);
begin
  // Een stijlwissel maakt alle vensters opnieuw aan; dat zou open RDP-sessies verbreken (see mvr.UI.Theme).
  if FPanes.TabCount > 0 then
  begin
    if AAnnounce then
      MessageDlg(_('Het thema wordt toegepast bij de volgende start van het programma.'#13#10#13#10'Nu omschakelen zou de open sessies verbreken.'), mtInformation, [mbOK], 0);
    Exit;
  end;
  if ApplyTheme(ATheme) then
  begin
    FPanes.ApplyColors(IsActiveStyleDark);
    RebuildImages;
    LayoutStatusBar;
  end;
end;

procedure TfrmMain.RestoreGrid;
begin
  FPanes.SetGrid(FAppSettings.GridColumns, FAppSettings.GridRows);
  FPanes.ColumnRatios := FAppSettings.ColumnRatios;
  FPanes.RowRatios := FAppSettings.RowRatios;
  FPanes.Layout;
end;

procedure TfrmMain.ReconnectTabServer;
var
  lServer: TRdcServer;
begin
  lServer := TabMenuServer;
  if lServer = nil then
    Exit;
  if FSessions.StateOf(lServer) = rssDisconnected then
  begin
    ConnectServer(lServer);
    Exit;
  end;
  // Still open: disconnect first. SessionsStateChanged connects again once the session has really ended. Registered
  // before Disconnect, because a terminal session ends synchronously.
  if not FReconnectServers.Contains(lServer) then
    FReconnectServers.Add(lServer);
  FSessions.Disconnect(lServer);
end;

procedure TfrmMain.ReconnectAfterDisconnect(AServer: TRdcServer);
begin
  // Not in the list any more: the tab was closed in the meantime (AServer may be gone, so check this first).
  if FClosing or (FReconnectServers.Remove(AServer) < 0) then
    Exit;
  if FPanes.Contains(AServer) then
    ConnectServer(AServer);
end;

procedure TfrmMain.DisconnectTabServer;
begin
  if TabMenuServer <> nil then
    FSessions.Disconnect(TabMenuServer);
end;

procedure TfrmMain.CloseTabServer;
begin
  if TabMenuServer <> nil then
    CloseServerTab(TabMenuServer);
end;

procedure TfrmMain.ConnectServer(AServer: TRdcServer);
begin
  // Al open: alleen de tab activeren.
  if FSessions.StateOf(AServer) <> rssDisconnected then
  begin
    ActivateServerTab(AServer);
    Exit;
  end;
  if FSessions.Connect(AServer) then
  begin
    ActivateServerTab(AServer);
    // Een hele groep verbinden vult de lijst Recent niet.
    if not FBatchActive then
    begin
      FShortcuts.AddRecent(AServer);
      StoreShortcuts;
      RebuildShortcutNodes;
    end;
    UpdateNodeImage(AServer);
  end;
end;

procedure TfrmMain.ConnectSelectedServer;
begin
  if SelectedServer <> nil then
    ConnectServer(SelectedServer);
end;

procedure TfrmMain.ConnectNodeAtCursor;
var
  lHit: TTreeNode;
  lPoint: TPoint;
begin
  lPoint := tvServers.ScreenToClient(Mouse.CursorPos);
  lHit := tvServers.GetNodeAt(lPoint.X, lPoint.Y);
  if NodeOfTreeNode(lHit) is TRdcServer then
    ConnectServer(TRdcServer(NodeOfTreeNode(lHit)));
end;

procedure TfrmMain.ShowTabOfSelectedServer;
var
  lServer: TRdcServer;
begin
  // Server met een open tab geselecteerd: die tab tonen (zonder de toetsenbordfocus uit de boom te halen).
  if (FPanes = nil) or (FSessions = nil) then
    Exit; // tijdens opbouwen/afbreken van het venster
  lServer := SelectedServer;
  if (lServer = nil) or not FPanes.Contains(lServer) or (lServer = ActiveServer) then
    Exit;
  FSelectingFromTree := True;
  try
    FPanes.Activate(lServer);
    ShowActiveSession;
  finally
    FSelectingFromTree := False;
  end;
end;

procedure TfrmMain.CloseTabAfterDisconnect(AServer: TRdcServer);
begin
  // Opnieuw controleren: intussen kan de tab al gesloten of de server opnieuw verbonden zijn.
  if FClosing or not FPanes.Contains(AServer) or not FSessions.EndedNormally(AServer) then
    Exit;
  sbStatus.Panels[0].Text := Format(_('Verbinding met %s verbroken (reden %d)%s'), [AServer.Caption, FSessions.LastDisconnectReasonOf(AServer), IfThen(FSessions.LastDisconnectTextOf(AServer) <> '', ': ' + FSessions.LastDisconnectTextOf(AServer), '.')]);
  CloseServerTab(AServer);
end;

procedure TfrmMain.DisconnectSelectedServer;
begin
  if SelectedServer <> nil then
    FSessions.Disconnect(SelectedServer);
end;

function TfrmMain.CredentialRequest(AServer: TRdcServer; const AContext: TRdcCredentialContext; var AUserName, ADomain: string; out APassword: string; out AFromVault: Boolean): Boolean;
var
  lRemember: Boolean;
  lRememberUser: TRdcRememberUser;
begin
  AFromVault := False;
  if FBatchActive then
  begin
    // Groep verbinden: de eenmalig gevraagde gegevens voor alle servers.
    AUserName := FBatchUserName;
    ADomain := FBatchDomain;
    APassword := FBatchPassword;
    if FBatchRemember then
      RememberPassword(AServer, AContext, AUserName, ADomain, APassword);
    Exit(True);
  end;
  // Remembered password for this account: without a prompt, but only for hosts approved for it (asked once per new
  // host). Declined: the normal prompt below.
  if FAppSettings.RememberPasswords and (LoadRememberedPassword(AServer, AContext, AUserName, ADomain, APassword) = rlrLoaded) then
  begin
    AFromVault := True;
    Exit(True);
  end;
  // "Wachtwoord onthouden" staat nooit standaard aan: alleen onthouden als de gebruiker het zelf aanvinkt.
  lRemember := False;
  lRememberUser := ruNone;
  Result := TfrmCredentialPrompt.Execute(Format('%s (%s)', [AServer.Caption, AContext.HostText]), AUserName, ADomain, APassword, FAppSettings.RememberPasswords, lRemember, lRememberUser);
  if Result and lRemember then
    RememberPassword(AServer, AContext, AUserName, ADomain, APassword);
  if Result and (lRememberUser <> ruNone) then
    RememberUserName(AServer, AUserName, ADomain, lRememberUser);
end;

procedure TfrmMain.RememberUserName(ANode: TRdcNode; const AUserName, ADomain: string; AWhere: TRdcRememberUser);
var
  lDomain: string;
  lLogon: TRdcLogonCredentials;
  lOldDomain: string;
  lOldLocal: string;
  lOldUser: string;
  lUser: string;
begin
  // User name and domain only (never the password): only on this PC (issue #66), or into the node's own logon
  // settings in the file, as on the Logon tab.
  TRdcCredentialsSettings.SplitLogon(AUserName, ADomain, lDomain, lUser);
  if lUser = '' then
    Exit;
  if AWhere = ruThisPc then
  begin
    StoreLocalLogon(ANode, RdcJoinLogon(lUser, lDomain));
    Exit;
  end;
  // In the file: a value only on this PC for this node would hide it.
  if FLocalLogons.Find(ANode, lOldLocal) then
    StoreLocalLogon(ANode, '');
  if ANode.ResolveLogon(lOldDomain, lOldUser) and SameText(lOldUser, lUser) and SameText(lOldDomain, lDomain) then
    Exit; // already what the node uses
  // The node uses a local profile (scope="Local", e.g. from a shared file): fill in that profile on this PC and
  // leave the file alone (issue #4).
  if ANode.EffectiveLogon.IsExternalProfile then
  begin
    LocalProfileStore(ANode.EffectiveLogon.ProfileName, RdcJoinLogon(lUser, lDomain));
    Exit;
  end;
  lLogon := ANode.Settings.Logon;
  if lLogon.Inherit then
  begin
    lLogon.Inherit := False;
    lLogon.Clear;
  end;
  if lLogon.Node.Children.Count = 0 then
    lLogon.FillDefaults;
  if not lLogon.IsCustom then
  begin
    lLogon.ProfileName := cRdcCustomProfileName;
    lLogon.ProfileScope := psLocal;
  end;
  lLogon.UserName := lUser;
  lLogon.Domain := lDomain;
  MarkModified(ANode);
  TRdcLog.Write(Format('%s: gebruikersnaam onthouden (%s)', [ANode.Caption, AccountText(lUser, lDomain)]));
end;

function TfrmMain.LocalLogonFind(ANode: TRdcNode; out ALogon: string): Boolean;
begin
  ALogon := '';
  Result := (FLocalLogons <> nil) and FLocalLogons.Find(ANode, ALogon);
end;

procedure TfrmMain.StoreLocalLogon(ANode: TRdcNode; const ALogon: string);
var
  lOld: string;
begin
  if (FLocalLogons = nil) or (ANode = nil) or (ANode.RdcFile = nil) then
    Exit;
  if not FLocalLogons.Find(ANode, lOld) then
    lOld := '';
  if lOld = Trim(ALogon) then
    Exit;
  FLocalLogons.Store(ANode, ALogon);
  StoreShortcuts;
  FAppSettings.Save;
  if Trim(ALogon) = '' then
    TRdcLog.Write(Format('%s: gebruikersnaam op deze pc verwijderd', [ANode.Caption]))
  else
    TRdcLog.Write(Format('%s: gebruikersnaam alleen op deze pc onthouden (%s)', [ANode.Caption, Trim(ALogon)]));
end;

procedure TfrmMain.TailnetOptions(ADef: TRdcTailnetDef; out AMatchHostName, AAllowShared: Boolean);
var
  lKey: string;
begin
  // Client-side opt-ins (Tailscale networks dialog), bound to id + control URL like the tailnet's secrets.
  lKey := TRdcPasswordVault.TailnetBindingKey(ADef.Id, ADef.ControlUrl);
  AMatchHostName := FAppSettings.TailnetHostNameMatch.IndexOf(lKey) >= 0;
  AAllowShared := FAppSettings.TailnetAllowShared.IndexOf(lKey) >= 0;
end;

function TfrmMain.CredentialTargetFor(AServer: TRdcServer; const AUserName, ADomain: string): string;
var
  lDomain: string;
  lUserName: string;
begin
  // Zelfde splitsing als bij verbinden (DOMEIN\gebruiker, .\gebruiker, UPN), zodat de sleutel overeenkomt.
  TRdcCredentialsSettings.SplitLogon(AUserName, ADomain, lDomain, lUserName);
  Result := TRdcPasswordVault.TargetFor(AServer.Name, lDomain, lUserName);
end;

function TfrmMain.AccountText(const AUserName, ADomain: string): string;
var
  lDomain: string;
  lUserName: string;
begin
  TRdcCredentialsSettings.SplitLogon(AUserName, ADomain, lDomain, lUserName);
  if lDomain <> '' then
    Result := lDomain + '\' + lUserName
  else
    Result := lUserName;
end;

function TfrmMain.HasRememberedPassword(AServer: TRdcServer; const AUserName, ADomain: string): Boolean;
begin
  Result := FAppSettings.RememberPasswords and (Trim(AUserName) <> '') and FVault.HasPassword(CredentialTargetFor(AServer, AUserName, ADomain));
end;

function TfrmMain.LoadRememberedPassword(AServer: TRdcServer; const AContext: TRdcCredentialContext; const AUserName, ADomain: string; out APassword: string): TRdcLoadResult;
var
  lAccount: string;
  lTarget: string;
begin
  APassword := '';
  Result := rlrNone;
  if not HasRememberedPassword(AServer, AUserName, ADomain) then
    Exit;
  // The real host next to the caption: the caption comes from the file and can say anything.
  if not EnsureVaultUnlocked(Format(_('Ontgrendel de wachtwoordkluis om met %s (%s) te verbinden.'), [AServer.Caption, AContext.HostText])) then
    Exit;
  lTarget := CredentialTargetFor(AServer, AUserName, ADomain);
  lAccount := AccountText(AUserName, ADomain);
  Result := FVault.LoadApproved(lTarget, lAccount, AContext.Hosts,
    function(const AMissing: TArray<TRdcHostRef>): Boolean
    var
      lHost: TRdcHostRef;
      lAllDeclined: Boolean;
    begin
      // Left unchecked in the group connect list just now: straight to the normal prompt.
      lAllDeclined := True;
      for lHost in AMissing do
        lAllDeclined := lAllDeclined and (FBatchDeclinedKeys.IndexOf(lHost.Key) >= 0);
      if lAllDeclined then
        Exit(False);
      Result := ConfirmHostApproval(lAccount, AMissing);
    end, APassword);
  if Result = rlrDeclined then
    TRdcLog.Write(Format('%s: onthouden wachtwoord niet gebruikt, host niet goedgekeurd (%s)', [AServer.Caption, lTarget]));
  if Result = rlrLoaded then
  begin
    if Length(FVault.MissingHosts(lTarget, AContext.Hosts)) > 0 then
      ReportVaultSaveFailed(lAccount); // the approval was not stored: it will be asked again
    FStoredPasswordUsed.AddOrSetValue(AServer, lTarget);
    TRdcLog.Write(Format('%s: onthouden wachtwoord gebruikt (%s)', [AServer.Caption, lTarget])); // doelnaam, nooit het wachtwoord
  end;
end;

procedure TfrmMain.RememberPassword(AServer: TRdcServer; const AContext: TRdcCredentialContext; const AUserName, ADomain, APassword: string);
var
  lTarget: string;
begin
  if not FAppSettings.RememberPasswords or (Trim(AUserName) = '') or (APassword = '') then
    Exit;
  if not EnsureVaultUnlocked(_('Ontgrendel de wachtwoordkluis om het wachtwoord te onthouden.')) then
  begin
    sbStatus.Panels[0].Text := _('Wachtwoord niet onthouden (kluis niet ontgrendeld).');
    Exit;
  end;
  lTarget := CredentialTargetFor(AServer, AUserName, ADomain);
  // The hosts of this connection are approved: the user typed the password for them.
  if FVault.SaveAccount(lTarget, AccountText(AUserName, ADomain), APassword, AContext.Hosts) then
  begin
    FStoredPasswordUsed.AddOrSetValue(AServer, lTarget);
    TRdcLog.Write(Format('%s: wachtwoord onthouden (%s)', [AServer.Caption, lTarget]));
  end
  else
    ReportVaultSaveFailed(AccountText(AUserName, ADomain));
end;

function TfrmMain.ConfirmHostApproval(const AAccount: string; const AMissing: TArray<TRdcHostRef>): Boolean;
var
  lHost: TRdcHostRef;
  lList: string;
begin
  lList := '';
  for lHost in AMissing do
    lList := lList + #13#10'  - ' + lHost.Display;
  // Default No: a file can name any host for a remembered account.
  Result := MessageDlg(Format(_('Onthouden wachtwoord voor %s gebruiken op:%s'#13#10#13#10'Dit wachtwoord is nog niet voor deze host(s) gebruikt. Kies alleen Ja als u ze vertrouwt; het antwoord wordt onthouden. Bij Nee typt u het wachtwoord zelf in.'), [AAccount, lList]), mtConfirmation, [mbYes, mbNo], 0, mbNo) = mrYes;
end;

function TfrmMain.ApproveGroupHosts(const AServers: TArray<TRdcServer>; const AUserName, ADomain: string): Boolean;
var
  lAccount: string;
  lApproved: TArray<TRdcHostRef>;
  lFromAd: TArray<Boolean>;
  lHost: TRdcHostRef;
  lMissing: TArray<TRdcHostRef>;
  lServer: TRdcServer;
  lTarget: string;

  function Listed(const AKey: string): Boolean;
  var
    lItem: TRdcHostRef;
  begin
    for lItem in lMissing do
      if SameText(lItem.Key, AKey) then
        Exit(True);
    Result := False;
  end;

  function Listed2(const AKey: string): Boolean;
  var
    lItem: TRdcHostRef;
  begin
    for lItem in lApproved do
      if SameText(lItem.Key, AKey) then
        Exit(True);
    Result := False;
  end;

begin
  // Group connect with a remembered password: one list with a check box per host of this account that is not
  // approved yet (unchecked by default; hosts from an AD refresh marked), instead of one question per server.
  // Unchecked hosts get the normal prompt. Cancel: the group prompt (one typed password for all). Servers with
  // another account ask for themselves.
  Result := False;
  FBatchDeclinedKeys.Clear;
  lTarget := CredentialTargetFor(AServers[0], AUserName, ADomain);
  lAccount := AccountText(AUserName, ADomain);
  if not EnsureVaultUnlocked(Format(_('Ontgrendel de wachtwoordkluis om met %d servers te verbinden.'), [Length(AServers)])) then
    Exit;
  lMissing := [];
  for lServer in AServers do
    if SameText(CredentialTargetFor(lServer, AUserName, ADomain), lTarget) then
      for lHost in FVault.MissingHosts(lTarget, FSessions.CredentialContextFor(lServer).Hosts) do
        if not Listed(lHost.Key) then
        begin
          lMissing := lMissing + [lHost];
          lFromAd := lFromAd + [lServer.Settings.AdItem.Dn <> ''];
        end;
  if Length(lMissing) = 0 then
    Exit(True);
  if not RdcSelectApprovedHosts(lAccount, lMissing, lFromAd, lApproved) then
    Exit;
  if (Length(lApproved) > 0) and not FVault.ApproveHosts(lTarget, lAccount, lApproved) then
  begin
    ReportVaultSaveFailed(lAccount);
    Exit;
  end;
  for lHost in lMissing do
    if not Listed2(lHost.Key) then
      FBatchDeclinedKeys.Add(lHost.Key);
  Result := True;
end;

procedure TfrmMain.ForgetSelectedPassword;
var
  lDomain: string;
  lUserName: string;
begin
  if (SelectedServer = nil) or not SelectedServer.ResolveLogon(lDomain, lUserName) then
    Exit;
  FVault.Delete(CredentialTargetFor(SelectedServer, lUserName, lDomain));
  sbStatus.Panels[0].Text := Format(_('Onthouden wachtwoord vergeten voor %s'), [AccountText(lUserName, lDomain)]);
end;

procedure TfrmMain.HandleRejectedPassword(AServer: TRdcServer);
const
  // discReason bij geweigerde aanmeldgegevens. ONZEKER: 2055 = aanmelding mislukt, 2567 = gebruiker onbekend
  // (de meest voorkomende); andere codes laten het onthouden wachtwoord staan.
  cRejectedReasons: array[0..1] of Integer = (2055, 2567);
var
  lReason: Integer;
  lRejected: Boolean;
  lTarget: string;
begin
  if not FStoredPasswordUsed.TryGetValue(AServer, lTarget) then
    Exit;
  case FSessions.StateOf(AServer) of
    rssLoggedIn:
      FStoredPasswordUsed.Remove(AServer); // werkte: niets meer te doen
    rssDisconnected:
      begin
        lRejected := False;
        for lReason in cRejectedReasons do
          lRejected := lRejected or (FSessions.LastDisconnectReasonOf(AServer) = lReason);
        FStoredPasswordUsed.Remove(AServer);
        if lRejected then
        begin
          FVault.Delete(lTarget);
          TRdcLog.Write(Format('%s: onthouden wachtwoord geweigerd en vergeten (%s)', [AServer.Caption, lTarget]));
          sbStatus.Panels[0].Text := Format(_('%s: aanmelding geweigerd; het onthouden wachtwoord is vergeten.'), [AServer.Caption]);
        end;
      end;
  end;
end;

procedure TfrmMain.ApplicationException(Sender: TObject; E: Exception);
begin
  ReportUnexpectedException(E);
end;

procedure TfrmMain.ReportUnexpectedException(E: Exception);
begin
  // Every exception nobody handled (also access violations in event handlers) goes into the debug log with its
  // address and stack, then the normal error dialog. Without this the log showed nothing of the error.
  TRdcLog.WriteException(E, 'onverwacht');
  Application.ShowException(E);
end;

function TfrmMain.ConfirmForgetAllPasswords: Boolean;
var
  lCount: Integer;
begin
  // Uitzetten = kluis en alle onthouden wachtwoorden wissen (na bevestiging); annuleren laat de optie aan.
  if FVault.State = rvsUnknown then
  begin
    ReportVaultUnreadable;
    Exit(False);
  end;
  lCount := FVault.Count;
  if (lCount = 0) and not FVault.IsInitialized then
    Exit(True);
  Result := MessageDlg(Format(_('Onthouden van wachtwoorden uitzetten?'#13#10#13#10'De wachtwoordkluis en %d onthouden wachtwoord(en) worden verwijderd.'), [lCount]), mtConfirmation, [mbYes, mbNo], 0) = mrYes;
  if Result and (FVault.Reset < 0) then
  begin
    ReportVaultUnreadable;
    Result := False;
  end;
end;

procedure TfrmMain.ReportVaultSaveFailed(const AWhat: string);
begin
  // No dialog: this can happen while a session connects.
  sbStatus.Panels[0].Text := Format(_('%s: opslaan in de wachtwoordkluis is mislukt.'), [AWhat]);
  TRdcLog.Write('Opslaan in de kluis mislukt: ' + AWhat);
end;

procedure TfrmMain.ReportVaultUnreadable;
begin
  MessageDlg(_('Windows Referentiebeheer kon niet worden gelezen. Er is niets gewijzigd of gewist; probeer het later opnieuw.'), mtWarning, [mbOK], 0);
end;

function TfrmMain.CreateVault: Boolean;
var
  lOld: string;
  lPassword: string;
begin
  Result := False;
  if TfrmMasterPassword.Execute(mpmCreate, _('Stel een hoofdwachtwoord in voor de wachtwoordkluis. Onthouden wachtwoorden worden daarmee versleuteld.'), lPassword, lOld) = mprOk then
  begin
    Result := FVault.Initialize(lPassword);
    if not Result then
      ReportVaultUnreadable;
  end;
  WipeString(lPassword);
  WipeString(lOld);
end;

function TfrmMain.EnsureVaultUnlocked(const AReason: string): Boolean;
var
  lOld: string;
  lOk: Boolean;
  lPassword: string;
begin
  Result := False;
  if not FAppSettings.RememberPasswords or not FVault.IsInitialized then
    Exit;
  if FVault.IsUnlocked then
    Exit(True);
  repeat
    case TfrmMasterPassword.Execute(mpmUnlock, AReason, lPassword, lOld) of
      mprOk:
        begin
          lOk := FVault.Unlock(lPassword);
          WipeString(lPassword);
          if lOk then
          begin
            UpdateVaultStatus;
            Exit(True);
          end;
          MessageDlg(_('Onjuist hoofdwachtwoord.'), mtWarning, [mbOK], 0);
        end;
      mprForgot:
        begin
          ResetVaultAfterForgotten;
          Exit(False);
        end;
    else
      Exit(False);
    end;
  until False;
end;

procedure TfrmMain.ResetVaultAfterForgotten;
begin
  // Het hoofdwachtwoord is niet te herstellen: alleen leegmaken en opnieuw beginnen.
  if MessageDlg(Format(_('Hoofdwachtwoord vergeten?'#13#10#13#10'De kluis kan niet geopend worden zonder het hoofdwachtwoord. De %d onthouden wachtwoord(en) worden verwijderd; daarna stelt u een nieuw hoofdwachtwoord in.'), [FVault.Count]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if FVault.Reset < 0 then
  begin
    ReportVaultUnreadable;
    Exit;
  end;
  if not CreateVault then
  begin
    // Geen nieuwe kluis: onthouden uitzetten, anders staat de optie aan zonder kluis.
    FAppSettings.RememberPasswords := False;
    FAppSettings.Save;
  end;
  UpdateVaultStatus;
end;

procedure TfrmMain.LockVault;
begin
  FVault.Lock;
  UpdateVaultStatus;
  sbStatus.Panels[0].Text := _('Wachtwoordkluis vergrendeld.');
end;

procedure TfrmMain.ChangeMasterPassword;
var
  lNew: string;
  lOld: string;
begin
  if TfrmMasterPassword.Execute(mpmChange, _('Wijzig het hoofdwachtwoord van de wachtwoordkluis.'), lNew, lOld) <> mprOk then
    Exit;
  try
    if FVault.ChangeMasterPassword(lOld, lNew) then
      sbStatus.Panels[0].Text := _('Hoofdwachtwoord gewijzigd; alle onthouden wachtwoorden zijn opnieuw versleuteld.')
    else
      case FVault.LastChangeResult of
        crWrongPassword:
          MessageDlg(_('Het huidige hoofdwachtwoord is onjuist; er is niets gewijzigd.'), mtWarning, [mbOK], 0);
        crInconsistent:
          MessageDlg(_('Het hoofdwachtwoord kon niet volledig worden gewijzigd en ook niet worden teruggezet. De kluis is vergrendeld; start RDCManagerX opnieuw, dan wordt de wijziging afgemaakt. Ontgrendel daarna met het nieuwe hoofdwachtwoord (lukt dat niet: het oude).'), mtError, [mbOK], 0);
      else
        MessageDlg(_('Het hoofdwachtwoord kon niet worden gewijzigd (Windows Referentiebeheer gaf een fout, of een andere RDCManagerX is bezig); er is niets gewijzigd.'), mtWarning, [mbOK], 0);
      end;
  finally
    WipeString(lNew);
    WipeString(lOld);
  end;
  UpdateVaultStatus;
end;

procedure TfrmMain.VaultTimerFired(Sender: TObject);
begin
  AutoLockVault;
end;

procedure TfrmMain.AutoLockVault;
begin
  // Automatisch vergrendelen na de ingestelde tijd zonder gebruik (0 = nooit).
  if FVault.IsUnlocked and (FAppSettings.AutoLockMinutes > 0) and (MinutesBetween(Now, FVault.LastUse) >= FAppSettings.AutoLockMinutes) then
  begin
    FVault.Lock;
    UpdateVaultStatus;
    TRdcLog.Write('Wachtwoordkluis automatisch vergrendeld');
  end;
end;

procedure TfrmMain.DropLegacyPasswords;
begin
  // Optie aan maar nog geen kluis (onthouden van voor de hoofdwachtwoord-kluis): die items wissen en de optie
  // uitzetten; de gebruiker zet hem bewust weer aan en stelt dan een hoofdwachtwoord in.
  // Only when there certainly is no vault: after a read error nothing is wiped (#83).
  if FAppSettings.RememberPasswords and (FVault.State = rvsUnknown) then
    TRdcLog.Write('Windows Referentiebeheer niet leesbaar bij het starten; kluis ongemoeid gelaten')
  else if FAppSettings.RememberPasswords and not FVault.IsInitialized then
  begin
    if FVault.Reset < 0 then
      Exit;
    FAppSettings.RememberPasswords := False;
    FAppSettings.Save;
    TRdcLog.Write('Onthouden wachtwoorden zonder kluis gewist; optie uitgezet');
  end
  else if not FAppSettings.RememberPasswords and FVault.IsInitialized then
  begin
    // Optie uit maar de kluis bestaat nog: dat kan alleen doordat een andere (oudere) sessie de instelling
    // overschreef, want uitzetten wist de kluis altijd. Optie weer aanzetten, anders zijn de geheimen onbereikbaar.
    FAppSettings.RememberPasswords := True;
    FAppSettings.Save;
    TRdcLog.Write('Kluis aanwezig terwijl "Wachtwoorden onthouden" uit stond: optie hersteld');
  end;
end;

procedure TfrmMain.UpdateVaultStatus;
begin
  actLockVault.Enabled := FVault.IsUnlocked;
end;

function TfrmMain.SelectedGroupServers: TArray<TRdcServer>;
var
  lNode: TRdcNode;
  lNodes: TList<TRdcNode>;
begin
  Result := [];
  if not (SelectedNode is TRdcGroup) then
    Exit;
  lNodes := TList<TRdcNode>.Create;
  try
    TRdcGroup(SelectedNode).CollectServers(lNodes);
    for lNode in lNodes do
      Result := Result + [TRdcServer(lNode)];
  finally
    lNodes.Free;
  end;
end;

procedure TfrmMain.ConnectSelectedGroup;
const
  cConfirmAbove = 10;
var
  lDomain: string;
  lGroup: TRdcNode;
  lIndex: Integer;
  lPane: Integer;
  lRememberUser: TRdcRememberUser;
  lServers: TArray<TRdcServer>;
  lUserName: string;
begin
  lGroup := SelectedNode;
  lServers := SelectedGroupServers;
  if Length(lServers) = 0 then
    Exit;
  if (Length(lServers) > cConfirmAbove) and (MessageDlg(Format(_('%d servers in "%s" verbinden?'), [Length(lServers), lGroup.Caption]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  // Eén keer vragen, met de aanmeldnaam van de eerste server als voorstel. Is er een onthouden wachtwoord voor dat
  // account, dan niet vragen: elke server haalt dan zelf zijn onthouden wachtwoord op (of vraagt het).
  lServers[0].ResolveLogon(lDomain, lUserName);
  FBatchUserName := lUserName;
  FBatchDomain := lDomain;
  FBatchRemember := False; // nooit standaard onthouden
  lRememberUser := ruNone;
  // Declined hosts: the normal group prompt below (one typed password for all).
  if HasRememberedPassword(lServers[0], lUserName, lDomain) and ApproveGroupHosts(lServers, lUserName, lDomain) then
  begin
    try
      for lIndex := 0 to High(lServers) do
        ConnectServer(lServers[lIndex]);
    finally
      FBatchDeclinedKeys.Clear;
    end;
    ShowActiveSession;
    Exit;
  end;
  FBatchDeclinedKeys.Clear;
  if not TfrmCredentialPrompt.Execute(Format(_('%d servers in "%s"'), [Length(lServers), lGroup.Caption]), FBatchUserName, FBatchDomain, FBatchPassword, FAppSettings.RememberPasswords, FBatchRemember, lRememberUser) then
    Exit;
  // For the group: its servers inherit it unless they have their own logon settings.
  if lRememberUser <> ruNone then
    RememberUserName(lGroup, FBatchUserName, FBatchDomain, lRememberUser);
  FBatchActive := True;
  // The typed group password is only kept during this loop: Tailscale servers must take it now, not when their
  // tunnel is ready.
  FSessions.DeferRouteCredentials := False;
  try
    // Verdelen over de vakken, te beginnen bij het actieve vak; open sessies alleen tonen.
    lPane := FPanes.ActivePane;
    for lIndex := 0 to High(lServers) do
    begin
      if FSessions.StateOf(lServers[lIndex]) = rssDisconnected then
      begin
        FPanes.SelectPane(lPane);
        lPane := (lPane + 1) mod FPanes.PaneCount;
      end;
      ConnectServer(lServers[lIndex]);
    end;
  finally
    FBatchActive := False;
    FSessions.DeferRouteCredentials := True;
    FBatchRemember := False;
    WipeString(FBatchPassword);
    WipeString(FBatchLapsPassword);
    FBatchLapsPassword := '';
    FBatchLapsKey := '';
  end;
  ShowActiveSession;
end;

{ Schaal }

procedure TfrmMain.SetTabServerScale(APercent: Integer);
begin
  // Alleen voor deze open sessie; blijvend instellen kan per server/groep in Eigenschappen > Dynamische resolutie.
  if TabMenuServer = nil then
    Exit;
  FSessions.SetDesktopScale(TabMenuServer, Cardinal(APercent));
  UpdateStatusBar;
end;

procedure TfrmMain.UpdateScaleMenu;
var
  lCurrent: Integer;
  lIndex: Integer;
begin
  lCurrent := FSessions.DesktopScaleOf(TabMenuServer);
  pmtScale.Enabled := lCurrent >= 0;
  for lIndex := 0 to pmtScale.Count - 1 do
    pmtScale.Items[lIndex].Checked := pmtScale.Items[lIndex].Tag = lCurrent;
end;

{ Losmaken }

function TfrmMain.SessionWindowOf(AServer: TRdcServer): TfrmSessionWindow;
begin
  if (AServer = nil) or not FSessionWindows.TryGetValue(AServer, Result) then
    Result := nil;
end;

procedure TfrmMain.DetachServer(AServer: TRdcServer; AFullScreen: Boolean);
var
  lArea: TRect;
  lNew: TfrmSessionWindow;
  lOld: TfrmSessionWindow;
begin
  if (AServer = nil) or (FSessions.Find(AServer) = nil) then
    Exit;
  lOld := SessionWindowOf(AServer);
  if (lOld <> nil) and (lOld.FullScreen = AFullScreen) then
  begin
    FocusDetachedSession(AServer);
    Exit;
  end;
  // Venster/volledig scherm op de monitor waar de sessie nu staat.
  if lOld <> nil then
  begin
    if AFullScreen then
      lArea := lOld.Monitor.BoundsRect
    else
      lArea := lOld.Monitor.WorkareaRect;
  end
  else if AFullScreen then
    lArea := Monitor.BoundsRect
  else
    lArea := Monitor.WorkareaRect;
  TRdcLog.Write(Format('%s: losmaken naar %s', [AServer.Caption, IfThen(AFullScreen, 'volledig scherm', 'eigen venster')]));
  lNew := TfrmSessionWindow.CreateFor(AServer, AFullScreen, lArea);
  lNew.OnActivated := SessionWindowActivated;
  lNew.OnDockRequest := SessionWindowDockRequest;
  lNew.OnFullScreenToggle := SessionWindowFullScreenToggle;
  lNew.OnHostAreaResized := SessionWindowHostResized;
  // Eerst de sessie in het (nog onzichtbare) venster zetten en op maat brengen, dan pas tonen: geen leeg
  // venster dat daarna nog verspringt.
  lNew.HandleNeeded;
  FSessions.Detach(AServer, lNew.HostParentHandle);
  FSessions.PlaceDetached(AServer, lNew.HostRect);
  FSessionWindows.AddOrSetValue(AServer, lNew);
  lNew.Show;
  // Het oude venster pas opruimen nu de host eruit is (en niet binnen zijn eigen event: Release).
  if lOld <> nil then
    lOld.Release;
  ShowActiveSession;
  FocusDetachedSession(AServer);
end;

procedure TfrmMain.DockServer(AServer: TRdcServer);
var
  lWindow: TfrmSessionWindow;
begin
  lWindow := SessionWindowOf(AServer);
  if lWindow = nil then
    Exit;
  TRdcLog.Write(Format('%s: terugzetten in het hoofdvenster', [AServer.Caption]));
  FSessions.Reattach(AServer);
  FSessionWindows.Remove(AServer);
  lWindow.OnActivated := nil;
  lWindow.OnDockRequest := nil;
  lWindow.OnFullScreenToggle := nil;
  lWindow.OnHostAreaResized := nil;
  lWindow.Release;
  ShowActiveSession;
end;

procedure TfrmMain.DockAllServers;
var
  lServer: TRdcServer;
begin
  if (FSessionWindows = nil) or (FSessions = nil) then
    Exit;
  for lServer in FSessionWindows.Keys.ToArray do
  begin
    FSessions.Reattach(lServer);
    FSessionWindows[lServer].Free;
    FSessionWindows.Remove(lServer);
  end;
end;

procedure TfrmMain.FocusDetachedSession(AServer: TRdcServer);
var
  lControl: HWND;
  lWindow: TfrmSessionWindow;
begin
  lWindow := SessionWindowOf(AServer);
  if lWindow = nil then
    Exit;
  if lWindow.WindowState = wsMinimized then
    lWindow.WindowState := wsNormal;
  lWindow.Show;
  SetForegroundWindow(lWindow.Handle);
  lControl := FSessions.ControlHandle(AServer);
  if lControl <> 0 then
    Winapi.Windows.SetFocus(lControl);
end;

procedure TfrmMain.SessionWindowActivated(ASender: TObject; AServer: TRdcServer);
var
  lControl: HWND;
begin
  // Toetsenbord naar de sessie, zodat typen direct in de remote sessie terechtkomt.
  lControl := FSessions.ControlHandle(AServer);
  if lControl <> 0 then
    Winapi.Windows.SetFocus(lControl);
end;

procedure TfrmMain.SessionWindowDockRequest(ASender: TObject; AServer: TRdcServer);
begin
  TRdcLog.Write(Format('%s: sessievenster vraagt terugzetten', [AServer.Caption]));
  DockServer(AServer);
end;

procedure TfrmMain.SessionWindowFullScreenToggle(ASender: TObject; AServer: TRdcServer);
begin
  TRdcLog.Write(Format('%s: sessievenster vraagt wissel venster/volledig scherm', [AServer.Caption]));
  DetachServer(AServer, not TfrmSessionWindow(ASender).FullScreen);
end;

procedure TfrmMain.SessionWindowHostResized(ASender: TObject; AServer: TRdcServer);
begin
  FSessions.PlaceDetached(AServer, TfrmSessionWindow(ASender).HostRect);
end;

procedure TfrmMain.DisconnectSelectedGroup;
var
  lServer: TRdcServer;
begin
  for lServer in SelectedGroupServers do
    FSessions.Disconnect(lServer);
end;

procedure TfrmMain.SessionsStateChanged(ASender: TObject; AServer: TRdcServer);
begin
  HandleRejectedPassword(AServer);
  UpdateNodeImage(AServer);
  UpdateTabImages;
  UpdateStatusBar;
  // "Connected" section: rebuilt via the queue, never inside the RDP event.
  if not FClosing then
    TThread.ForceQueue(nil, UpdateConnectedSection);
  // Normaal verbroken (gebruiker, afgemeld, server): tab sluiten. Bij een fout blijft de tab staan met de melding.
  // Niet vanuit het RDP-event zelf sluiten (de sessie wordt dan vrijgegeven); via de message queue.
  if not FClosing and FReconnectServers.Contains(AServer) then
  begin
    // "Reconnect" on an open session: keep the tab and connect again, also through the queue.
    if FSessions.StateOf(AServer) = rssDisconnected then
      TThread.ForceQueue(nil,
        procedure
        begin
          ReconnectAfterDisconnect(AServer);
        end);
  end
  else if not FClosing and FSessions.EndedNormally(AServer) and FPanes.Contains(AServer) then
    TThread.ForceQueue(nil,
      procedure
      begin
        CloseTabAfterDisconnect(AServer);
      end);
  if FClosing and (FSessions.ActiveCount = 0) then
  begin
    FForceClose := True;
    // Niet sluiten vanuit een RDP-event; via de message queue.
    TThread.ForceQueue(nil, Close);
  end;
end;

procedure TfrmMain.SessionsPendingFreed(ASender: TObject);
begin
  // A closed tab's session finished disconnecting: the active connection count changed (issue #59).
  UpdateStatusBar;
end;

procedure TfrmMain.SessionsDisplayChanged(ASender: TObject; AServer: TRdcServer);
begin
  if AServer = ActiveServer then
    UpdateStatusBar;
end;

procedure TfrmMain.UpdateActionStates;
var
  lNode: TRdcNode;
  lServer: TRdcServer;
  lState: TRdcSessionState;
  lTabServer: TRdcServer;
  lTabState: TRdcSessionState;
begin
  lNode := SelectedNode;
  lServer := SelectedServer;
  lState := FSessions.StateOf(lServer);
  actDebugLog.Checked := TRdcLog.Enabled;
  actDebugLogOpen.Enabled := TRdcLog.FileExists;
  actDebugLogClear.Enabled := actDebugLogOpen.Enabled;
  actConnect.Enabled := lServer <> nil;
  if (lServer <> nil) and (lState <> rssDisconnected) then
    actConnect.Caption := _('Tonen'#9'Enter')
  else
    actConnect.Caption := _('Verbinden'#9'Enter');
  actDisconnect.Enabled := (lServer <> nil) and (lState in [rssConnecting, rssConnected, rssLoggedIn]);
  actNewServer.Enabled := TargetGroup <> nil;
  actNewGroup.Enabled := TargetGroup <> nil;
  actImportPutty.Enabled := TargetGroup <> nil;
  actDuplicateServer.Enabled := (lServer <> nil) and (lServer.Parent <> nil);
  actRename.Enabled := (lNode <> nil) and (SelectedShortcut = nil);
  actFavorite.Enabled := lServer <> nil;
  actOpenInWindowsTerminal.Visible := (lServer <> nil) and lServer.Settings.Protocol.IsTerminal;
  actOpenInWindowsTerminal.Enabled := actOpenInWindowsTerminal.Visible;
  actForgetPassword.Visible := FAppSettings.RememberPasswords;
  actForgetPassword.Enabled := FAppSettings.RememberPasswords and (lServer <> nil);
  actLockVault.Visible := FAppSettings.RememberPasswords;
  actLockVault.Enabled := FVault.IsUnlocked;
  actChangeMasterPassword.Visible := FAppSettings.RememberPasswords;
  actChangeMasterPassword.Enabled := FAppSettings.RememberPasswords and FVault.IsInitialized;
  actConnectGroup.Enabled := lNode is TRdcGroup;
  actAdRefresh.Enabled := AdRootOf(lNode) <> nil;
  actDisconnectGroup.Enabled := lNode is TRdcGroup;
  if FShortcuts.IsFavorite(lServer) then
    actFavorite.Caption := _('Uit favorieten verwijderen')
  else
    actFavorite.Caption := _('Aan favorieten toevoegen');
  // An entry under "Connected" is the server itself: Delete would remove it from the file.
  actDelete.Enabled := (lNode <> nil) and not (lNode is TRdcFile) and ((SelectedShortcut = nil) or (SelectedShortcut.Kind in [tskFavorite, tskRecent]));
  if (SelectedShortcut <> nil) and (SelectedShortcut.Kind = tskFavorite) then
    actDelete.Caption := _('Uit favorieten verwijderen'#9'Del')
  else if (SelectedShortcut <> nil) and (SelectedShortcut.Kind = tskRecent) then
    actDelete.Caption := _('Uit recent verwijderen'#9'Del')
  else
    actDelete.Caption := _('Verwijderen'#9'Del');
  actProperties.Enabled := lNode <> nil;
  actSave.Enabled := SelectedFile <> nil;
  actSaveAs.Enabled := SelectedFile <> nil;
  actCloseFile.Enabled := SelectedFile <> nil;
  actProfiles.Enabled := SelectedFile <> nil;
  actTailnets.Enabled := SelectedFile <> nil;
  actGateways.Enabled := SelectedFile <> nil;
  actWireGuards.Enabled := SelectedFile <> nil;
  actSshJumps.Enabled := SelectedFile <> nil;
  actWakeOnLan.Enabled := (lServer <> nil) and not lServer.Settings.Host.Inherit;
  actSaveAll.Enabled := FFiles.Count > 0;

  lTabServer := TabMenuServer;
  lTabState := FSessions.StateOf(lTabServer);
  actTabReconnect.Enabled := (lTabServer <> nil) and (lTabState <> rssDisconnecting);
  actTabDisconnect.Enabled := (lTabServer <> nil) and (lTabState in [rssConnecting, rssConnected, rssLoggedIn]);
  actTabClose.Enabled := lTabServer <> nil;
  actTabMoveToOtherPane.Enabled := (lTabServer <> nil) and FPanes.IsSplit;
  actTabDetach.Enabled := (lTabServer <> nil) and (FSessions.Find(lTabServer) <> nil) and ((SessionWindowOf(lTabServer) = nil) or SessionWindowOf(lTabServer).FullScreen);
  actTabFullScreen.Enabled := (lTabServer <> nil) and (FSessions.Find(lTabServer) <> nil) and ((SessionWindowOf(lTabServer) = nil) or not SessionWindowOf(lTabServer).FullScreen);
  actTabDock.Enabled := SessionWindowOf(lTabServer) <> nil;
  UpdateGridActions;
  actThemeSystem.Checked := UiThemeFromName(FAppSettings.Theme) = TUiTheme.System;
  actThemeLight.Checked := UiThemeFromName(FAppSettings.Theme) = TUiTheme.Light;
  actThemeDark.Checked := UiThemeFromName(FAppSettings.Theme) = TUiTheme.Dark;
end;

function TfrmMain.AppVersionText: string;
begin
  Result := AppVersionNumber;
  if Result <> '' then
    Result := Format(_('versie %s'), [Result]);
end;

function TfrmMain.AppVersionNumber: string;
var
  lHandle: DWORD;
  lInfo: Pointer;
  lFixed: PVSFixedFileInfo;
  lFixedSize: UINT;
  lSize: DWORD;
begin
  // Versie uit de versie-informatie van de exe (Project > Options > Version Info).
  Result := '';
  lSize := GetFileVersionInfoSize(PChar(ParamStr(0)), lHandle);
  if lSize = 0 then
    Exit;
  GetMem(lInfo, lSize);
  try
    if GetFileVersionInfo(PChar(ParamStr(0)), 0, lSize, lInfo) and VerQueryValue(lInfo, '\', Pointer(lFixed), lFixedSize) then
      // Versieschema yyyy.mm.dd.xxx (xxx = buildnummer van die dag), zie Tools\NextVersion.ps1.
      Result := Format('%d.%.2d.%.2d.%.3d', [HiWord(lFixed.dwFileVersionMS), LoWord(lFixed.dwFileVersionMS), HiWord(lFixed.dwFileVersionLS), LoWord(lFixed.dwFileVersionLS)]);
  finally
    FreeMem(lInfo);
  end;
end;

procedure TfrmMain.LayoutStatusBar;
var
  lFixed: Integer;
  lIndex: Integer;
begin
  // Versie helemaal rechts: het paneel met de schermgegevens vult de ruimte ertussen.
  if sbStatus.Panels.Count < 4 then
    Exit;
  // Ruim meten: de statusbalk tekent met het systeemlettertype, dat vóór het tonen nog niet op de monitor-DPI staat.
  sbStatus.Canvas.Font := sbStatus.Font;
  sbStatus.Panels[3].Width := Max(Round(sbStatus.Canvas.TextWidth(sbStatus.Panels[3].Text) * 1.25), MulDiv(90, CurrentPPI, 96)) + MulDiv(32, CurrentPPI, 96);
  lFixed := 0;
  for lIndex := 0 to sbStatus.Panels.Count - 1 do
    if lIndex <> 1 then
      Inc(lFixed, sbStatus.Panels[lIndex].Width);
  sbStatus.Panels[1].Width := Max(MulDiv(100, CurrentPPI, 96), sbStatus.ClientWidth - lFixed);
end;

procedure TfrmMain.UpdateStatusBar;
var
  lDynamic: string;
  lInfo: TRdpDisplayInfo;
  lServer: TRdcServer;
  lSession: TRdcSession;
begin
  lServer := ActiveServer;
  lSession := FSessions.Find(lServer);
  if (lSession <> nil) and not (lSession is TRdpSession) then
  begin
    sbStatus.Panels[0].Text := Format('%s: %s', [lServer.Caption, RdcSessionStateText(lSession.State)]);
    sbStatus.Panels[1].Text := '';
  end
  else if lSession <> nil then
  begin
    lInfo := TRdpSession(lSession).DisplayInfo;
    sbStatus.Panels[0].Text := Format('%s: %s', [lServer.Caption, RdcSessionStateText(lSession.State)]);
    // Dynamische resolutie alleen tonen in de modus "dynamisch"; anders de gekozen weergavemodus.
    if lInfo.SizeMode = rsmDynamic then
      lDynamic := Format(_('dynamisch: %s'), [RdpDynamicSupportText(lInfo.DynamicSupport)])
    else
      lDynamic := Format(_('weergave: %s'), [RdpSizeModeText(lInfo.SizeMode)]);
    sbStatus.Panels[1].Text := Format(_('Paneel %dx%d · Remote %dx%d · schaal %d%% · %s'), [lInfo.HostWidth, lInfo.HostHeight, lInfo.RemoteWidth, lInfo.RemoteHeight, lInfo.SentDesktopScale, lDynamic]);
  end
  else
  begin
    sbStatus.Panels[0].Text := '';
    sbStatus.Panels[1].Text := '';
  end;
  sbStatus.Panels[2].Text := Format(_('%d actieve verbinding(en)'), [FSessions.ActiveCount]);
end;

end.
