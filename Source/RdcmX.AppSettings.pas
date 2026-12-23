unit RdcmX.AppSettings;

(*
  App-instellingen per gebruiker: %APPDATA%\RDCManagerX\settings.json.
  - Recente bestanden en de bij afsluiten geopende bestanden (worden bij start hersteld).
  - Vensterpositie/-grootte, gemaximaliseerd en splitter per monitorconfiguratie (sleutel: aantal monitoren
    + hun posities/afmetingen/DPI). Is er voor de huidige configuratie niets bewaard, dan geldt de laatst
    gebruikte layout (de aanroeper controleert of die zichtbaar is).
  - Favorieten (per bestand) en recent verbonden servers: client-instellingen, niet in het bestand. Bewaard als
    bestandsnaam + pad (formaat van <favorites>, met #n bij dubbele namen).
  - Weergave: raster van het sessiegebied (gridColumns/gridRows, columnRatios/rowRatios) en het thema (theme).
    Oude instellingen splitMode/splitRatio (vóór het vrije raster) worden bij het laden omgezet.

  Opslaan schrijft ALLEEN wat in deze sessie veranderd is (gebruikerswens): bij Load wordt per sleutel de waarde
  onthouden; Save leest het bestand opnieuw in en vervangt alleen de sleutels die sindsdien in deze sessie zijn
  gewijzigd (layouts per monitorconfiguratie). Zo overschrijft een tweede, oudere sessie bij afsluiten niet wat een
  andere sessie intussen heeft ingesteld (bijv. "Wachtwoorden onthouden"). Niets veranderd = niets schrijven.
  Onbekende sleutels in het bestand blijven staan.
*)

interface

uses
  System.Classes, System.Generics.Collections, System.JSON, System.SysUtils;

type
  /// <summary>slsUnreadable: the file exists but could not be read (locked, no access); slsDamaged: it is no valid
  /// JSON.</summary>
  TRdcSettingsLoadState = (slsMissing, slsLoaded, slsUnreadable, slsDamaged);

  TRdcWindowLayout = record
    Valid: Boolean;
    /// <summary>Normale (niet-gemaximaliseerde) positie in fysieke pixels (werkgebied-coördinaten, zoals WINDOWPLACEMENT).</summary>
    Left: Integer;
    Top: Integer;
    Width: Integer;
    Height: Integer;
    Maximized: Boolean;
    /// <summary>Breedte van de boom in 96-DPI-eenheden.</summary>
    TreeWidth: Integer;
  end;

  /// <summary>Verwijzing naar een server: bestand + pad zoals in &lt;favorites&gt; (TRdcNode.Path(True)).</summary>
  TRdcStoredShortcut = record
    FileName: string;
    Path: string;
  end;

  /// <summary>User name and domain stored only on this PC for a server, group or file (issue #66): file + path as
  /// in &lt;favorites&gt; (TRdcNode.Path(True)) and the logon (user, DOMAIN\user or UPN).</summary>
  TRdcStoredLocalLogon = record
    FileName: string;
    Path: string;
    Logon: string;
  end;

  TRdcAppSettings = class
  private
    FFavorites: TArray<TRdcStoredShortcut>;
    FLocalLogons: TArray<TRdcStoredLocalLogon>;
    FRecentServers: TArray<TRdcStoredShortcut>;
    FRecentServerCount: Integer;
    FAutoSave: Boolean;
    FRememberPasswords: Boolean;
    FAutoLockMinutes: Integer;
    FPingIntervalSec: Integer;
    FCheckForUpdates: Boolean;
    FSearchShowsShortcuts: Boolean;
    FTerminalCopyOnSelect: Boolean;
    FLastUpdateCheck: string;
    FAnnouncedVersion: string;
    FDebugLog: Boolean;
    FFileName: string;
    FOpenFiles: TStringList;
    FRecentFiles: TStringList;
    FLayouts: TDictionary<string, TRdcWindowLayout>;
    FLastLayoutKey: string;
    FGridColumns: Integer;
    FGridRows: Integer;
    FColumnRatios: TArray<Double>;
    FRowRatios: TArray<Double>;
    FTheme: string;
    FLanguage: string;
    FTailnetHostNameMatch: TStringList;
    FTailnetAllowShared: TStringList;
    FAcceptedRedirections: TStringList;
    FAdApprovals: TStringList;
    FShellCommandApprovals: TStringList;
    FLocalProfiles: TStringList;
    FLoadState: TRdcSettingsLoadState;
    FSnapshot: TDictionary<string, string>; // sleutel -> JSON zoals bij laden/laatste opslaan
    procedure MigrateSplitMode(const ASplitMode: string; ASplitRatio: Double);
    function BuildJson: TJSONObject;
    procedure TakeSnapshot;
    function ReadDisk(out ARoot: TJSONObject): TRdcSettingsLoadState;
    procedure KeepDamagedFile;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Load;
    /// <summary>Schrijft alleen de instellingen die sinds Load (of de vorige Save) in deze sessie veranderd zijn,
    /// in het bestand zoals het nu op schijf staat. Niets veranderd: niets schrijven.
    /// A file that could not be read is never overwritten; a damaged one is first copied to .damaged (#81).</summary>
    procedure Save;
    procedure AddRecent(const AFileName: string);
    /// <summary>Layout voor deze monitorconfiguratie, anders de laatst gebruikte (Valid = False als er niets is).</summary>
    function GetLayout(const AMonitorKey: string): TRdcWindowLayout;
    procedure SetLayout(const AMonitorKey: string; const ALayout: TRdcWindowLayout);
    /// <summary>Pad van settings.json (instelbaar voor tests).</summary>
    property FileName: string read FFileName write FFileName;
    /// <summary>Outcome of Load.</summary>
    property LoadState: TRdcSettingsLoadState read FLoadState;
    property OpenFiles: TStringList read FOpenFiles;
    property RecentFiles: TStringList read FRecentFiles;
    /// <summary>Raster van sessievakken: kolommen x rijen.</summary>
    property GridColumns: Integer read FGridColumns write FGridColumns;
    property GridRows: Integer read FGridRows write FGridRows;
    /// <summary>Breedte-aandeel per kolom / hoogte-aandeel per rij (leeg = gelijk verdeeld).</summary>
    property ColumnRatios: TArray<Double> read FColumnRatios write FColumnRatios;
    property RowRatios: TArray<Double> read FRowRatios write FRowRatios;
    /// <summary>'system', 'light' of 'dark'.</summary>
    property Theme: string read FTheme write FTheme;
    /// <summary>UI language: 'system' (follows the Windows display language), 'en' or 'nl'. Applied at startup.</summary>
    property Language: string read FLanguage write FLanguage;
    /// <summary>Favoriete servers (van alle bestanden; per bestand te herkennen aan FileName).</summary>
    property Favorites: TArray<TRdcStoredShortcut> read FFavorites write FFavorites;
    /// <summary>User name and domain only on this PC per server, group or file (issue #66). Saved as the array
    /// "localLogons".</summary>
    property LocalLogons: TArray<TRdcStoredLocalLogon> read FLocalLogons write FLocalLogons;
    /// <summary>Laatst verbonden servers, nieuwste eerst.</summary>
    property RecentServers: TArray<TRdcStoredShortcut> read FRecentServers write FRecentServers;
    /// <summary>Hoeveel recent verbonden servers bovenaan de boom staan (Opties).</summary>
    property RecentServerCount: Integer read FRecentServerCount write FRecentServerCount;
    /// <summary>Wijzigingen in bestanden automatisch opslaan (Opties); anders vragen bij sluiten.</summary>
    property AutoSave: Boolean read FAutoSave write FAutoSave;
    /// <summary>Wachtwoorden onthouden in Windows Referentiebeheer (Opties; standaard uit). De wachtwoorden zelf staan
    /// nooit in dit bestand.</summary>
    property RememberPasswords: Boolean read FRememberPasswords write FRememberPasswords;
    /// <summary>Wachtwoordkluis vergrendelen na zoveel minuten zonder gebruik; 0 = nooit.</summary>
    property AutoLockMinutes: Integer read FAutoLockMinutes write FAutoLockMinutes;
    /// <summary>Bereikbaarheid (ping) controleren elke zoveel seconden (Opties; 5..3600, standaard 30).</summary>
    property PingIntervalSec: Integer read FPingIntervalSec write FPingIntervalSec;
    /// <summary>Once a day at startup ask GitHub for the latest release (Options; on by default).</summary>
    property CheckForUpdates: Boolean read FCheckForUpdates write FCheckForUpdates;
    /// <summary>While searching, show the Connected, Recent and Favorites sections in full, not filtered by the
    /// search text (Options; on by default). Off: the sections are hidden while searching.</summary>
    property SearchShowsShortcuts: Boolean read FSearchShowsShortcuts write FSearchShowsShortcuts;
    /// <summary>Terminal tabs copy a mouse selection at once, like PuTTY (Options; off by default).</summary>
    property TerminalCopyOnSelect: Boolean read FTerminalCopyOnSelect write FTerminalCopyOnSelect;
    /// <summary>Date (yyyy-mm-dd) of the last successful update check.</summary>
    property LastUpdateCheck: string read FLastUpdateCheck write FLastUpdateCheck;
    /// <summary>Newer version the user was already told about at startup (asked once per version).</summary>
    property AnnouncedVersion: string read FAnnouncedVersion write FAnnouncedVersion;
    /// <summary>Write %LOCALAPPDATA%\RDCManagerX\debug.log (Help > Debuglog; /debuglog turns it on for one run only).</summary>
    property DebugLog: Boolean read FDebugLog write FDebugLog;
    /// <summary>Tailnets (TRdcPasswordVault.TailnetBindingKey) whose targets may also match the host name a device
    /// chose itself / devices shared in from another tailnet. Client-side on purpose: a file cannot loosen this.</summary>
    property TailnetHostNameMatch: TStringList read FTailnetHostNameMatch;
    property TailnetAllowShared: TStringList read FTailnetAllowShared;
    /// <summary>Fingerprints (RdcRedirectionFingerprint) of redirection warnings already shown or of files saved by
    /// the user; newest last.</summary>
    property AcceptedRedirections: TStringList read FAcceptedRedirections;
    /// <summary>Domain controller + OU combinations the user allowed to be queried (RdcAdApprovalKey).</summary>
    property AdApprovals: TStringList read FAdApprovals;
    /// <summary>Start commands of local shells the user approved on this PC (RdcShellApprovalKey), newest last.</summary>
    property ShellCommandApprovals: TStringList read FShellCommandApprovals;
    /// <summary>Local credential profiles (RDCMan scope="Local"), name=logon (user, DOMAIN\user or UPN). Per user,
    /// never in a file: a shared file only names the profile (issue #4). Saved as the object "localProfiles".</summary>
    property LocalProfiles: TStringList read FLocalProfiles;
    /// <summary>Adds an approval key (keeps the newest cMaxAcceptedRedirections).</summary>
    procedure ApproveShellCommand(const AKey: string);
    /// <summary>Adds a fingerprint (keeps the newest cMaxAcceptedRedirections).</summary>
    procedure AcceptRedirections(const AFingerprint: string);
  end;

/// <summary>The setting debugLog, read once at startup in the dpr (before the first window, like the theme).</summary>
function RdcStartupDebugLog: Boolean;

const
  cMaxRecentFiles = 10;
  cMaxAcceptedRedirections = 200;
  cAppFolder = 'RDCManagerX';

implementation

uses
  System.IOUtils, System.Math,
  mvr.Core.Files,
  RdcmX.Log;

const
  cLayoutsKey = 'layouts';

constructor TRdcAppSettings.Create;
begin
  inherited Create;
  FOpenFiles := TStringList.Create;
  FRecentFiles := TStringList.Create;
  FTailnetHostNameMatch := TStringList.Create;
  FTailnetHostNameMatch.CaseSensitive := False;
  FTailnetAllowShared := TStringList.Create;
  FTailnetAllowShared.CaseSensitive := False;
  FAcceptedRedirections := TStringList.Create;
  FAcceptedRedirections.CaseSensitive := False;
  FAdApprovals := TStringList.Create;
  FAdApprovals.CaseSensitive := False;
  FShellCommandApprovals := TStringList.Create;
  FShellCommandApprovals.CaseSensitive := False;
  FLocalProfiles := TStringList.Create;
  FLocalProfiles.CaseSensitive := False;
  FLayouts := TDictionary<string, TRdcWindowLayout>.Create;
  FSnapshot := TDictionary<string, string>.Create;
  FGridColumns := 1;
  FGridRows := 1;
  FTheme := 'system';
  FLanguage := 'system';
  FRecentServerCount := 5;
  FAutoLockMinutes := 15;
  FPingIntervalSec := 30;
  FCheckForUpdates := True;
  FSearchShowsShortcuts := True;
  FFileName := TPath.Combine(TPath.Combine(GetEnvironmentVariable('APPDATA'), cAppFolder), 'settings.json');
end;

destructor TRdcAppSettings.Destroy;
begin
  FSnapshot.Free;
  FLayouts.Free;
  FRecentFiles.Free;
  FOpenFiles.Free;
  FTailnetHostNameMatch.Free;
  FTailnetAllowShared.Free;
  FAcceptedRedirections.Free;
  FAdApprovals.Free;
  FShellCommandApprovals.Free;
  FLocalProfiles.Free;
  inherited Destroy;
end;

procedure ReadList(ARoot: TJSONObject; const AKey: string; AList: TStringList);
var
  lItem: TJSONValue;
  lValue: TJSONValue;
begin
  AList.Clear;
  lValue := ARoot.GetValue(AKey);
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      AList.Add(lItem.Value);
end;

function ReadRatios(ARoot: TJSONObject; const AKey: string): TArray<Double>;
var
  lItem: TJSONValue;
  lValue: TJSONValue;
begin
  Result := [];
  lValue := ARoot.GetValue(AKey);
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if lItem is TJSONNumber then
        Result := Result + [TJSONNumber(lItem).AsDouble];
end;

function WriteRatios(const ARatios: TArray<Double>): TJSONArray;
var
  lRatio: Double;
begin
  Result := TJSONArray.Create;
  for lRatio in ARatios do
    Result.AddElement(TJSONNumber.Create(lRatio));
end;

function ReadShortcuts(ARoot: TJSONObject; const AKey: string): TArray<TRdcStoredShortcut>;
var
  lItem: TJSONValue;
  lShortcut: TRdcStoredShortcut;
  lValue: TJSONValue;
begin
  Result := [];
  lValue := ARoot.GetValue(AKey);
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if lItem is TJSONObject then
      begin
        lShortcut.FileName := TJSONObject(lItem).GetValue<string>('file', '');
        lShortcut.Path := TJSONObject(lItem).GetValue<string>('path', '');
        if lShortcut.Path <> '' then
          Result := Result + [lShortcut];
      end;
end;

function WriteShortcuts(const AShortcuts: TArray<TRdcStoredShortcut>): TJSONArray;
var
  lItem: TJSONObject;
  lShortcut: TRdcStoredShortcut;
begin
  Result := TJSONArray.Create;
  for lShortcut in AShortcuts do
  begin
    lItem := TJSONObject.Create;
    lItem.AddPair('file', lShortcut.FileName);
    lItem.AddPair('path', lShortcut.Path);
    Result.AddElement(lItem);
  end;
end;

function ReadLocalLogons(ARoot: TJSONObject): TArray<TRdcStoredLocalLogon>;
var
  lItem: TJSONValue;
  lLogon: TRdcStoredLocalLogon;
  lValue: TJSONValue;
begin
  Result := [];
  lValue := ARoot.GetValue('localLogons');
  if lValue is TJSONArray then
    for lItem in TJSONArray(lValue) do
      if lItem is TJSONObject then
      begin
        lLogon.FileName := TJSONObject(lItem).GetValue<string>('file', '');
        lLogon.Path := TJSONObject(lItem).GetValue<string>('path', '');
        lLogon.Logon := Trim(TJSONObject(lItem).GetValue<string>('logon', ''));
        if (lLogon.FileName <> '') and (lLogon.Path <> '') and (lLogon.Logon <> '') then
          Result := Result + [lLogon];
      end;
end;

function WriteLocalLogons(const ALogons: TArray<TRdcStoredLocalLogon>): TJSONArray;
var
  lItem: TJSONObject;
  lLogon: TRdcStoredLocalLogon;
begin
  Result := TJSONArray.Create;
  for lLogon in ALogons do
  begin
    lItem := TJSONObject.Create;
    lItem.AddPair('file', lLogon.FileName);
    lItem.AddPair('path', lLogon.Path);
    lItem.AddPair('logon', lLogon.Logon);
    Result.AddElement(lItem);
  end;
end;

function WriteList(AList: TStringList): TJSONArray;
var
  lItem: string;
begin
  Result := TJSONArray.Create;
  for lItem in AList do
    Result.Add(lItem);
end;

function TRdcAppSettings.ReadDisk(out ARoot: TJSONObject): TRdcSettingsLoadState;
const
  cAttempts = 5;
  cPauseMs = 100;
var
  lAttempt: Integer;
  lBytes: TBytes;
  lOffset: Integer;
  lValue: TJSONValue;
begin
  ARoot := nil;
  if not TFile.Exists(FFileName) then
    Exit(slsMissing);
  // Another instance, a backup or a virus scanner can hold the file for a moment.
  lAttempt := 1;
  while True do
    try
      lBytes := TFile.ReadAllBytes(FFileName);
      Break;
    except
      on E: Exception do
      begin
        if lAttempt >= cAttempts then
        begin
          TRdcLog.WriteException(E, 'settings.json lezen');
          Exit(slsUnreadable);
        end;
        Inc(lAttempt);
        Sleep(cPauseMs);
      end;
    end;
  lValue := nil;
  try
    lOffset := 0;
    if (Length(lBytes) >= 3) and (lBytes[0] = $EF) and (lBytes[1] = $BB) and (lBytes[2] = $BF) then
      lOffset := 3;
    lValue := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(lBytes, lOffset, Length(lBytes) - lOffset));
  except
    on E: Exception do
      TRdcLog.WriteException(E, 'settings.json ontleden'); // no valid UTF-8
  end;
  if lValue is TJSONObject then
  begin
    ARoot := TJSONObject(lValue);
    Exit(slsLoaded);
  end;
  lValue.Free;
  TRdcLog.Write('settings.json is beschadigd');
  Result := slsDamaged;
