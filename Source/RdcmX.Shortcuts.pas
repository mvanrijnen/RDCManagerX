unit RdcmX.Shortcuts;

{
  Favorieten en recent verbonden servers: client-instellingen (settings.json), niet in het bestand.

  - Favorieten horen bij een bestand (bestandsnaam + pad); bij meerdere open bestanden staan ze samen bovenaan
    de boom. Recent: de laatste MaxRecent (instelbaar, standaard 5) verbonden servers, nieuwste eerst, over alle
    bestanden heen.
  - Zolang een bestand open is, wijst een item naar het server-object zelf. Hernoemen of verplaatsen breekt een
    favoriet daardoor niet; het pad wordt pas bij opslaan/sluiten opnieuw uit het object bepaald (RefreshPaths).
  - Items van een bestand dat niet open is blijven bewaard (Server = nil) en worden niet getoond.
  - Pad = TRdcNode.Path(True): het formaat van RDCMan's <favorites>, met #n bij dubbele namen.
}

interface

uses
  System.Generics.Collections, System.Math, System.SysUtils,
  RdcmX.AppSettings, RdcmX.Model;

const
  cRdcDefaultMaxRecent = 5;
  cRdcMaxRecentLimit = 25;

type
  TRdcShortcut = class
  public
    FileName: string;
    Path: string;
    /// <summary>De server zolang zijn bestand open is; anders nil.</summary>
    Server: TRdcServer;
  end;

  TRdcClientShortcuts = class
  private
    FFavorites: TObjectList<TRdcShortcut>;
    FRecent: TObjectList<TRdcShortcut>;
    FMaxRecent: Integer;
    procedure TrimRecent;
    procedure SetMaxRecent(AValue: Integer);
    class function IndexOfServer(AList: TObjectList<TRdcShortcut>; AServer: TRdcServer): Integer; static;
    class procedure LoadList(AList: TObjectList<TRdcShortcut>; const AStored: TArray<TRdcStoredShortcut>); static;
    class function StoreList(AList: TObjectList<TRdcShortcut>): TArray<TRdcStoredShortcut>; static;
    class procedure ResolveList(AList: TObjectList<TRdcShortcut>; AFile: TRdcFile); static;
    class procedure ReleaseList(AList: TObjectList<TRdcShortcut>; AFile: TRdcFile); static;
    class procedure RemoveUnder(AList: TObjectList<TRdcShortcut>; ANode: TRdcNode); static;
    class function ResolvedServers(AList: TObjectList<TRdcShortcut>): TArray<TRdcServer>; static;
    function NewShortcut(AServer: TRdcServer): TRdcShortcut;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFrom(const AFavorites, ARecent: TArray<TRdcStoredShortcut>);
    /// <summary>Paden bijwerken en als bestand+pad teruggeven.</summary>
    procedure SaveTo(out AFavorites, ARecent: TArray<TRdcStoredShortcut>);
    /// <summary>Bestand is geopend: items van dit bestand aan hun server koppelen.</summary>
    procedure FileOpened(AFile: TRdcFile);
    /// <summary>Bestand gaat dicht: paden bijwerken en de koppeling loslaten.</summary>
    procedure FileClosing(AFile: TRdcFile);
    /// <summary>Node (server of groep met alles eronder) wordt verwijderd: bijbehorende items verdwijnen.</summary>
    procedure NodeRemoved(ANode: TRdcNode);
    /// <summary>Paden en bestandsnamen uit de gekoppelde servers opnieuw bepalen (na hernoemen, verplaatsen, opslaan als).</summary>
    procedure RefreshPaths;
    function IsFavorite(AServer: TRdcServer): Boolean;
    procedure AddFavorite(AServer: TRdcServer);
    procedure RemoveFavorite(AServer: TRdcServer);
    procedure AddRecent(AServer: TRdcServer);
    procedure RemoveRecent(AServer: TRdcServer);
    /// <summary>Favorieten waarvan het bestand open is, in volgorde van toevoegen.</summary>
    function FavoriteServers: TArray<TRdcServer>;
    /// <summary>Recent verbonden servers waarvan het bestand open is, nieuwste eerst.</summary>
    function RecentServers: TArray<TRdcServer>;
    /// <summary>Aantal recente servers dat bewaard en getoond wordt (0 = geen lijst Recent).</summary>
    property MaxRecent: Integer read FMaxRecent write SetMaxRecent;
  end;

