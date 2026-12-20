unit RdcmX.UI.TailnetAudit;

{
  Shows the result of the Tailscale security check (issue #47; findings from RdcmX.TailnetAudit). Built at runtime
  (no DFM): a summary, the findings as read-only text, and Copy/Close.
}

interface

uses
  RdcmX.TailnetAudit;

procedure RdcShowTailnetAudit(const ANetworkName: string; const AFindings: TArray<TRdcAuditFinding>);

implementation

uses
  System.Classes, System.SysUtils, System.UITypes,
  Vcl.Clipbrd, Vcl.Controls, Vcl.ExtCtrls, Vcl.Forms, Vcl.Graphics, Vcl.StdCtrls,
  mvr.Core.Lang;

type
  TCopyHandler = class(TComponent)
  public
    Text: string;
    procedure CopyClick(Sender: TObject);
  end;

procedure TCopyHandler.CopyClick(Sender: TObject);
begin
  Clipboard.AsText := Text;
end;

function SummaryOf(const AFindings: TArray<TRdcAuditFinding>): string;
var
  lFinding: TRdcAuditFinding;
  lUnknown: Integer;
  lWarnings: Integer;
begin
  lWarnings := 0;
  lUnknown := 0;
  for lFinding in AFindings do
    case lFinding.Level of
      alWarning: Inc(lWarnings);
      alUnknown: Inc(lUnknown);
    end;
  if lWarnings > 0 then
    Result := Format(_('%d waarschuwing(en) gevonden. Los die op in de adminconsole van Tailscale en controleer daarna opnieuw.'), [lWarnings])
  else if lUnknown > 0 then
    Result := _('Geen waarschuwingen, maar niet alles kon worden gecontroleerd.')
  else
    Result := _('Geen waarschuwingen gevonden voor wat deze node kan zien.');
end;

procedure RdcShowTailnetAudit(const ANetworkName: string; const AFindings: TArray<TRdcAuditFinding>);
var
  lButtons: TPanel;
  lClose: TButton;
  lCopy: TButton;
  lForm: TForm;
  lHandler: TCopyHandler;
  lInfo: TLabel;
  lMemo: TMemo;
begin
  lForm := TForm.CreateNew(Application);
  try
    lForm.Caption := Format(_('Beveiliging van tailnet %s'), [ANetworkName]);
    lForm.Position := poMainFormCenter;
    lForm.BorderStyle := bsSizeable;
    lForm.BorderIcons := [biSystemMenu, biMaximize];
    lForm.ClientWidth := lForm.ScaleValue(640);
    lForm.ClientHeight := lForm.ScaleValue(460);
    lForm.Font.Name := 'Segoe UI';
    lForm.Font.Size := 9;
    lForm.ShowHint := True;

    lInfo := TLabel.Create(lForm);
    lInfo.Parent := lForm;
    lInfo.Align := alTop;
    lInfo.AlignWithMargins := True;
    lInfo.WordWrap := True;
    lInfo.Font.Style := [fsBold];
    lInfo.Caption := SummaryOf(AFindings);

    lButtons := TPanel.Create(lForm);
    lButtons.Parent := lForm;
    lButtons.Align := alBottom;
    lButtons.Height := lForm.ScaleValue(44);
    lButtons.BevelOuter := bvNone;

    lHandler := TCopyHandler.Create(lForm);
    lHandler.Text := Format(_('Beveiliging van tailnet %s'), [ANetworkName]) + sLineBreak + SummaryOf(AFindings) + sLineBreak + sLineBreak + RdcAuditReportText(AFindings);

    lClose := TButton.Create(lForm);
    lClose.Parent := lButtons;
    lClose.Caption := _('Sluiten');
    lClose.ModalResult := mrOk;
    lClose.Cancel := True;
    lClose.Default := True;
    lClose.SetBounds(lForm.ClientWidth - lForm.ScaleValue(96), lForm.ScaleValue(9), lForm.ScaleValue(84), lForm.ScaleValue(26));
    lClose.Anchors := [akTop, akRight];

    lCopy := TButton.Create(lForm);
    lCopy.Parent := lButtons;
    lCopy.Caption := _('Kopi'#235'ren');
    lCopy.Hint := _('Het rapport naar het klembord kopi'#235'ren.');
    lCopy.OnClick := lHandler.CopyClick;
    lCopy.SetBounds(lForm.ClientWidth - lForm.ScaleValue(188), lForm.ScaleValue(9), lForm.ScaleValue(84), lForm.ScaleValue(26));
    lCopy.Anchors := [akTop, akRight];

    lMemo := TMemo.Create(lForm);
    lMemo.Parent := lForm;
    lMemo.Align := alClient;
    lMemo.AlignWithMargins := True;
    lMemo.ReadOnly := True;
    lMemo.WordWrap := True;
    lMemo.ScrollBars := ssVertical;
    lMemo.Text := RdcAuditReportText(AFindings);

    lForm.ActiveControl := lClose;
    lForm.ShowModal;
  finally
    lForm.Free;
  end;
end;

end.