end;

procedure TRdcAppSettings.KeepDamagedFile;
var
  lNumber: Integer;
  lTarget: string;
begin
  lTarget := FFileName + '.damaged';
  lNumber := 1;
  while TFile.Exists(lTarget) do
  begin
    Inc(lNumber);
    lTarget := FFileName + '.damaged' + IntToStr(lNumber);
  end;
  TFile.Copy(FFileName, lTarget, False);
end;

procedure TRdcAppSettings.Load;
var
  lLayout: TRdcWindowLayout;
  lLayoutObject: TJSONObject;
  lPair: TJSONPair;
  lRoot: TJSONObject;
  lValue: TJSONValue;
begin
  FLoadState := ReadDisk(lRoot);
  if FLoadState <> slsLoaded then
  begin
    TakeSnapshot;
    Exit;
  end;
  try
    try
      begin
        ReadList(lRoot, 'recentFiles', FRecentFiles);
        ReadList(lRoot, 'openFiles', FOpenFiles);
        ReadList(lRoot, 'tailnetHostNameMatch', FTailnetHostNameMatch);
        ReadList(lRoot, 'tailnetAllowShared', FTailnetAllowShared);
        ReadList(lRoot, 'acceptedRedirections', FAcceptedRedirections);
        ReadList(lRoot, 'adApprovals', FAdApprovals);
        ReadList(lRoot, 'shellCommandApprovals', FShellCommandApprovals);
        FLocalProfiles.Clear;
        lValue := lRoot.GetValue('localProfiles');
        if lValue is TJSONObject then
          for lPair in TJSONObject(lValue) do
            if (lPair.JsonValue is TJSONString) and (lPair.JsonString.Value <> '') and (Pos('=', lPair.JsonString.Value) = 0) then
              FLocalProfiles.Values[lPair.JsonString.Value] := lPair.JsonValue.Value;
        FLastLayoutKey := lRoot.GetValue<string>('lastLayout', '');
        if lRoot.GetValue('gridColumns') <> nil then
        begin
          FGridColumns := lRoot.GetValue<Integer>('gridColumns', 1);
          FGridRows := lRoot.GetValue<Integer>('gridRows', 1);
          FColumnRatios := ReadRatios(lRoot, 'columnRatios');
          FRowRatios := ReadRatios(lRoot, 'rowRatios');
        end
        else
          MigrateSplitMode(lRoot.GetValue<string>('splitMode', 'none'), lRoot.GetValue<Double>('splitRatio', 0.5));
        FTheme := lRoot.GetValue<string>('theme', FTheme);
        FLanguage := lRoot.GetValue<string>('language', FLanguage);
        FFavorites := ReadShortcuts(lRoot, 'favorites');
        FRecentServers := ReadShortcuts(lRoot, 'recentServers');
        FLocalLogons := ReadLocalLogons(lRoot);
        FRecentServerCount := lRoot.GetValue<Integer>('recentServerCount', FRecentServerCount);
        FAutoSave := lRoot.GetValue<Boolean>('autoSave', FAutoSave);
        FRememberPasswords := lRoot.GetValue<Boolean>('rememberPasswords', FRememberPasswords);
        FAutoLockMinutes := EnsureRange(lRoot.GetValue<Integer>('autoLockMinutes', FAutoLockMinutes), 0, 1440);
        FPingIntervalSec := EnsureRange(lRoot.GetValue<Integer>('pingIntervalSec', FPingIntervalSec), 5, 3600);
        FCheckForUpdates := lRoot.GetValue<Boolean>('checkForUpdates', FCheckForUpdates);
        FSearchShowsShortcuts := lRoot.GetValue<Boolean>('searchShowsShortcuts', FSearchShowsShortcuts);
        FTerminalCopyOnSelect := lRoot.GetValue<Boolean>('terminalCopyOnSelect', FTerminalCopyOnSelect);
        FLastUpdateCheck := lRoot.GetValue<string>('lastUpdateCheck', FLastUpdateCheck);
        FAnnouncedVersion := lRoot.GetValue<string>('announcedVersion', FAnnouncedVersion);
        FDebugLog := lRoot.GetValue<Boolean>('debugLog', FDebugLog);
        lValue := lRoot.GetValue('layouts');
        if lValue is TJSONObject then
          for lPair in TJSONObject(lValue) do
            if lPair.JsonValue is TJSONObject then
            begin
              lLayoutObject := TJSONObject(lPair.JsonValue);
              lLayout.Valid := True;
              lLayout.Left := lLayoutObject.GetValue<Integer>('left', 0);
              lLayout.Top := lLayoutObject.GetValue<Integer>('top', 0);
              lLayout.Width := lLayoutObject.GetValue<Integer>('width', 0);
              lLayout.Height := lLayoutObject.GetValue<Integer>('height', 0);
              lLayout.Maximized := lLayoutObject.GetValue<Boolean>('maximized', False);
              lLayout.TreeWidth := lLayoutObject.GetValue<Integer>('treeWidth', 0);
              FLayouts.AddOrSetValue(lPair.JsonString.Value, lLayout);
            end;
      end;
    finally
      lRoot.Free;
    end;
  except
    // Een onverwachte waarde: met de standaardwaarden voor de rest verder.
    on E: Exception do
      TRdcLog.WriteException(E, 'settings.json laden');
  end;
  TakeSnapshot;
