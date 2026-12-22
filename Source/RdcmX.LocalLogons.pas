unit RdcmX.LocalLogons;

{
  User name and domain only on this PC, per server, group or file (issue #66): settings.json, never in the file and
  without a reference in it, so a shared .rdg/.rdcx stays untouched.

  - Works like the favorites (RdcmX.Shortcuts): an entry is stored as file + path (TRdcNode.Path(True)); while its
    file is open it points to the node itself, so renaming or moving inside RDCManagerX keeps it, and the path is
    taken again from the node on save and close (RefreshPaths). A rename by someone else in the shared file, or
    moving the file, leaves the entry unresolved; it is kept, but not used.
  - TRdcNode.ResolveLogon asks RdcLocalLogons (this object) for the nearest node with a value; it wins over
    everything the file says.
  - Entries of a file that was never saved (no file name) are dropped when it closes.
}

interface

uses
  System.Generics.Collections, System.SysUtils,
  RdcmX.AppSettings, RdcmX.Model;

type
  TRdcLocalLogon = class
  public
    FileName: string;
    Path: string;
    Logon: string;
    /// <summary>The server, group or file while its file is open; otherwise nil.</summary>
    Node: TRdcNode;
  end;

  TRdcLocalLogons = class(TNoRefCountObject, IRdcLocalLogons)
  private
    FItems: TObjectList<TRdcLocalLogon>;
    function IndexOfNode(ANode: TRdcNode): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFrom(const AStored: TArray<TRdcStoredLocalLogon>);
    /// <summary>Paths refreshed, as file + path + logon (entries of unsaved files left out).</summary>
    function SaveTo: TArray<TRdcStoredLocalLogon>;
    /// <summary>A file was opened: link its entries to their nodes.</summary>
    procedure FileOpened(AFile: TRdcFile);
    /// <summary>A file closes: refresh its paths and release the links (a file without a name: drop them).</summary>
    procedure FileClosing(AFile: TRdcFile);
    /// <summary>A node (with everything below it) is deleted: its entries go too.</summary>
    procedure NodeRemoved(ANode: TRdcNode);
    /// <summary>File names and paths taken again from the linked nodes (after rename, move, save as).</summary>
    procedure RefreshPaths;
    /// <summary>IRdcLocalLogons: the logon stored for exactly ANode.</summary>
    function Find(ANode: TRdcNode; out ALogon: string): Boolean;
    /// <summary>Stores (or replaces) the logon of ANode, a node of an open file; empty removes it.</summary>
    procedure Store(ANode: TRdcNode; const ALogon: string);
  end;

implementation

{ TRdcLocalLogons }

constructor TRdcLocalLogons.Create;
begin
  inherited Create;
  FItems := TObjectList<TRdcLocalLogon>.Create(True);
end;

destructor TRdcLocalLogons.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function TRdcLocalLogons.IndexOfNode(ANode: TRdcNode): Integer;
begin
  for Result := 0 to FItems.Count - 1 do
    if FItems[Result].Node = ANode then
      Exit;
  Result := -1;
end;

procedure TRdcLocalLogons.LoadFrom(const AStored: TArray<TRdcStoredLocalLogon>);
var
  lItem: TRdcLocalLogon;
  lStored: TRdcStoredLocalLogon;
begin
  FItems.Clear;
  for lStored in AStored do
  begin
    lItem := TRdcLocalLogon.Create;
    lItem.FileName := lStored.FileName;
    lItem.Path := lStored.Path;
    lItem.Logon := lStored.Logon;
    FItems.Add(lItem);
  end;
end;

function TRdcLocalLogons.SaveTo: TArray<TRdcStoredLocalLogon>;
var
  lItem: TRdcLocalLogon;
  lStored: TRdcStoredLocalLogon;
begin
  RefreshPaths;
  Result := [];
  for lItem in FItems do
    if (lItem.FileName <> '') and (lItem.Path <> '') then
    begin
      lStored.FileName := lItem.FileName;
      lStored.Path := lItem.Path;
      lStored.Logon := lItem.Logon;
      Result := Result + [lStored];
    end;
end;

procedure TRdcLocalLogons.FileOpened(AFile: TRdcFile);
var
  lItem: TRdcLocalLogon;
  lNode: TRdcNode;
begin
  if AFile.FileName = '' then
    Exit;
  for lItem in FItems do
    if (lItem.Node = nil) and SameFileName(lItem.FileName, AFile.FileName) then
    begin
      lNode := AFile.FindByPath(lItem.Path);
      if (lNode <> nil) and (IndexOfNode(lNode) < 0) then
        lItem.Node := lNode;
    end;
end;

procedure TRdcLocalLogons.FileClosing(AFile: TRdcFile);
var
  lIndex: Integer;
  lItem: TRdcLocalLogon;
begin
  for lIndex := FItems.Count - 1 downto 0 do
  begin
    lItem := FItems[lIndex];
    if (lItem.Node = nil) or (lItem.Node.RdcFile <> AFile) then
      Continue;
    if AFile.FileName = '' then
      FItems.Delete(lIndex)
    else
    begin
      lItem.FileName := AFile.FileName;
      lItem.Path := lItem.Node.Path(True);
      lItem.Node := nil;
    end;
  end;
end;

procedure TRdcLocalLogons.NodeRemoved(ANode: TRdcNode);
var
  lIndex: Integer;
  lNode: TRdcNode;
begin
  for lIndex := FItems.Count - 1 downto 0 do
  begin
    lNode := FItems[lIndex].Node;
    if (lNode <> nil) and ((lNode = ANode) or ((ANode is TRdcGroup) and lNode.IsDescendantOf(TRdcGroup(ANode)))) then
      FItems.Delete(lIndex);
  end;
end;

procedure TRdcLocalLogons.RefreshPaths;
var
  lItem: TRdcLocalLogon;
begin
  for lItem in FItems do
    if (lItem.Node <> nil) and (lItem.Node.RdcFile <> nil) then
    begin
      lItem.FileName := lItem.Node.RdcFile.FileName;
      lItem.Path := lItem.Node.Path(True);
    end;
end;

function TRdcLocalLogons.Find(ANode: TRdcNode; out ALogon: string): Boolean;
var
  lIndex: Integer;
begin
  ALogon := '';
  if ANode = nil then
    Exit(False);
  lIndex := IndexOfNode(ANode);
  Result := lIndex >= 0;
  if Result then
    ALogon := FItems[lIndex].Logon;
end;

procedure TRdcLocalLogons.Store(ANode: TRdcNode; const ALogon: string);
var
  lIndex: Integer;
  lItem: TRdcLocalLogon;
begin
  if (ANode = nil) or (ANode.RdcFile = nil) then
    Exit;
  lIndex := IndexOfNode(ANode);
  if Trim(ALogon) = '' then
  begin
    if lIndex >= 0 then
      FItems.Delete(lIndex);
    Exit;
  end;
  if lIndex >= 0 then
    lItem := FItems[lIndex]
  else
  begin
    lItem := TRdcLocalLogon.Create;
    lItem.Node := ANode;
    FItems.Add(lItem);
  end;
  lItem.Logon := Trim(ALogon);
  lItem.FileName := ANode.RdcFile.FileName;
  lItem.Path := ANode.Path(True);
end;

end.
