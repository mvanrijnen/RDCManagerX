unit RdcmX.UI.PuttyImport;

{
  Choice of the PuTTY sessions to import (RdcmX.PuttyImport reads them): a check list of the importable SSH sessions,
  all checked, with the sessions that cannot be imported named below it. Built at runtime (no DFM), like
  RdcmX.UI.HostApproval.
}

interface

uses
  RdcmX.PuttyImport;

/// <summary>False on Cancel. aSelected: the checked importable sessions (may be empty).</summary>
function RdcSelectPuttySessions(const aSessions: TArray<TRdcPuttySession>; out aSelected: TArray<TRdcPuttySession>): Boolean;

implementation

uses
  System.Classes, System.SysUtils, System.UITypes,
  Vcl.CheckLst, Vcl.Controls, Vcl.ExtCtrls, Vcl.Forms, Vcl.StdCtrls,
  mvr.Core.Lang;

function SessionText(const aSession: TRdcPuttySession): string;
begin
  if aSession.UserName <> '' then
    Result := Format('%s  (%s@%s:%d)', [aSession.Name, aSession.UserName, aSession.Host, aSession.Port])
  else
    Result := Format('%s  (%s:%d)', [aSession.Name, aSession.Host, aSession.Port]);
end;

function RdcSelectPuttySessions(const aSessions: TArray<TRdcPuttySession>; out aSelected: TArray<TRdcPuttySession>): Boolean;
var
  lButtons: TPanel;
  lCancel: TButton;
  lForm: TForm;
  lImportable: TArray<TRdcPuttySession>;
  lIndex: Integer;
  lInfo: TLabel;
  lList: TCheckListBox;
  lOk: TButton;
  lSession: TRdcPuttySession;
  lSkipped: TLabel;
  lSkippedText: string;
begin
  aSelected := [];
  lImportable := [];
  lSkippedText := '';
  for lSession in aSessions do
    if lSession.SkipReason = '' then
      lImportable := lImportable + [lSession]
    else
      lSkippedText := lSkippedText + sLineBreak + Format(_('%s: %s'), [lSession.Name, lSession.SkipReason]);
  lForm := TForm.CreateNew(Application);
  try
    lForm.Caption := _('PuTTY-sessies importeren');
    lForm.Position := poMainFormCenter;
    lForm.BorderStyle := bsSizeable;
    lForm.BorderIcons := [biSystemMenu];
    lForm.ClientWidth := lForm.ScaleValue(560);
    lForm.ClientHeight := lForm.ScaleValue(420);
    lForm.Font.Name := 'Segoe UI';
    lForm.Font.Size := 9;
    lForm.ShowHint := True;

    lInfo := TLabel.Create(lForm);
    lInfo.Parent := lForm;
    lInfo.Align := alTop;
    lInfo.AlignWithMargins := True;
    lInfo.WordWrap := True;
    lInfo.Caption := _('De aangevinkte sessies worden SSH-servers in de groep "PuTTY". Hostnaam, poort, gebruiker en (OpenSSH-)sleutel worden overgenomen; wachtwoorden en vertrouwde hostsleutels niet: een onbekende hostsleutel vraagt ssh bij de eerste verbinding te bevestigen.');

    lButtons := TPanel.Create(lForm);
    lButtons.Parent := lForm;
    lButtons.Align := alBottom;
    lButtons.Height := lForm.ScaleValue(44);
    lButtons.BevelOuter := bvNone;

    lCancel := TButton.Create(lForm);
    lCancel.Parent := lButtons;
    lCancel.Caption := _('Annuleren');
    lCancel.ModalResult := mrCancel;
    lCancel.Cancel := True;
    lCancel.SetBounds(lForm.ClientWidth - lForm.ScaleValue(96), lForm.ScaleValue(9), lForm.ScaleValue(84), lForm.ScaleValue(26));
    lCancel.Anchors := [akTop, akRight];

    lOk := TButton.Create(lForm);
    lOk.Parent := lButtons;
    lOk.Caption := _('Importeren');
    lOk.ModalResult := mrOk;
    lOk.Default := True;
    lOk.Enabled := Length(lImportable) > 0;
    lOk.SetBounds(lForm.ClientWidth - lForm.ScaleValue(188), lForm.ScaleValue(9), lForm.ScaleValue(84), lForm.ScaleValue(26));
    lOk.Anchors := [akTop, akRight];

    if lSkippedText <> '' then
    begin
      lSkipped := TLabel.Create(lForm);
      lSkipped.Parent := lForm;
      lSkipped.Align := alBottom;
      lSkipped.AlignWithMargins := True;
      lSkipped.WordWrap := True;
      lSkipped.Caption := _('Niet te importeren:') + lSkippedText;
    end;

    lList := TCheckListBox.Create(lForm);
    lList.Parent := lForm;
    lList.Align := alClient;
    lList.AlignWithMargins := True;
    lList.Hint := _('Vink de sessies aan die je als SSH-server wilt toevoegen. Sessies die al in de groep PuTTY staan (zelfde host, poort en gebruiker) worden overgeslagen.');
    for lIndex := 0 to High(lImportable) do
    begin
      lList.Items.Add(SessionText(lImportable[lIndex]));
      lList.Checked[lIndex] := True;
    end;

    Result := lForm.ShowModal = mrOk;
    if Result then
      for lIndex := 0 to High(lImportable) do
        if lList.Checked[lIndex] then
          aSelected := aSelected + [lImportable[lIndex]];
  finally
    lForm.Free;
  end;
end;

end.