end;

procedure TRdcAppSettings.TakeSnapshot;
var
  lCurrent: TJSONObject;
  lPair: TJSONPair;
  lSub: TJSONPair;
begin
  FSnapshot.Clear;
  lCurrent := BuildJson;
  try
    for lPair in lCurrent do
      if (lPair.JsonString.Value = cLayoutsKey) and (lPair.JsonValue is TJSONObject) then
      begin
        for lSub in TJSONObject(lPair.JsonValue) do
          FSnapshot.AddOrSetValue(cLayoutsKey + '/' + lSub.JsonString.Value, lSub.JsonValue.ToJSON);
      end
      else
        FSnapshot.AddOrSetValue(lPair.JsonString.Value, lPair.JsonValue.ToJSON);
  finally
    lCurrent.Free;
  end;
end;

procedure TRdcAppSettings.Save;

  function Changed(const AKey: string; AValue: TJSONValue): Boolean;
  var
    lOld: string;
  begin
    Result := not FSnapshot.TryGetValue(AKey, lOld) or (lOld <> AValue.ToJSON);
  end;

var
  lAnyChange: Boolean;
  lDiskState: TRdcSettingsLoadState;
  lCurrent: TJSONObject;
  lDisk: TJSONObject;
  lDiskLayouts: TJSONObject;
  lDiskValue: TJSONValue;
  lPair: TJSONPair;
  lSub: TJSONPair;
