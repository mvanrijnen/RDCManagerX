unit RdcmX.UI.SearchBox;

{
  Interposer for Vcl.WinXCtrls.TSearchBox (user request): while there is text, the button shows a cross and a click on
  it clears the search; with an empty box it is the usual magnifier. List this unit after Vcl.WinXCtrls in a uses
  clause, so a TSearchBox in that form's DFM is created as this class (no DFM change, no design-time package).
  Enter no longer fires OnInvokeSearch (the main form handles Enter in OnKeyDown: go to the first match).
}

interface

uses
  System.Classes,
  Vcl.Graphics, Vcl.WinXCtrls;

type
  TSearchBox = class(Vcl.WinXCtrls.TSearchBox)
  protected
    procedure Change; override;
    procedure DrawButton(ACanvas: TCanvas); override;
    procedure InvokeSearch; override;
    procedure KeyPress(var AKey: Char); override;
  end;

implementation

uses
  Winapi.Windows,
  System.Types,
  Vcl.Themes;

procedure TSearchBox.Change;
begin
  inherited;
  // Magnifier <-> cross.
  RepaintButton;
end;

procedure TSearchBox.DrawButton(ACanvas: TCanvas);
var
  lBack: TColor;
  lCenter: TPoint;
  lHalf: Integer;
  lLine: TColor;
  lRect: TRect;
  lStyle: TCustomStyleServices;
begin
  if Text = '' then
  begin
    inherited;
    Exit;
  end;
  // The button rect is the clip rect WMNCPaint set before calling us.
  lRect := ACanvas.ClipRect;
  if IsCustomStyleActive then
  begin
    lStyle := StyleServices(Self);
    lBack := lStyle.GetStyleColor(scEdit);
    lLine := lStyle.GetStyleFontColor(sfEditBoxTextNormal);
  end
  else
  begin
    lBack := clWindow;
    lLine := clWindowText;
  end;
  ACanvas.Brush.Color := lBack;
  ACanvas.FillRect(lRect);
  lCenter := lRect.CenterPoint;
  lHalf := MulDiv(4, CurrentPPI, 96);
  ACanvas.Pen.Color := lLine;
  ACanvas.Pen.Width := MulDiv(1, CurrentPPI, 96) + 1;
  ACanvas.MoveTo(lCenter.X - lHalf, lCenter.Y - lHalf);
  ACanvas.LineTo(lCenter.X + lHalf, lCenter.Y + lHalf);
  ACanvas.MoveTo(lCenter.X + lHalf, lCenter.Y - lHalf);
  ACanvas.LineTo(lCenter.X - lHalf, lCenter.Y + lHalf);
end;

procedure TSearchBox.InvokeSearch;
begin
  // Only a click on the button gets here (KeyPress swallows Enter): the cross clears the search.
  if Text <> '' then
  begin
    Text := '';
    if CanFocus then
      SetFocus;
  end
  else
    inherited;
end;

procedure TSearchBox.KeyPress(var AKey: Char);
begin
  if AKey = #13 then
    AKey := #0;
  inherited;
end;

end.