implementation

{ TRdcClientShortcuts }

constructor TRdcClientShortcuts.Create;
begin
  inherited Create;
  FFavorites := TObjectList<TRdcShortcut>.Create(True);
  FRecent := TObjectList<TRdcShortcut>.Create(True);
  FMaxRecent := cRdcDefaultMaxRecent;
end;

procedure TRdcClientShortcuts.TrimRecent;
begin
  while FRecent.Count > FMaxRecent do
    FRecent.Delete(FRecent.Count - 1);
end;

procedure TRdcClientShortcuts.SetMaxRecent(AValue: Integer);
begin
  FMaxRecent := EnsureRange(AValue, 0, cRdcMaxRecentLimit);
  TrimRecent;
end;

destructor TRdcClientShortcuts.Destroy;
begin
  FRecent.Free;
  FFavorites.Free;
  inherited Destroy;
end;

class function TRdcClientShortcuts.IndexOfServer(AList: TObjectList<TRdcShortcut>; AServer: TRdcServer): Integer;
begin
  for Result := 0 to AList.Count - 1 do
    if AList[Result].Server = AServer then
      Exit;
  Result := -1;
end;

class procedure TRdcClientShortcuts.LoadList(AList: TObjectList<TRdcShortcut>; const AStored: TArray<TRdcStoredShortcut>);
var
  lShortcut: TRdcShortcut;
  lStored: TRdcStoredShortcut;
begin
  AList.Clear;
  for lStored in AStored do
  begin
    lShortcut := TRdcShortcut.Create;
    lShortcut.FileName := lStored.FileName;
    lShortcut.Path := lStored.Path;
    AList.Add(lShortcut);
  end;
end;

class function TRdcClientShortcuts.StoreList(AList: TObjectList<TRdcShortcut>): TArray<TRdcStoredShortcut>;
var
  lIndex: Integer;
begin
  SetLength(Result, AList.Count);
  for lIndex := 0 to AList.Count - 1 do
  begin
    Result[lIndex].FileName := AList[lIndex].FileName;
    Result[lIndex].Path := AList[lIndex].Path;
  end;
end;

class procedure TRdcClientShortcuts.ResolveList(AList: TObjectList<TRdcShortcut>; AFile: TRdcFile);
var
  lNode: TRdcNode;
  lShortcut: TRdcShortcut;
begin
  if AFile.FileName = '' then
    Exit;
  for lShortcut in AList do
    if (lShortcut.Server = nil) and SameFileName(lShortcut.FileName, AFile.FileName) then
    begin
      lNode := AFile.FindByPath(lShortcut.Path);
      if lNode is TRdcServer then
        lShortcut.Server := TRdcServer(lNode);
    end;
end;

class procedure TRdcClientShortcuts.ReleaseList(AList: TObjectList<TRdcShortcut>; AFile: TRdcFile);
var
  lShortcut: TRdcShortcut;
begin
  for lShortcut in AList do
    if (lShortcut.Server <> nil) and (lShortcut.Server.RdcFile = AFile) then
    begin
      lShortcut.FileName := AFile.FileName;
      lShortcut.Path := lShortcut.Server.Path(True);
      lShortcut.Server := nil;
    end;
end;

class procedure TRdcClientShortcuts.RemoveUnder(AList: TObjectList<TRdcShortcut>; ANode: TRdcNode);
var
  lIndex: Integer;
  lServer: TRdcServer;
begin
  for lIndex := AList.Count - 1 downto 0 do
  begin
    lServer := AList[lIndex].Server;
    if (lServer <> nil) and ((lServer = ANode) or ((ANode is TRdcGroup) and lServer.IsDescendantOf(TRdcGroup(ANode)))) then
      AList.Delete(lIndex);
  end;
end;