begin
  lCurrent := BuildJson;
  lDisk := nil;
  try
    // Wat staat er nu op schijf (een andere sessie kan intussen hebben opgeslagen)?
    // Not read at startup: this session runs on default values and must not write lists that miss everything. Not
    // readable now: the changes stay pending for the next Save.
    if FLoadState = slsUnreadable then
      Exit;
    lDiskState := ReadDisk(lDisk);
    if lDiskState = slsUnreadable then
      Exit;
    // Gone or damaged since it was loaded: what this session knows is all there is, so write everything.
    if (lDiskState <> slsLoaded) and (FLoadState = slsLoaded) then
      FSnapshot.Clear;
    if lDisk = nil then
      lDisk := TJSONObject.Create;

    // Alleen gewijzigde sleutels overnemen in de versie van schijf.
    lAnyChange := False;
    for lPair in lCurrent do
    begin
      if (lPair.JsonString.Value = cLayoutsKey) and (lPair.JsonValue is TJSONObject) then
      begin
        lDiskValue := lDisk.GetValue(cLayoutsKey);
        if not (lDiskValue is TJSONObject) then
        begin
          lDisk.RemovePair(cLayoutsKey).Free;
          lDiskLayouts := TJSONObject.Create;
          lDisk.AddPair(cLayoutsKey, lDiskLayouts);
        end
        else
          lDiskLayouts := TJSONObject(lDiskValue);
        for lSub in TJSONObject(lPair.JsonValue) do
          if Changed(cLayoutsKey + '/' + lSub.JsonString.Value, lSub.JsonValue) then
          begin
            lDiskLayouts.RemovePair(lSub.JsonString.Value).Free;
            lDiskLayouts.AddPair(lSub.JsonString.Value, TJSONValue(lSub.JsonValue.Clone));
            lAnyChange := True;
          end;
      end
      else if Changed(lPair.JsonString.Value, lPair.JsonValue) then
      begin
        lDisk.RemovePair(lPair.JsonString.Value).Free;
        lDisk.AddPair(lPair.JsonString.Value, TJSONValue(lPair.JsonValue.Clone));
        lAnyChange := True;
      end;
    end;
    if not lAnyChange then
      Exit;

    try
      // Atomic: a temp file first, then replaced (creates the folder when needed).
      if lDiskState = slsDamaged then
        KeepDamagedFile;
      TAtomicFile.WriteText(FFileName, lDisk.Format(2));
      TakeSnapshot;
      FLoadState := slsLoaded;
    except
      // Instellingen niet kunnen schrijven is geen reden om de app te laten falen.
      on E: Exception do
        TRdcLog.WriteException(E, 'settings.json schrijven');
    end;
  finally
    lDisk.Free;
    lCurrent.Free;
  end;
