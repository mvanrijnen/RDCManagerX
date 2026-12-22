unit RdcmX.UI.CredentialPrompt;

{
  Vraagt het wachtwoord (en eventueel gebruikersnaam/domein voor deze verbinding).
  Met "Wachtwoorden onthouden" in Opties staat er een vinkje "Wachtwoord onthouden"; het opslaan zelf gebeurt
  door de aanroeper in Windows Referentiebeheer (RdcmX.Credentials). Het veld wordt na gebruik overschreven.
  Remembering user name and domain (user request) is separate from the password; never on by default. The caller
  stores them only on this PC (settings.json, issue #66; the first choice) or in the file (logon settings of the
  server or group).
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.SysUtils,
  Vcl.Controls, Vcl.ExtCtrls, Vcl.Forms, Vcl.Graphics, Vcl.StdCtrls;

type
  /// <summary>Where the prompt's user name and domain are remembered (issue #66).</summary>
  TRdcRememberUser = (ruNone, ruThisPc, ruFile);

  TfrmCredentialPrompt = class(TForm)
    lblInfo: TLabel;
    lblUser: TLabel;
    edtUser: TEdit;
    lblDomain: TLabel;
    edtDomain: TEdit;
    lblPassword: TLabel;
    edtPassword: TEdit;
    lblHint: TLabel;
    chkRemember: TCheckBox;
    cbRememberUser: TComboBox;
    pnlButtons: TPanel;
    btnOk: TButton;
    btnCancel: TButton;
    procedure FormShow(Sender: TObject);
  private
    procedure FocusFirstEmptyField;
  protected
    procedure DoCreate; override;
  public
    /// <summary>AShowRemember: vinkje "Wachtwoord onthouden" tonen (Opties); ARemember: begin- en eindstand daarvan.
    /// ARememberUser: whether and where to remember user name and domain (start and end state).</summary>
    class function Execute(const AServerCaption: string; var AUserName, ADomain: string; out APassword: string; AShowRemember: Boolean; var ARemember: Boolean; var ARememberUser: TRdcRememberUser): Boolean; static;
  end;

implementation

uses
  mvr.Core.Lang;

{$R *.dfm}

procedure TfrmCredentialPrompt.DoCreate;
begin
  // Translate the DFM texts before OnCreate runs.
  TranslateComponent(Self);
  inherited;
end;

class function TfrmCredentialPrompt.Execute(const AServerCaption: string; var AUserName, ADomain: string; out APassword: string; AShowRemember: Boolean; var ARemember: Boolean; var ARememberUser: TRdcRememberUser): Boolean;
var
  lForm: TfrmCredentialPrompt;
begin
  APassword := '';
  lForm := TfrmCredentialPrompt.Create(Application);
  try
    lForm.lblInfo.Caption := Format(_('Verbinden met %s'), [AServerCaption]);
    lForm.edtUser.Text := AUserName;
    lForm.edtDomain.Text := ADomain;
    lForm.chkRemember.Visible := AShowRemember;
    lForm.chkRemember.Checked := ARemember;
    lForm.cbRememberUser.Items.Add(_('Gebruikersnaam en domein niet onthouden'));
    lForm.cbRememberUser.Items.Add(_('Gebruikersnaam en domein onthouden op deze pc'));
    lForm.cbRememberUser.Items.Add(_('Gebruikersnaam en domein onthouden in het bestand'));
    lForm.cbRememberUser.ItemIndex := Ord(ARememberUser);
    if not AShowRemember then
      lForm.ClientHeight := lForm.ClientHeight - (lForm.chkRemember.Top - lForm.cbRememberUser.Top);
    if AShowRemember then
      lForm.lblHint.Caption := _('Onthouden: versleuteld in Windows Referentiebeheer, nooit in het bestand.')
    else
      lForm.lblHint.Caption := _('Het wachtwoord wordt niet opgeslagen.');
    Result := lForm.ShowModal = mrOk;
    if Result then
    begin
      AUserName := Trim(lForm.edtUser.Text);
      ADomain := Trim(lForm.edtDomain.Text);
      APassword := lForm.edtPassword.Text;
      ARemember := AShowRemember and lForm.chkRemember.Checked;
      if lForm.cbRememberUser.ItemIndex > 0 then
        ARememberUser := TRdcRememberUser(lForm.cbRememberUser.ItemIndex)
      else
        ARememberUser := ruNone;
    end;
    lForm.edtPassword.Text := '';
  finally
    lForm.Free;
  end;
end;

procedure TfrmCredentialPrompt.FormShow(Sender: TObject);
begin
  FocusFirstEmptyField;
end;

procedure TfrmCredentialPrompt.FocusFirstEmptyField;
begin
  // Eerste lege veld: gebruikersnaam als die ontbreekt, anders direct het wachtwoord.
  if edtUser.Text = '' then
    ActiveControl := edtUser
  else
    ActiveControl := edtPassword;
end;

end.