class function TRdcClientShortcuts.ResolvedServers(AList: TObjectList<TRdcShortcut>): TArray<TRdcServer>;
var
  lShortcut: TRdcShortcut;
begin
  Result := [];
  for lShortcut in AList do
    if lShortcut.Server <> nil then
      Result := Result + [lShortcut.Server];
end;

function TRdcClientShortcuts.NewShortcut(AServer: TRdcServer): TRdcShortcut;
begin
  Result := TRdcShortcut.Create;
  Result.Server := AServer;
  if AServer.RdcFile <> nil then
    Result.FileName := AServer.RdcFile.FileName;
  Result.Path := AServer.Path(True);
end;

procedure TRdcClientShortcuts.LoadFrom(const AFavorites, ARecent: TArray<TRdcStoredShortcut>);
begin
  LoadList(FFavorites, AFavorites);
  LoadList(FRecent, ARecent);
  TrimRecent;
end;

procedure TRdcClientShortcuts.SaveTo(out AFavorites, ARecent: TArray<TRdcStoredShortcut>);
begin
  RefreshPaths;
  AFavorites := StoreList(FFavorites);
  ARecent := StoreList(FRecent);
end;

procedure TRdcClientShortcuts.FileOpened(AFile: TRdcFile);
begin
  ResolveList(FFavorites, AFile);
  ResolveList(FRecent, AFile);
end;

procedure TRdcClientShortcuts.FileClosing(AFile: TRdcFile);
begin
  ReleaseList(FFavorites, AFile);
  ReleaseList(FRecent, AFile);
end;

procedure TRdcClientShortcuts.NodeRemoved(ANode: TRdcNode);
begin
  RemoveUnder(FFavorites, ANode);
  RemoveUnder(FRecent, ANode);
end;

procedure TRdcClientShortcuts.RefreshPaths;
var
  lShortcut: TRdcShortcut;
begin
  for lShortcut in FFavorites do
    if lShortcut.Server <> nil then
    begin
      lShortcut.FileName := lShortcut.Server.RdcFile.FileName;
      lShortcut.Path := lShortcut.Server.Path(True);
    end;
  for lShortcut in FRecent do
    if lShortcut.Server <> nil then
    begin
      lShortcut.FileName := lShortcut.Server.RdcFile.FileName;
      lShortcut.Path := lShortcut.Server.Path(True);
    end;
end;

function TRdcClientShortcuts.IsFavorite(AServer: TRdcServer): Boolean;
begin
  Result := (AServer <> nil) and (IndexOfServer(FFavorites, AServer) >= 0);
end;

procedure TRdcClientShortcuts.AddFavorite(AServer: TRdcServer);
begin
  if (AServer <> nil) and not IsFavorite(AServer) then
    FFavorites.Add(NewShortcut(AServer));
end;

procedure TRdcClientShortcuts.RemoveFavorite(AServer: TRdcServer);
var
  lIndex: Integer;
begin
  lIndex := IndexOfServer(FFavorites, AServer);
  if lIndex >= 0 then
    FFavorites.Delete(lIndex);
end;

procedure TRdcClientShortcuts.AddRecent(AServer: TRdcServer);
var
  lIndex: Integer;
begin
  if (AServer = nil) or (FMaxRecent = 0) then
    Exit;
  lIndex := IndexOfServer(FRecent, AServer);
  if lIndex >= 0 then
    FRecent.Move(lIndex, 0)
  else
    FRecent.Insert(0, NewShortcut(AServer));
  TrimRecent;
end;

procedure TRdcClientShortcuts.RemoveRecent(AServer: TRdcServer);
var
  lIndex: Integer;
begin
  lIndex := IndexOfServer(FRecent, AServer);
  if lIndex >= 0 then
    FRecent.Delete(lIndex);
end;

function TRdcClientShortcuts.FavoriteServers: TArray<TRdcServer>;
begin
  Result := ResolvedServers(FFavorites);
end;

function TRdcClientShortcuts.RecentServers: TArray<TRdcServer>;
begin
  Result := ResolvedServers(FRecent);
end;

end.