end;

function TRdcAppSettings.BuildJson: TJSONObject;
var
  lIndex: Integer;
  lProfiles: TJSONObject;
  lLayoutObject: TJSONObject;
  lLayouts: TJSONObject;
  lPair: TPair<string, TRdcWindowLayout>;
  lRoot: TJSONObject;
begin
  lRoot := TJSONObject.Create;
  try
    lRoot.AddPair('recentFiles', WriteList(FRecentFiles));
    lRoot.AddPair('openFiles', WriteList(FOpenFiles));
    lRoot.AddPair('tailnetHostNameMatch', WriteList(FTailnetHostNameMatch));
    lRoot.AddPair('tailnetAllowShared', WriteList(FTailnetAllowShared));
    lRoot.AddPair('acceptedRedirections', WriteList(FAcceptedRedirections));
    lRoot.AddPair('adApprovals', WriteList(FAdApprovals));
    lRoot.AddPair('shellCommandApprovals', WriteList(FShellCommandApprovals));
    lProfiles := TJSONObject.Create;
    for lIndex := 0 to FLocalProfiles.Count - 1 do
      lProfiles.AddPair(FLocalProfiles.Names[lIndex], FLocalProfiles.ValueFromIndex[lIndex]);
    lRoot.AddPair('localProfiles', lProfiles);
    lRoot.AddPair('lastLayout', FLastLayoutKey);
    lRoot.AddPair('gridColumns', TJSONNumber.Create(FGridColumns));
    lRoot.AddPair('gridRows', TJSONNumber.Create(FGridRows));
    lRoot.AddPair('columnRatios', WriteRatios(FColumnRatios));
    lRoot.AddPair('rowRatios', WriteRatios(FRowRatios));
    lRoot.AddPair('theme', FTheme);
    lRoot.AddPair('language', FLanguage);
    lRoot.AddPair('favorites', WriteShortcuts(FFavorites));
    lRoot.AddPair('recentServers', WriteShortcuts(FRecentServers));
    lRoot.AddPair('localLogons', WriteLocalLogons(FLocalLogons));
    lRoot.AddPair('recentServerCount', TJSONNumber.Create(FRecentServerCount));
    lRoot.AddPair('autoSave', TJSONBool.Create(FAutoSave));
    lRoot.AddPair('rememberPasswords', TJSONBool.Create(FRememberPasswords));
    lRoot.AddPair('autoLockMinutes', TJSONNumber.Create(FAutoLockMinutes));
    lRoot.AddPair('pingIntervalSec', TJSONNumber.Create(FPingIntervalSec));
    lRoot.AddPair('checkForUpdates', TJSONBool.Create(FCheckForUpdates));
    lRoot.AddPair('searchShowsShortcuts', TJSONBool.Create(FSearchShowsShortcuts));
    lRoot.AddPair('terminalCopyOnSelect', TJSONBool.Create(FTerminalCopyOnSelect));
    lRoot.AddPair('lastUpdateCheck', FLastUpdateCheck);
    lRoot.AddPair('announcedVersion', FAnnouncedVersion);
    lRoot.AddPair('debugLog', TJSONBool.Create(FDebugLog));
    lLayouts := TJSONObject.Create;
    for lPair in FLayouts do
    begin
      lLayoutObject := TJSONObject.Create;
      lLayoutObject.AddPair('left', TJSONNumber.Create(lPair.Value.Left));
      lLayoutObject.AddPair('top', TJSONNumber.Create(lPair.Value.Top));
      lLayoutObject.AddPair('width', TJSONNumber.Create(lPair.Value.Width));
      lLayoutObject.AddPair('height', TJSONNumber.Create(lPair.Value.Height));
      lLayoutObject.AddPair('maximized', TJSONBool.Create(lPair.Value.Maximized));
      lLayoutObject.AddPair('treeWidth', TJSONNumber.Create(lPair.Value.TreeWidth));
      lLayouts.AddPair(lPair.Key, lLayoutObject);
    end;
    lRoot.AddPair(cLayoutsKey, lLayouts);
    Result := lRoot;
  except
    lRoot.Free;
    raise;
  end;
