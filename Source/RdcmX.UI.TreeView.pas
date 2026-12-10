unit RdcmX.UI.TreeView;

{
  Interposer for Vcl.ComCtrls.TTreeView. When the VCL recreates the tree's window (TCustomTreeView.CMSysColorChange
  calls RecreateWnd on every WM_SYSCOLORCHANGE, for example when a console session becomes an RDP session or the
  Windows colours change; also SetBorderStyle and similar), DestroyWnd frees every TTreeNode and CreateWnd builds new
  ones from a stream. Data pointers survive, TTreeNode references held elsewhere do not: they point to freed memory.
  OnNodesRecreating fires just before the nodes go away, OnNodesRecreated after the new ones exist, so the owner can
  drop and rebuild its references. List this unit after Vcl.ComCtrls in a uses clause, so a TTreeView in that form's
  DFM is created as this class (no DFM change, no design-time package).
}

interface

uses
  System.Classes,
  Vcl.ComCtrls, Vcl.Controls;

type
  TTreeView = class(Vcl.ComCtrls.TTreeView)
  private
    FOnNodesRecreated: TNotifyEvent;
    FOnNodesRecreating: TNotifyEvent;
  protected
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
  public
    // Before DestroyWnd frees the nodes of a window that will be recreated: drop every TTreeNode reference.
    property OnNodesRecreating: TNotifyEvent read FOnNodesRecreating write FOnNodesRecreating;
    // After CreateWnd: the nodes are new objects (same Data, texts, images and expanded state).
    property OnNodesRecreated: TNotifyEvent read FOnNodesRecreated write FOnNodesRecreated;
  end;

implementation

procedure TTreeView.CreateWnd;
begin
  inherited;
  if Assigned(FOnNodesRecreated) then
    FOnNodesRecreated(Self);
end;

procedure TTreeView.DestroyWnd;
begin
  if (csRecreating in ControlState) and Assigned(FOnNodesRecreating) then
    FOnNodesRecreating(Self);
  inherited;
end;

end.
