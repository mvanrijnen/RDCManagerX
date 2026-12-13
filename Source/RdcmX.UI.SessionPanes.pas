unit RdcmX.UI.SessionPanes;

{
  Het sessiegebied rechts in het hoofdvenster: een raster van kolommen x rijen (1..6 x 1..3) met een eigen
  tabbalk (RdcmX.UI.TabStrip) per vak. Tussen alle kolommen en rijen zit een versleepbare splitter; dubbelklik
  op een splitter verdeelt weer gelijk. Bedoeld o.a. voor ultrawide schermen (bijv. 4 kolommen op 5120x1440).

  Ontwerp (zie ook RdcmX.SessionHost):
  - Alles staat als kind in één container (pnlSession): de tabbalken, de splitters, de placeholder-teksten en alle
    RDP-hosts. Niets overlapt (behalve splitters onderling op kruispunten).
  - De RDP-hosts verhuizen dus nooit van VCL-Parent (dat zou de sessie verbreken); ze krijgen alleen een andere
    positie. Deze klasse rekent de vakken uit (Layout/HostRect); het hoofdvenster zet de hosts daar via
    TRdcSessionManager.ShowServers.
  - Vakken zijn genummerd per rij: index = rij * kolommen + kolom.
  - Per vak toont de geselecteerde tab de sessie. Het actieve vak (laatst aangeklikt: tab, sessie of leeg vak;
    zichtbaar aan de accentlijn onder de tab) bepaalt waar een nieuwe verbinding opent en welke sessie de
    statusbalk toont.
  - Tab naar een ander vak: slepen naar de tabbalk of het lege vak van het doel, of via het tab-menu (volgend vak).
  - Minder vakken kiezen zet de tabs van de vervallen vakken in het eerste vak.

  De tabbalken bevatten zelf geen sessies; een handle-recreate van een tabbalk raakt de sessies niet.
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.Math, System.SysUtils, System.Types, System.UITypes,
  Vcl.Controls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.ImgList, Vcl.Menus, Vcl.StdCtrls,
  RdcmX.Model, RdcmX.UI.TabStrip;

const
  cRdcMaxColumns = 6;
  cRdcMaxRows = 3;
  cRdcMaxPanes = cRdcMaxColumns * cRdcMaxRows;

type
  TRdcPaneServerEvent = procedure(ASender: TObject; AServer: TRdcServer) of object;
  TRdcTabImageEvent = function(AServer: TRdcServer): Integer of object;

  TRdcSessionPanes = class
  private
    FContainer: TWinControl;
    FTabs: array[0..cRdcMaxPanes - 1] of TRdcTabStrip;
    FPlaceholders: array[0..cRdcMaxPanes - 1] of TLabel;
    FHostRects: array[0..cRdcMaxPanes - 1] of TRect;
    FColumnSplitters: array[0..cRdcMaxColumns - 2] of TPanel;
    FRowSplitters: array[0..cRdcMaxRows - 2] of TPanel;
    FColumns: Integer;
    FRows: Integer;
    FColumnRatios: TArray<Double>;
    FRowRatios: TArray<Double>;
    FActivePane: Integer;
    FDraggedSplitter: TPanel;
    FDragServer: TRdcServer;
    FMenuServer: TRdcServer;
    FEmptyText: string;
    FEmptyPaneText: string;
    FNotes: array[0..cRdcMaxPanes - 1] of string;
    FSplitterColor: TColor;
    FOnActiveChanged: TNotifyEvent;
    FOnCloseRequest: TRdcPaneServerEvent;
    FOnLayoutChanged: TNotifyEvent;
    FOnTabImage: TRdcTabImageEvent;
    // Event-handlers van de eigen controls: alleen doorverwijzen.
    procedure ContainerResize(Sender: TObject);
    procedure SplitterDblClick(Sender: TObject);
    procedure SplitterMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure SplitterMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure SplitterMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TabChange(Sender: TObject);
    procedure TabClose(Sender: TObject; TabIndex: Integer);
    procedure TabContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure PlaceholderClick(Sender: TObject);
    procedure PaneDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure PaneDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure TabGetImageIndex(Sender: TObject; TabIndex: Integer; var ImageIndex: Integer);
    procedure TabMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure TabMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    // Logica
    function CreateTabs: TRdcTabStrip;
    function CreatePlaceholder(ATemplate: TLabel): TLabel;
    function CreateSplitter(ACursor: TCursor; ATag: Integer): TPanel;
    function Scale(AValue: Integer): Integer;
    function PaneOfControl(AControl: TObject): Integer;
    function PaneAtContainerPoint(const APoint: TPoint): Integer;
    function IndexIn(APane: Integer; AServer: TRdcServer): Integer;
    function ServerAt(APane: Integer; X, Y: Integer): TRdcServer;
    function ServerAtIndex(APane, AIndex: Integer): TRdcServer;
    procedure AddToPane(APane: Integer; AServer: TRdcServer);
    procedure DeleteFromPane(APane: Integer; AServer: TRdcServer);
    procedure MoveServer(AServer: TRdcServer; ATarget: Integer);
    procedure SetActivePane(APane: Integer; ANotify: Boolean);
    procedure UpdateIndicators;
    procedure UpdatePlaceholders;
    procedure DragSplitterToCursor;
    procedure MoveBoundary(var ARatios: TArray<Double>; AIndex: Integer; ACursor, ATotal: Integer);
    procedure DropDraggedTab(ASender: TObject; X, Y: Integer);
    function ReorderDraggedTab(AStrip: TRdcTabStrip; X, Y: Integer): Boolean;
    function CanDropDraggedTab(ASender, ASource: TObject; X, Y: Integer): Boolean;
    procedure TabClicked(APane: Integer; AButton: TMouseButton; X, Y: Integer);
    procedure TabReleased(APane: Integer; AButton: TMouseButton; X, Y: Integer);
    procedure PrepareTabMenu(APane: Integer; const AMousePos: TPoint; var AHandled: Boolean);
    procedure DoActiveChanged;
    procedure DoLayoutChanged;
    procedure SetColumnRatios(const AValue: TArray<Double>);
    procedure SetRowRatios(const AValue: TArray<Double>);
  public
    /// <summary>APlaceholder: bestaande label in de container (tekst bij een leeg vak); wordt het eerste vak.</summary>
    constructor Create(AContainer: TWinControl; APlaceholder: TLabel; AImages: TCustomImageList; ATabMenu: TPopupMenu);
    destructor Destroy; override;
    /// <summary>Vakken, tabbalken en splitters positioneren; daarna OnLayoutChanged.</summary>
    procedure Layout;
    /// <summary>Raster van AColumns x ARows (begrensd op 1..6 x 1..3). Een gewijzigd aantal kolommen/rijen wordt gelijk verdeeld.</summary>
    procedure SetGrid(AColumns, ARows: Integer);
    /// <summary>Alle kolommen en rijen weer even groot.</summary>
    procedure Equalize;
    procedure SetImages(AImages: TCustomImageList);
    /// <summary>Kleuren van sessiegebied, splitters en placeholders volgens het thema.</summary>
    procedure ApplyColors(ADark: Boolean);
    function IsSplit: Boolean;
    function PaneCount: Integer;
    /// <summary>Vak met de tab van AServer, of -1.</summary>
    function PaneOf(AServer: TRdcServer): Integer;
    function Contains(AServer: TRdcServer): Boolean;
    function TabCount: Integer;
    /// <summary>Server van de geselecteerde tab in APane (nil bij een leeg vak).</summary>
    function ServerOf(APane: Integer): TRdcServer;
    /// <summary>Server van de geselecteerde tab in het actieve vak.</summary>
    function ActiveServer: TRdcServer;
    /// <summary>Plek voor de sessie van APane, in client-coördinaten van de container.</summary>
    function HostRect(APane: Integer): TRect;
    /// <summary>Tab van AServer selecteren (aanmaken in het actieve vak als hij er nog niet is); dat vak wordt actief. Geen OnActiveChanged.</summary>
    procedure Activate(AServer: TRdcServer);
    /// <summary>Klik in de sessie van AServer: het vak daarvan wordt actief (OnActiveChanged bij een wissel).</summary>
    procedure ActivatePaneOf(AServer: TRdcServer);
    procedure Remove(AServer: TRdcServer);
    procedure MoveToNextPane(AServer: TRdcServer);
    /// <summary>Vak actief maken zonder OnActiveChanged (bijv. om een groep over de vakken te verdelen).</summary>
    procedure SelectPane(APane: Integer);
    /// <summary>Tekst in het vak, ook als er tabs zijn (bijv. "staat in een eigen venster"); '' = normale weergave.</summary>
    procedure SetPaneNote(APane: Integer; const AText: string);
    procedure UpdateCaption(AServer: TRdcServer);
    procedure UpdateImages;
    property ActivePane: Integer read FActivePane;
    property Columns: Integer read FColumns;
    property Rows: Integer read FRows;
    /// <summary>Breedte-aandeel per kolom (som 1). Bij een ongeldige lengte: gelijk verdeeld.</summary>
    property ColumnRatios: TArray<Double> read FColumnRatios write SetColumnRatios;
    /// <summary>Hoogte-aandeel per rij (som 1).</summary>
    property RowRatios: TArray<Double> read FRowRatios write SetRowRatios;
    /// <summary>Server van de tab waarop het tab-menu geopend is.</summary>
    property MenuServer: TRdcServer read FMenuServer;
    /// <summary>Tekst in het lege sessiegebied bij één vak.</summary>
    property EmptyText: string read FEmptyText write FEmptyText;
    /// <summary>Korte tekst in een leeg vak bij meerdere vakken.</summary>
    property EmptyPaneText: string read FEmptyPaneText write FEmptyPaneText;
    /// <summary>Gebruiker koos een andere tab of een ander vak.</summary>
    property OnActiveChanged: TNotifyEvent read FOnActiveChanged write FOnActiveChanged;
    /// <summary>Sluitknop of middelklik op een tab.</summary>
    property OnCloseRequest: TRdcPaneServerEvent read FOnCloseRequest write FOnCloseRequest;
    /// <summary>Vakken verschoven of van inhoud gewisseld: hosts opnieuw plaatsen.</summary>
    property OnLayoutChanged: TNotifyEvent read FOnLayoutChanged write FOnLayoutChanged;
    property OnTabImage: TRdcTabImageEvent read FOnTabImage write FOnTabImage;
  end;

implementation

const
  cTabHeight = 34;
  cSplitterSize = 6;
  cMinPaneSize = 160;
  // Tag van een splitter: kolomsplitter i = i, rijsplitter j = 100 + j.
  cRowSplitterTag = 100;

function EqualRatios(ACount: Integer): TArray<Double>;
var
  lIndex: Integer;
begin
  SetLength(Result, ACount);
  for lIndex := 0 to ACount - 1 do
    Result[lIndex] := 1 / ACount;
end;

function NormalizedRatios(const ARatios: TArray<Double>; ACount: Integer): TArray<Double>;
var
  lIndex: Integer;
  lSum: Double;
begin
  // Verkeerde lengte of onzin (<= 0): gelijk verdelen; anders schalen naar som 1.
  if Length(ARatios) <> ACount then
    Exit(EqualRatios(ACount));
  lSum := 0;
  for lIndex := 0 to ACount - 1 do
  begin
    if ARatios[lIndex] <= 0 then
      Exit(EqualRatios(ACount));
    lSum := lSum + ARatios[lIndex];
  end;
  SetLength(Result, ACount);
  for lIndex := 0 to ACount - 1 do
    Result[lIndex] := ARatios[lIndex] / lSum;
end;

function SumOfRatios(const ARatios: TArray<Double>; ACount: Integer): Double;
var
  lIndex: Integer;
begin
  Result := 0;
  for lIndex := 0 to ACount - 1 do
    Result := Result + ARatios[lIndex];
end;

{ TRdcSessionPanes }

constructor TRdcSessionPanes.Create(AContainer: TWinControl; APlaceholder: TLabel; AImages: TCustomImageList; ATabMenu: TPopupMenu);
var
  lIndex: Integer;
begin
  inherited Create;
  FContainer := AContainer;
  FColumns := 1;
  FRows := 1;
  FColumnRatios := EqualRatios(1);
  FRowRatios := EqualRatios(1);
  FSplitterColor := $00403D3B;
  APlaceholder.Align := alNone;
  FPlaceholders[0] := APlaceholder;
  for lIndex := 0 to cRdcMaxPanes - 1 do
  begin
    FTabs[lIndex] := CreateTabs;
    FTabs[lIndex].Images := AImages;
    FTabs[lIndex].PopupMenu := ATabMenu;
    if lIndex > 0 then
      FPlaceholders[lIndex] := CreatePlaceholder(APlaceholder);
    FPlaceholders[lIndex].OnDragOver := PaneDragOver;
    FPlaceholders[lIndex].OnDragDrop := PaneDragDrop;
    FPlaceholders[lIndex].OnClick := PlaceholderClick;
  end;
  for lIndex := 0 to High(FColumnSplitters) do
    FColumnSplitters[lIndex] := CreateSplitter(crHSplit, lIndex);
  for lIndex := 0 to High(FRowSplitters) do
    FRowSplitters[lIndex] := CreateSplitter(crVSplit, cRowSplitterTag + lIndex);

  if FContainer is TPanel then
  begin
    TPanel(FContainer).OnResize := ContainerResize;
    TPanel(FContainer).OnDragOver := PaneDragOver;
    TPanel(FContainer).OnDragDrop := PaneDragDrop;
  end;
  UpdatePlaceholders;
  UpdateIndicators;
end;

destructor TRdcSessionPanes.Destroy;
var
  lIndex: Integer;
begin
  // De controls zijn van het formulier en leven langer: hun events mogen niet meer naar dit object wijzen.
  if FContainer is TPanel then
  begin
    TPanel(FContainer).OnResize := nil;
    TPanel(FContainer).OnDragOver := nil;
    TPanel(FContainer).OnDragDrop := nil;
  end;
  for lIndex := 0 to cRdcMaxPanes - 1 do
  begin
    FTabs[lIndex].OnChange := nil;
    FTabs[lIndex].OnTabClose := nil;
    FTabs[lIndex].OnContextPopup := nil;
    FTabs[lIndex].OnDragDrop := nil;
    FTabs[lIndex].OnDragOver := nil;
    FTabs[lIndex].OnGetImageIndex := nil;
    FTabs[lIndex].OnMouseDown := nil;
    FTabs[lIndex].OnMouseUp := nil;
    FPlaceholders[lIndex].OnDragOver := nil;
    FPlaceholders[lIndex].OnDragDrop := nil;
    FPlaceholders[lIndex].OnClick := nil;
  end;
  for lIndex := 0 to High(FColumnSplitters) do
  begin
    FColumnSplitters[lIndex].OnMouseDown := nil;
    FColumnSplitters[lIndex].OnMouseMove := nil;
    FColumnSplitters[lIndex].OnMouseUp := nil;
    FColumnSplitters[lIndex].OnDblClick := nil;
  end;
  for lIndex := 0 to High(FRowSplitters) do
  begin
    FRowSplitters[lIndex].OnMouseDown := nil;
    FRowSplitters[lIndex].OnMouseMove := nil;
    FRowSplitters[lIndex].OnMouseUp := nil;
    FRowSplitters[lIndex].OnDblClick := nil;
  end;
  inherited Destroy;
end;

function TRdcSessionPanes.CreateTabs: TRdcTabStrip;
begin
  Result := TRdcTabStrip.Create(FContainer);
  Result.Parent := FContainer;
  Result.Visible := False;
  Result.OnChange := TabChange;
  Result.OnTabClose := TabClose;
  Result.OnContextPopup := TabContextPopup;
  Result.OnDragDrop := PaneDragDrop;
  Result.OnDragOver := PaneDragOver;
  Result.OnGetImageIndex := TabGetImageIndex;
  Result.OnMouseDown := TabMouseDown;
  Result.OnMouseUp := TabMouseUp;
end;

function TRdcSessionPanes.CreatePlaceholder(ATemplate: TLabel): TLabel;
begin
  Result := TLabel.Create(FContainer);
  Result.Parent := FContainer;
  Result.AutoSize := False;
  Result.Alignment := ATemplate.Alignment;
  Result.Layout := ATemplate.Layout;
  Result.WordWrap := ATemplate.WordWrap;
  Result.ParentFont := False;
  Result.Font := ATemplate.Font;
  Result.StyleElements := ATemplate.StyleElements;
  Result.Caption := ATemplate.Caption;
  Result.Visible := False;
end;

function TRdcSessionPanes.CreateSplitter(ACursor: TCursor; ATag: Integer): TPanel;
begin
  Result := TPanel.Create(FContainer);
  Result.Parent := FContainer;
  Result.BevelOuter := bvNone;
  Result.ParentBackground := False;
  Result.StyleElements := [];
  Result.Color := FSplitterColor;
  Result.Cursor := ACursor;
  Result.Tag := ATag;
  Result.Visible := False;
  Result.OnMouseDown := SplitterMouseDown;
  Result.OnMouseMove := SplitterMouseMove;
  Result.OnMouseUp := SplitterMouseUp;
  Result.OnDblClick := SplitterDblClick;
end;

{ Event-handlers }

procedure TRdcSessionPanes.ContainerResize(Sender: TObject);
begin
  Layout;
end;

procedure TRdcSessionPanes.SplitterDblClick(Sender: TObject);
begin
  FDraggedSplitter := nil;
  Equalize;
end;

procedure TRdcSessionPanes.SplitterMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if (Button = mbLeft) and not (ssDouble in Shift) then
    FDraggedSplitter := TPanel(Sender);
end;

procedure TRdcSessionPanes.SplitterMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
begin
  if FDraggedSplitter = Sender then
    DragSplitterToCursor;
end;

procedure TRdcSessionPanes.SplitterMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDraggedSplitter := nil;
end;

procedure TRdcSessionPanes.TabChange(Sender: TObject);
begin
  SetActivePane(PaneOfControl(Sender), False);
  DoActiveChanged;
end;

procedure TRdcSessionPanes.TabClose(Sender: TObject; TabIndex: Integer);
var
  lServer: TRdcServer;
begin
  lServer := ServerAtIndex(PaneOfControl(Sender), TabIndex);
  if (lServer <> nil) and Assigned(FOnCloseRequest) then
    FOnCloseRequest(Self, lServer);
end;

procedure TRdcSessionPanes.TabContextPopup(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
begin
  PrepareTabMenu(PaneOfControl(Sender), MousePos, Handled);
end;

procedure TRdcSessionPanes.PlaceholderClick(Sender: TObject);
begin
  // Klik in een leeg vak: dat vak wordt actief, zodat de volgende verbinding daar opent.
  SetActivePane(PaneOfControl(Sender), True);
end;

procedure TRdcSessionPanes.PaneDragDrop(Sender, Source: TObject; X, Y: Integer);
begin
  DropDraggedTab(Sender, X, Y);
end;

procedure TRdcSessionPanes.PaneDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  if ReorderDraggedTab(TRdcTabStrip(Sender), X, Y) then
    Accept := True
  else
    Accept := CanDropDraggedTab(Sender, Source, X, Y);
end;

function TRdcSessionPanes.ReorderDraggedTab(AStrip: TRdcTabStrip; X, Y: Integer): Boolean;
var
  lFrom: Integer;
  lPane: Integer;
  lTarget: Integer;
  lTargetRect: TRect;
  lWidth: Integer;
begin
  // Slepen binnen de eigen tabbalk: volgorde direct aanpassen (zoals in een browser).
  Result := False;
  if FDragServer = nil then
    Exit;
  lPane := PaneOf(FDragServer);
  if (lPane < 0) or (TObject(AStrip) <> FTabs[lPane]) then
    Exit;
  Result := True;
  lFrom := IndexIn(lPane, FDragServer);
  lTarget := AStrip.IndexOfTabAt(X, Y);
  if (lTarget < 0) or (lTarget = lFrom) then
    Exit;
  // Pas verplaatsen als de muis na het verplaatsen óp de gesleepte tab staat; anders springt hij heen en weer bij
  // tabs van verschillende breedte.
  lTargetRect := AStrip.TabBounds(lTarget);
  lWidth := AStrip.TabBounds(lFrom).Width;
  if ((lTarget > lFrom) and (X >= lTargetRect.Right - lWidth)) or ((lTarget < lFrom) and (X < lTargetRect.Left + lWidth)) then
    AStrip.MoveTab(lFrom, lTarget);
end;

procedure TRdcSessionPanes.TabGetImageIndex(Sender: TObject; TabIndex: Integer; var ImageIndex: Integer);
var
  lServer: TRdcServer;
begin
  lServer := ServerAtIndex(PaneOfControl(Sender), TabIndex);
  if (lServer <> nil) and Assigned(FOnTabImage) then
    ImageIndex := FOnTabImage(lServer)
  else
    ImageIndex := -1;
end;

procedure TRdcSessionPanes.TabMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  TabClicked(PaneOfControl(Sender), Button, X, Y);
end;

procedure TRdcSessionPanes.TabMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  TabReleased(PaneOfControl(Sender), Button, X, Y);
end;

{ Hulpfuncties }

function TRdcSessionPanes.Scale(AValue: Integer): Integer;
begin
  Result := MulDiv(AValue, FContainer.CurrentPPI, 96);
end;

function TRdcSessionPanes.PaneOfControl(AControl: TObject): Integer;
var
  lPane: Integer;
begin
  for lPane := 0 to cRdcMaxPanes - 1 do
    if (AControl = FTabs[lPane]) or (AControl = FPlaceholders[lPane]) then
      Exit(lPane);
  Result := -1;
end;

function TRdcSessionPanes.PaneAtContainerPoint(const APoint: TPoint): Integer;
var
  lPane: Integer;
  lRect: TRect;
begin
  for lPane := 0 to PaneCount - 1 do
  begin
    lRect := FHostRects[lPane];
    lRect.Top := FTabs[lPane].Top;
    if PtInRect(lRect, APoint) then
      Exit(lPane);
  end;
  Result := -1;
end;

function TRdcSessionPanes.IndexIn(APane: Integer; AServer: TRdcServer): Integer;
begin
  for Result := 0 to FTabs[APane].Tabs.Count - 1 do
    if FTabs[APane].Tabs.Objects[Result] = AServer then
      Exit;
  Result := -1;
end;

function TRdcSessionPanes.ServerAtIndex(APane, AIndex: Integer): TRdcServer;
begin
  if (APane >= 0) and (AIndex >= 0) and (AIndex < FTabs[APane].Tabs.Count) then
    Result := TRdcServer(FTabs[APane].Tabs.Objects[AIndex])
  else
    Result := nil;
end;

function TRdcSessionPanes.ServerAt(APane: Integer; X, Y: Integer): TRdcServer;
begin
  Result := ServerAtIndex(APane, FTabs[APane].IndexOfTabAt(X, Y));
end;

function TRdcSessionPanes.IsSplit: Boolean;
begin
  Result := PaneCount > 1;
end;

function TRdcSessionPanes.PaneCount: Integer;
begin
  Result := FColumns * FRows;
end;

function TRdcSessionPanes.PaneOf(AServer: TRdcServer): Integer;
var
  lPane: Integer;
begin
  if AServer <> nil then
    for lPane := 0 to cRdcMaxPanes - 1 do
      if IndexIn(lPane, AServer) >= 0 then
        Exit(lPane);
  Result := -1;
end;

function TRdcSessionPanes.Contains(AServer: TRdcServer): Boolean;
begin
  Result := PaneOf(AServer) >= 0;
end;

function TRdcSessionPanes.TabCount: Integer;
var
  lPane: Integer;
begin
  Result := 0;
  for lPane := 0 to cRdcMaxPanes - 1 do
    Inc(Result, FTabs[lPane].Tabs.Count);
end;

function TRdcSessionPanes.ServerOf(APane: Integer): TRdcServer;
begin
  Result := ServerAtIndex(APane, FTabs[APane].TabIndex);
end;

function TRdcSessionPanes.ActiveServer: TRdcServer;
begin
  Result := ServerOf(FActivePane);
end;

function TRdcSessionPanes.HostRect(APane: Integer): TRect;
begin
  Result := FHostRects[APane];
end;

procedure TRdcSessionPanes.DoActiveChanged;
begin
  if Assigned(FOnActiveChanged) then
    FOnActiveChanged(Self);
end;

procedure TRdcSessionPanes.DoLayoutChanged;
begin
  if Assigned(FOnLayoutChanged) then
    FOnLayoutChanged(Self);
end;

procedure TRdcSessionPanes.SetColumnRatios(const AValue: TArray<Double>);
begin
  FColumnRatios := NormalizedRatios(AValue, FColumns);
end;

procedure TRdcSessionPanes.SetRowRatios(const AValue: TArray<Double>);
begin
  FRowRatios := NormalizedRatios(AValue, FRows);
end;

{ Indeling }

procedure TRdcSessionPanes.Layout;
var
  lColumn: Integer;
  lColumnEdges: array[0..cRdcMaxColumns] of Integer;
  lHeight: Integer;
  lIndex: Integer;
  lPane: Integer;
  lPaneRect: TRect;
  lPos: Double;
  lRow: Integer;
  lRowEdges: array[0..cRdcMaxRows] of Integer;
  lSplitter: Integer;
  lTabHeight: Integer;
  lUsable: Integer;
  lWidth: Integer;
begin
  lWidth := FContainer.ClientWidth;
  lHeight := FContainer.ClientHeight;
  lTabHeight := Scale(cTabHeight);
  lSplitter := Scale(cSplitterSize);

  // Grenzen: lColumnEdges[i] = linkerkant van kolom i; lColumnEdges[n] = rand + splitter (rekentruc voor de laatste kolom).
  lUsable := Max(0, lWidth - (FColumns - 1) * lSplitter);
  lPos := 0;
  for lColumn := 0 to FColumns - 1 do
  begin
    lColumnEdges[lColumn] := Round(lPos) + lColumn * lSplitter;
    lPos := lPos + FColumnRatios[lColumn] * lUsable;
  end;
  lColumnEdges[FColumns] := lWidth + lSplitter;
  lUsable := Max(0, lHeight - (FRows - 1) * lSplitter);
  lPos := 0;
  for lRow := 0 to FRows - 1 do
  begin
    lRowEdges[lRow] := Round(lPos) + lRow * lSplitter;
    lPos := lPos + FRowRatios[lRow] * lUsable;
  end;
  lRowEdges[FRows] := lHeight + lSplitter;

  for lIndex := 0 to High(FColumnSplitters) do
  begin
    FColumnSplitters[lIndex].Visible := lIndex < FColumns - 1;
    if lIndex < FColumns - 1 then
      FColumnSplitters[lIndex].SetBounds(lColumnEdges[lIndex + 1] - lSplitter, 0, lSplitter, lHeight);
  end;
  for lIndex := 0 to High(FRowSplitters) do
  begin
    FRowSplitters[lIndex].Visible := lIndex < FRows - 1;
    if lIndex < FRows - 1 then
      FRowSplitters[lIndex].SetBounds(0, lRowEdges[lIndex + 1] - lSplitter, lWidth, lSplitter);
  end;

  for lPane := 0 to cRdcMaxPanes - 1 do
  begin
    FTabs[lPane].Visible := lPane < PaneCount;
    if lPane >= PaneCount then
    begin
      FHostRects[lPane] := Rect(0, 0, 0, 0);
      Continue;
    end;
    lColumn := lPane mod FColumns;
    lRow := lPane div FColumns;
    lPaneRect := Rect(lColumnEdges[lColumn], lRowEdges[lRow], lColumnEdges[lColumn + 1] - lSplitter, lRowEdges[lRow + 1] - lSplitter);
    FTabs[lPane].SetBounds(lPaneRect.Left, lPaneRect.Top, Max(0, lPaneRect.Width), lTabHeight);
    FHostRects[lPane] := Rect(lPaneRect.Left, lPaneRect.Top + lTabHeight, lPaneRect.Right, Max(lPaneRect.Top + lTabHeight, lPaneRect.Bottom));
    FPlaceholders[lPane].BoundsRect := FHostRects[lPane];
  end;
  UpdatePlaceholders;
  UpdateIndicators;
  DoLayoutChanged;
end;

procedure TRdcSessionPanes.UpdatePlaceholders;
var
  lPane: Integer;
  lText: string;
begin
  if PaneCount = 1 then
    lText := FEmptyText
  else
    lText := FEmptyPaneText;
  for lPane := 0 to cRdcMaxPanes - 1 do
  begin
    FPlaceholders[lPane].Visible := (lPane < PaneCount) and ((FTabs[lPane].Tabs.Count = 0) or (FNotes[lPane] <> ''));
    if (FNotes[lPane] <> '') and (FTabs[lPane].Tabs.Count > 0) then
      FPlaceholders[lPane].Caption := FNotes[lPane]
    else
      FPlaceholders[lPane].Caption := lText;
  end;
end;

procedure TRdcSessionPanes.UpdateIndicators;
var
  lPane: Integer;
begin
  // Accentlijn onder de geselecteerde tab alleen in het actieve vak (bij één vak altijd).
  for lPane := 0 to cRdcMaxPanes - 1 do
    FTabs[lPane].ActiveIndicator := lPane = FActivePane;
end;

procedure TRdcSessionPanes.ApplyColors(ADark: Boolean);
var
  lIndex: Integer;
  lText: TColor;
begin
  if ADark then
  begin
    TPanel(FContainer).Color := $00302D2B;
    FSplitterColor := $00403D3B;
    lText := $00D0D0D0;
  end
  else
  begin
    TPanel(FContainer).Color := $00EBE8E6;
    FSplitterColor := $00D2CFCC;
    lText := $00605C59;
  end;
  for lIndex := 0 to High(FColumnSplitters) do
    FColumnSplitters[lIndex].Color := FSplitterColor;
  for lIndex := 0 to High(FRowSplitters) do
    FRowSplitters[lIndex].Color := FSplitterColor;
  for lIndex := 0 to cRdcMaxPanes - 1 do
    FPlaceholders[lIndex].Font.Color := lText;
end;

procedure TRdcSessionPanes.SetGrid(AColumns, ARows: Integer);
var
  lPane: Integer;
  lServer: TRdcServer;
begin
  AColumns := EnsureRange(AColumns, 1, cRdcMaxColumns);
  ARows := EnsureRange(ARows, 1, cRdcMaxRows);
  if (AColumns = FColumns) and (ARows = FRows) then
    Exit;
  // Minder vakken: tabs van de vervallen vakken naar het eerste vak; de actieve sessie blijft actief.
  lServer := ActiveServer;
  for lPane := AColumns * ARows to cRdcMaxPanes - 1 do
    while FTabs[lPane].Tabs.Count > 0 do
    begin
      FTabs[0].Tabs.AddObject(FTabs[lPane].Tabs[0], FTabs[lPane].Tabs.Objects[0]);
      FTabs[lPane].Tabs.Delete(0);
    end;
  if AColumns <> FColumns then
    FColumnRatios := EqualRatios(AColumns);
  if ARows <> FRows then
    FRowRatios := EqualRatios(ARows);
  FColumns := AColumns;
  FRows := ARows;
  if FActivePane >= PaneCount then
  begin
    FActivePane := 0;
    if lServer <> nil then
      FTabs[0].TabIndex := IndexIn(0, lServer);
  end;
  if (FTabs[0].TabIndex < 0) and (FTabs[0].Tabs.Count > 0) then
    FTabs[0].TabIndex := 0;
  Layout;
  UpdateImages;
end;

procedure TRdcSessionPanes.Equalize;
begin
  FColumnRatios := EqualRatios(FColumns);
  FRowRatios := EqualRatios(FRows);
  Layout;
end;

procedure TRdcSessionPanes.SetImages(AImages: TCustomImageList);
var
  lPane: Integer;
begin
  for lPane := 0 to cRdcMaxPanes - 1 do
    FTabs[lPane].Images := AImages;
end;

procedure TRdcSessionPanes.SetActivePane(APane: Integer; ANotify: Boolean);
var
  lChanged: Boolean;
begin
  if (APane < 0) or (APane >= PaneCount) then
    APane := 0;
  lChanged := APane <> FActivePane;
  FActivePane := APane;
  UpdateIndicators;
  if lChanged and ANotify then
    DoActiveChanged;
end;

procedure TRdcSessionPanes.MoveBoundary(var ARatios: TArray<Double>; AIndex: Integer; ACursor, ATotal: Integer);
var
  lMin: Double;
  lPair: Double;
  lSplitter: Integer;
  lStart: Double;
  lUsable: Integer;
begin
  // Alleen de grens tussen deel AIndex en AIndex+1 verschuift; de andere kolommen/rijen blijven staan.
  lSplitter := Scale(cSplitterSize);
  lUsable := Max(1, ATotal - (Length(ARatios) - 1) * lSplitter);
  lStart := SumOfRatios(ARatios, AIndex);
  lPair := ARatios[AIndex] + ARatios[AIndex + 1];
  lMin := Min(Scale(cMinPaneSize) / lUsable, lPair / 2);
  ARatios[AIndex] := EnsureRange((ACursor - AIndex * lSplitter - lSplitter / 2) / lUsable - lStart, lMin, lPair - lMin);
  ARatios[AIndex + 1] := lPair - ARatios[AIndex];
end;

procedure TRdcSessionPanes.DragSplitterToCursor;
var
  lPoint: TPoint;
begin
  if FDraggedSplitter = nil then
    Exit;
  lPoint := FContainer.ScreenToClient(Mouse.CursorPos);
  if FDraggedSplitter.Tag < cRowSplitterTag then
    MoveBoundary(FColumnRatios, FDraggedSplitter.Tag, lPoint.X, FContainer.ClientWidth)
  else
    MoveBoundary(FRowRatios, FDraggedSplitter.Tag - cRowSplitterTag, lPoint.Y, FContainer.ClientHeight);
  Layout;
end;

{ Tabs }

function TabCaptionOf(AServer: TRdcServer): string;
var
  lLabel: string;
  lLabels: TArray<string>;
  lNumeric: Boolean;
  lValue: Integer;
begin
  // Tab: de naam zonder domein (dc01.contoso.local -> dc01), tenzij de server een eigen weergavenaam heeft.
  // IP-adressen blijven heel.
  Result := AServer.Caption;
  if (AServer.DisplayName <> '') or (Pos('.', Result) = 0) or (Pos(':', Result) > 0) then
    Exit;
  lLabels := Result.Split(['.']);
  lNumeric := True;
  for lLabel in lLabels do
    if not TryStrToInt(lLabel, lValue) then
      lNumeric := False;
  if not lNumeric and (lLabels[0] <> '') then
    Result := lLabels[0];
end;

procedure TRdcSessionPanes.AddToPane(APane: Integer; AServer: TRdcServer);
begin
  FTabs[APane].TabIndex := FTabs[APane].Tabs.AddObject(TabCaptionOf(AServer), AServer);
end;

procedure TRdcSessionPanes.DeleteFromPane(APane: Integer; AServer: TRdcServer);
var
  lIndex: Integer;
begin
  lIndex := IndexIn(APane, AServer);
  if lIndex < 0 then
    Exit;
  FTabs[APane].Tabs.Delete(lIndex);
  if FTabs[APane].Tabs.Count > 0 then
    FTabs[APane].TabIndex := Min(lIndex, FTabs[APane].Tabs.Count - 1)
  else
    FTabs[APane].TabIndex := -1;
end;

procedure TRdcSessionPanes.Activate(AServer: TRdcServer);
var
  lPane: Integer;
begin
  lPane := PaneOf(AServer);
  if lPane < 0 then
  begin
    lPane := FActivePane;
    AddToPane(lPane, AServer);
  end
  else
    FTabs[lPane].TabIndex := IndexIn(lPane, AServer);
  SetActivePane(lPane, False);
  UpdatePlaceholders;
  UpdateImages;
end;

procedure TRdcSessionPanes.ActivatePaneOf(AServer: TRdcServer);
var
  lPane: Integer;
begin
  lPane := PaneOf(AServer);
  if lPane >= 0 then
    SetActivePane(lPane, True);
end;

procedure TRdcSessionPanes.Remove(AServer: TRdcServer);
var
  lPane: Integer;
begin
  lPane := PaneOf(AServer);
  if lPane >= 0 then
    DeleteFromPane(lPane, AServer);
  if FMenuServer = AServer then
    FMenuServer := nil;
  if FDragServer = AServer then
    FDragServer := nil;
  UpdatePlaceholders;
  UpdateImages;
end;

procedure TRdcSessionPanes.MoveServer(AServer: TRdcServer; ATarget: Integer);
var
  lSource: Integer;
begin
  lSource := PaneOf(AServer);
  if (lSource < 0) or (ATarget < 0) or (ATarget >= PaneCount) or (lSource = ATarget) then
    Exit;
  DeleteFromPane(lSource, AServer);
  AddToPane(ATarget, AServer);
  SetActivePane(ATarget, False);
  UpdatePlaceholders;
  UpdateImages;
  DoActiveChanged;
end;

procedure TRdcSessionPanes.MoveToNextPane(AServer: TRdcServer);
var
  lPane: Integer;
begin
  lPane := PaneOf(AServer);
  if (lPane >= 0) and IsSplit then
    MoveServer(AServer, (lPane + 1) mod PaneCount);
end;

procedure TRdcSessionPanes.SelectPane(APane: Integer);
begin
  SetActivePane(APane, False);
end;

procedure TRdcSessionPanes.SetPaneNote(APane: Integer; const AText: string);
begin
  if (APane < 0) or (APane >= cRdcMaxPanes) or (FNotes[APane] = AText) then
    Exit;
  FNotes[APane] := AText;
  UpdatePlaceholders;
end;

procedure TRdcSessionPanes.UpdateCaption(AServer: TRdcServer);
var
  lPane: Integer;
begin
  lPane := PaneOf(AServer);
  if lPane >= 0 then
    FTabs[lPane].Tabs[IndexIn(lPane, AServer)] := TabCaptionOf(AServer);
end;

procedure TRdcSessionPanes.UpdateImages;
var
  lPane: Integer;
begin
  for lPane := 0 to cRdcMaxPanes - 1 do
    FTabs[lPane].UpdateTabImages;
end;

function TRdcSessionPanes.CanDropDraggedTab(ASender, ASource: TObject; X, Y: Integer): Boolean;
var
  lTarget: Integer;
begin
  Result := False;
  if (FDragServer = nil) or not (ASource is TRdcTabStrip) then
    Exit;
  lTarget := PaneOfControl(ASender);
  if (lTarget < 0) and (ASender = FContainer) then
    lTarget := PaneAtContainerPoint(Point(X, Y));
  Result := (lTarget >= 0) and (lTarget < PaneCount) and (lTarget <> PaneOf(FDragServer));
end;

procedure TRdcSessionPanes.DropDraggedTab(ASender: TObject; X, Y: Integer);
var
  lTarget: Integer;
begin
  if FDragServer = nil then
    Exit;
  lTarget := PaneOfControl(ASender);
  if (lTarget < 0) and (ASender = FContainer) then
    lTarget := PaneAtContainerPoint(Point(X, Y));
  // Losgelaten in het eigen vak: de volgorde is al aangepast tijdens het slepen.
  if lTarget = PaneOf(FDragServer) then
    Exit;
  MoveServer(FDragServer, lTarget);
end;

procedure TRdcSessionPanes.TabClicked(APane: Integer; AButton: TMouseButton; X, Y: Integer);
begin
  // Klik op een tabbalk maakt dat vak actief (ook als de tab al geselecteerd was). Een tab kan gesleept worden:
  // binnen de balk om de volgorde te wijzigen, of naar een ander vak.
  if AButton <> mbLeft then
    Exit;
  SetActivePane(APane, True);
  FDragServer := ServerAt(APane, X, Y);
  if FDragServer <> nil then
    FTabs[APane].BeginDrag(False, Mouse.DragThreshold);
end;

procedure TRdcSessionPanes.TabReleased(APane: Integer; AButton: TMouseButton; X, Y: Integer);
var
  lServer: TRdcServer;
begin
  if AButton <> mbMiddle then
    Exit;
  lServer := ServerAt(APane, X, Y);
  if (lServer <> nil) and Assigned(FOnCloseRequest) then
    FOnCloseRequest(Self, lServer);
end;

procedure TRdcSessionPanes.PrepareTabMenu(APane: Integer; const AMousePos: TPoint; var AHandled: Boolean);
begin
  // Het menu werkt op de tab waarop geklikt is (niet per se de actieve tab). Geen tab = geen menu.
  if (AMousePos.X < 0) and (AMousePos.Y < 0) then
    FMenuServer := ServerOf(APane) // via toetsenbord
  else
    FMenuServer := ServerAt(APane, AMousePos.X, AMousePos.Y);
  AHandled := FMenuServer = nil;
end;

end.