end;

procedure TRdcAppSettings.MigrateSplitMode(const ASplitMode: string; ASplitRatio: Double);
begin
  // Vaste indelingen van vóór het vrije raster.
  FColumnRatios := [];
  FRowRatios := [];
  FGridColumns := 1;
  FGridRows := 1;
  if SameText(ASplitMode, 'sideBySide') then
  begin
    FGridColumns := 2;
    FColumnRatios := [ASplitRatio, 1 - ASplitRatio];
  end
  else if SameText(ASplitMode, 'stacked') then
  begin
    FGridRows := 2;
    FRowRatios := [ASplitRatio, 1 - ASplitRatio];
  end
  else if SameText(ASplitMode, 'grid4') then
  begin
    FGridColumns := 2;
    FGridRows := 2;
  end
  else if SameText(ASplitMode, 'grid8') then
  begin
    FGridColumns := 4;
    FGridRows := 2;
  end;
end;

procedure TRdcAppSettings.ApproveShellCommand(const AKey: string);
begin
  if (AKey = '') or (FShellCommandApprovals.IndexOf(AKey) >= 0) then
    Exit;
  FShellCommandApprovals.Add(AKey);
  while FShellCommandApprovals.Count > cMaxAcceptedRedirections do
    FShellCommandApprovals.Delete(0);
end;

procedure TRdcAppSettings.AcceptRedirections(const AFingerprint: string);
begin
  if (AFingerprint = '') or (FAcceptedRedirections.IndexOf(AFingerprint) >= 0) then
    Exit;
  FAcceptedRedirections.Add(AFingerprint);
  while FAcceptedRedirections.Count > cMaxAcceptedRedirections do
    FAcceptedRedirections.Delete(0);
end;

procedure TRdcAppSettings.AddRecent(const AFileName: string);
var
  lIndex: Integer;
begin
  for lIndex := FRecentFiles.Count - 1 downto 0 do
    if SameFileName(FRecentFiles[lIndex], AFileName) then
      FRecentFiles.Delete(lIndex);
  FRecentFiles.Insert(0, AFileName);
  while FRecentFiles.Count > cMaxRecentFiles do
    FRecentFiles.Delete(FRecentFiles.Count - 1);
end;

function TRdcAppSettings.GetLayout(const AMonitorKey: string): TRdcWindowLayout;
begin
  if FLayouts.TryGetValue(AMonitorKey, Result) then
    Exit;
  if (FLastLayoutKey <> '') and FLayouts.TryGetValue(FLastLayoutKey, Result) then
    Exit;
  Result := Default(TRdcWindowLayout);
end;

procedure TRdcAppSettings.SetLayout(const AMonitorKey: string; const ALayout: TRdcWindowLayout);
begin
  FLayouts.AddOrSetValue(AMonitorKey, ALayout);
  FLastLayoutKey := AMonitorKey;
end;

function RdcStartupDebugLog: Boolean;
var
  lSettings: TRdcAppSettings;
begin
  lSettings := TRdcAppSettings.Create;
  try
    lSettings.Load;
    Result := lSettings.DebugLog;
  finally
    lSettings.Free;
  end;
end;

end.
