unit RdcmX.UI.Properties;

{
  Eigenschappen-dialoog voor bestand, groep en server.

  - Algemeen (naam, hostnaam, opmerking, Wake-on-LAN voor servers) en Aanmelden (eigen gebruikersnaam/domein of
    een credential-profiel uit het bestand) staan in de DFM.
  - Alle andere instellingssecties zijn generieke tabbladen (RdcmX.UI.SectionPage), hier in BuildSectionPages
    opgebouwd: per tabblad het vinkje "Overnemen van ..." en velden die 1-op-1 op RDCMan-elementen zitten.
  - Er wordt gewerkt op een kopie (FWork); pas bij OK gaat alles naar de node.
  - Wachtwoorden worden nooit opgeslagen en staan dus niet in deze dialoog (ook niet voor de gateway).
  - encryptionSettings heeft geen tabblad: zonder opgeslagen wachtwoorden heeft die sectie geen functie; hij gaat
    ongewijzigd mee bij opslaan.
}

interface

uses
  Winapi.Messages, Winapi.Windows,
  System.Classes, System.Generics.Collections, System.SysUtils, System.UITypes,
  Vcl.ComCtrls, Vcl.Controls, Vcl.Dialogs, Vcl.ExtCtrls, Vcl.Forms, Vcl.Graphics, Vcl.StdCtrls,
  RdcmX.Model, RdcmX.Routes, RdcmX.UI.SectionPage;

type
  TRdcLogonChoice = record
    Custom: Boolean;
    Scope: TRdcProfileScope;
    ProfileName: string;
    Available: Boolean;
    /// <summary>"New local profile...": asks for a name.</summary>
    NewLocal: Boolean;
  end;

  TfrmProperties = class(TForm)
    pcPages: TPageControl;
    tsGeneral: TTabSheet;
    lblName: TLabel;
    edtName: TEdit;
    lblServer: TLabel;
    edtServer: TEdit;
    lblComment: TLabel;
    memComment: TMemo;
    gbWakeOnLan: TGroupBox;
    lblMac: TLabel;
    edtMac: TEdit;
    lblWolBroadcast: TLabel;
    edtWolBroadcast: TEdit;
    lblWolPort: TLabel;
    edtWolPort: TEdit;
    lblWolHint: TLabel;
    tsLogon: TTabSheet;
    chkLogonInherit: TCheckBox;
    lblProfile: TLabel;
    cbProfile: TComboBox;
    lblUser: TLabel;
    edtUser: TEdit;
    lblDomain: TLabel;
    edtDomain: TEdit;
    lblLogonHint: TLabel;
    gbLocalLogon: TGroupBox;
    chkLocalLogon: TCheckBox;
    lblLocalUser: TLabel;
    edtLocalUser: TEdit;
    lblLocalDomain: TLabel;
    edtLocalDomain: TEdit;
    lblLocalHint: TLabel;
    pnlButtons: TPanel;
    btnOk: TButton;
    btnCancel: TButton;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormShow(Sender: TObject);
    procedure edtNameChange(Sender: TObject);
    procedure edtServerChange(Sender: TObject);
    procedure chkLogonInheritClick(Sender: TObject);
    procedure cbProfileChange(Sender: TObject);
    procedure chkLocalLogonClick(Sender: TObject);
  private
    FNode: TRdcNode;
    FContext: TRdcGroup;
    FWork: TRdcNodeSettings;
    FPages: TObjectList<TRdcSectionPage>;
    FDisplayPage: TRdcSectionPage;
    FExperiencePage: TRdcSectionPage;
    FAdPage: TRdcSectionPage;
    /// <summary>Servers only: the Type tab (protocol) and its choice box.</summary>
    FProtocolPage: TRdcSectionPage;
    FProtocolCombo: TComboBox;
    FSshPage: TRdcSectionPage;
    FPsRemotingPage: TRdcSectionPage;
    FRoutePage: TRdcSectionPage;
    FSpeedCombo: TComboBox;
    FSpeedChangedByPage: TNotifyEvent;
    FInitialDisplayMode: string;
    FLogonChoices: TArray<TRdcLogonChoice>;
    FLoading: Boolean;
    FServerFollowsName: Boolean;
    FSyncingServer: Boolean;
    /// <summary>Route tab: element name -> id of the route provider that owns the field.</summary>
    FRouteFieldOwners: TDictionary<string, string>;
    procedure FocusFirstField;
    procedure SyncServerWithName;
    procedure ServerEditedByUser;
    function ValidateInput: Boolean;
    function ValidateGeneral: Boolean;
    function ValidatePages: Boolean;
    procedure ShowInvalid(APage: TTabSheet; AControl: TWinControl; const AMessage: string);
    function InheritedGroup(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
    function InheritCaption: string;
    function ProfilesFile: TRdcFile;
    function AddPage(const ACaption: string; AClass: TRdcSettingsGroupClass): TRdcSectionPage;
    procedure BuildSectionPages;
    procedure BuildRoutePage;
    procedure BuildExperiencePage;
    procedure BuildAdPage;
    procedure BuildProtocolPage;
    procedure BuildSshPage;
    procedure BuildPsRemotingPage;
    procedure ProtocolPageChanged(ASender: TObject);
    /// <summary>Shows only the tabs and fields that matter for the chosen protocol (servers only).</summary>
    procedure ApplyProtocolLayout;
    function SelectedProtocol: string;
    function ValidateSshPage: Boolean;
    function ValidatePsRemotingPage: Boolean;
    function ValidateShellStart: Boolean;
    procedure cbConnectionSpeedChange(Sender: TObject);
    procedure ApplyExperiencePreset;
    procedure ApplyFieldHints;
    procedure SyncRemoteDesktopWithDisplayMode;
    procedure LoadGeneral;
    procedure LoadWakeOnLan;
    procedure SaveGeneral;
    procedure SaveWakeOnLan;
    procedure BuildLogonChoices(ASettings: TRdcLogonCredentials; const AExtraLocal: string);
    function SelectedLogonChoice: TRdcLogonChoice;
    /// <summary>ASelectLocal: select that local profile (a new one not stored yet) instead of the node's choice.</summary>
    procedure ShowLogon(const ASelectLocal: string = '');
    function LogonChoiceEditable(const AChoice: TRdcLogonChoice): Boolean;
    procedure AddNewLocalProfile;
    procedure SaveLocalProfile;
    procedure ShowLogonValues(ASettings: TRdcLogonCredentials);
    procedure LogonInheritChanged;
    procedure LogonChoiceChanged;
    procedure SaveLogon(ASettings: TRdcLogonCredentials);
    procedure SaveLogonSection;
    /// <summary>"Only on this PC" (issue #66): the node's own logon from RdcLocalLogons, and who applies now.</summary>
    procedure LoadLocalLogon;
    procedure LocalLogonChanged;
    function ValidateLocalLogon: Boolean;
    procedure SaveLocalLogon;
    procedure LoadFromNode;
    procedure SaveToNode;
  protected
    procedure DoCreate; override;
  public
    /// <summary>AContext: de groep waarvan geërfd wordt (bij een nieuwe node de toekomstige parent).</summary>
    class function Execute(ANode: TRdcNode; AContext: TRdcGroup): Boolean; static;
  end;

implementation

uses
  mvr.Core.Lang,
  RdcmX.AdSync, RdcmX.Terminal.Commands, RdcmX.WakeOnLan;

type
  /// <summary>IRdcRouteFields on the route tab: adds a provider's fields to the page and records which route owns
  /// them (for FieldApplies). Sections other than rdcmxRoute are added to the tab on first use, under its one
  /// inherit box.</summary>
  TRdcRouteFieldsAdapter = class(TInterfacedObject, IRdcRouteFields)
  private
    FPage: TRdcSectionPage;
    FWork: TRdcNodeSettings;
    FInheritedGroup: TFunc<TRdcSettingsGroupClass, TRdcSettingsGroup>;
    FOwners: TDictionary<string, string>;
    FAdded: TList<TRdcSettingsGroup>;
    FRouteId: string;
    procedure Own(const AElement: string);
  public
    constructor Create(APage: TRdcSectionPage; AWork: TRdcNodeSettings; const AInheritedGroup: TFunc<TRdcSettingsGroupClass, TRdcSettingsGroup>; AOwners: TDictionary<string, string>);
    destructor Destroy; override;
    /// <summary>Following fields belong to route ARouteId, in the rdcmxRoute section.</summary>
    procedure BeginRoute(const ARouteId: string);
    procedure UseSection(AClass: TRdcSettingsGroupClass);
    procedure AddCheck(const AElement, ACaption, AHint: string);
    procedure AddText(const AElement, ACaption, AHint: string);
    procedure AddChoice(const AElement, ACaption: string; const AValues, ACaptions: array of string; const AHint: string);
    procedure AddHint(const AText: string);
  end;

constructor TRdcRouteFieldsAdapter.Create(APage: TRdcSectionPage; AWork: TRdcNodeSettings; const AInheritedGroup: TFunc<TRdcSettingsGroupClass, TRdcSettingsGroup>; AOwners: TDictionary<string, string>);
begin
  inherited Create;
  FPage := APage;
  FWork := AWork;
  FInheritedGroup := AInheritedGroup;
  FOwners := AOwners;
  FAdded := TList<TRdcSettingsGroup>.Create;
  FAdded.Add(FWork.Route);
end;

destructor TRdcRouteFieldsAdapter.Destroy;
begin
  FAdded.Free;
  inherited Destroy;
end;

procedure TRdcRouteFieldsAdapter.BeginRoute(const ARouteId: string);
begin
  FRouteId := ARouteId;
  FPage.UseSection(FWork.Route);
end;

procedure TRdcRouteFieldsAdapter.UseSection(AClass: TRdcSettingsGroupClass);
var
  lWork: TRdcSettingsGroup;
begin
  lWork := FWork.Find(AClass);
  if FAdded.Contains(lWork) then
    FPage.UseSection(lWork)
  else
  begin
    FPage.AddSection(lWork, FInheritedGroup(AClass));
    FAdded.Add(lWork);
  end;
end;

procedure TRdcRouteFieldsAdapter.Own(const AElement: string);
begin
  // Element names are unique on the tab: a second route cannot take over a field of another.
  if FOwners.ContainsKey(AElement) or SameText(AElement, 'route') or SameText(AElement, 'ping') then
    raise EArgumentException.CreateFmt('Route field "%s" is already in use', [AElement]);
  FOwners.Add(AElement, FRouteId);
end;

procedure TRdcRouteFieldsAdapter.AddCheck(const AElement, ACaption, AHint: string);
begin
  Own(AElement);
  FPage.AddCheck(AElement, ACaption);
  FPage.SetHint(AElement, AHint);
end;

procedure TRdcRouteFieldsAdapter.AddText(const AElement, ACaption, AHint: string);
begin
  Own(AElement);
  FPage.AddText(AElement, ACaption);
  FPage.SetHint(AElement, AHint);
end;

procedure TRdcRouteFieldsAdapter.AddChoice(const AElement, ACaption: string; const AValues, ACaptions: array of string; const AHint: string);
begin
  Own(AElement);
  FPage.AddChoice(AElement, ACaption, AValues, ACaptions);
  FPage.SetHint(AElement, AHint);
end;

procedure TRdcRouteFieldsAdapter.AddHint(const AText: string);
begin
  FPage.AddHint(AText);
end;

{$R *.dfm}

function TryParseDesktopSize(const AText: string; out AWidth, AHeight: Integer): Boolean;
var
  lParts: TArray<string>;
begin
  // Zelfde notatie als RDCMan: "1920 x 1080".
  lParts := AText.ToLower.Split(['x']);
  Result := (Length(lParts) = 2) and TryStrToInt(Trim(lParts[0]), AWidth) and TryStrToInt(Trim(lParts[1]), AHeight) and (AWidth >= 200) and (AHeight >= 200) and (AWidth <= 8192) and (AHeight <= 8192);
end;

class function TfrmProperties.Execute(ANode: TRdcNode; AContext: TRdcGroup): Boolean;
var
  lForm: TfrmProperties;
begin
  lForm := TfrmProperties.Create(Application);
  try
    lForm.FNode := ANode;
    lForm.FContext := AContext;
    lForm.LoadFromNode;
    Result := lForm.ShowModal = mrOk;
    if Result then
      lForm.SaveToNode;
  finally
    lForm.Free;
  end;
end;

procedure TfrmProperties.DoCreate;
begin
  // Translate the DFM texts before OnCreate runs.
  TranslateComponent(Self);
  inherited;
end;

procedure TfrmProperties.FormCreate(Sender: TObject);
begin
  FWork := TRdcNodeSettings.Create(True);
  FPages := TObjectList<TRdcSectionPage>.Create(True);
  FRouteFieldOwners := TDictionary<string, string>.Create;
  pcPages.ActivePage := tsGeneral;
end;

procedure TfrmProperties.FormDestroy(Sender: TObject);
begin
  FPages.Free;
  FRouteFieldOwners.Free;
  FWork.Free;
end;

procedure TfrmProperties.FormShow(Sender: TObject);
begin
  FocusFirstField;
end;

procedure TfrmProperties.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := (ModalResult <> mrOk) or ValidateInput;
end;

procedure TfrmProperties.edtNameChange(Sender: TObject);
begin
  SyncServerWithName;
end;

procedure TfrmProperties.edtServerChange(Sender: TObject);
begin
  ServerEditedByUser;
end;

procedure TfrmProperties.chkLogonInheritClick(Sender: TObject);
begin
  LogonInheritChanged;
end;

procedure TfrmProperties.chkLocalLogonClick(Sender: TObject);
begin
  LocalLogonChanged;
end;

procedure TfrmProperties.cbProfileChange(Sender: TObject);
begin
  LogonChoiceChanged;
end;

{ Algemeen }

procedure TfrmProperties.FocusFirstField;
begin
  // Always start on the first field (not on the tabs): for a server the type, otherwise the name.
  if FProtocolPage <> nil then
  begin
    pcPages.ActivePage := FProtocolPage.Sheet;
    ActiveControl := FProtocolCombo;
  end
  else
  begin
    pcPages.ActivePage := tsGeneral;
    ActiveControl := edtName;
  end;
end;

procedure TfrmProperties.SyncServerWithName;
begin
  // Nieuwe server: de hostnaam loopt mee met de naam, tot de hostnaam zelf wordt aangepast.
  if FLoading or not FServerFollowsName then
    Exit;
  FSyncingServer := True;
  try
    edtServer.Text := edtName.Text;
  finally
    FSyncingServer := False;
  end;
end;

procedure TfrmProperties.ServerEditedByUser;
begin
  if not FLoading and not FSyncingServer then
    FServerFollowsName := False;
end;

function TfrmProperties.InheritedGroup(AClass: TRdcSettingsGroupClass): TRdcSettingsGroup;
begin
  if FContext <> nil then
    Result := FContext.Effective(AClass)
  else
    Result := TRdcNode.AppDefaults.Find(AClass);
end;

function TfrmProperties.InheritCaption: string;
begin
  if FContext = nil then
    Result := _('Overnemen van standaardinstellingen')
  else
    Result := Format(_('Overnemen van bovenliggende groep (%s)'), [FContext.Caption]);
end;

function TfrmProperties.ProfilesFile: TRdcFile;
begin
  // Bij een nieuwe node hangt die nog niet in de boom: dan het bestand van de toekomstige parent.
  if FContext <> nil then
    Result := FContext.RdcFile
  else
    Result := FNode.RdcFile;
end;

procedure TfrmProperties.LoadGeneral;
var
  lIsServer: Boolean;
begin
  lIsServer := FNode is TRdcServer;
  if FNode is TRdcFile then
    Caption := _('Eigenschappen van bestand')
  else if lIsServer then
    Caption := _('Eigenschappen van server')
  else
    Caption := _('Eigenschappen van groep');
  lblServer.Visible := lIsServer;
  edtServer.Visible := lIsServer;
  gbWakeOnLan.Visible := lIsServer;
  // Server: "Naam" = weergavenaam (optioneel), "Servernaam" = hostnaam. Groep: "Naam" = groepsnaam.
  if lIsServer then
  begin
    lblName.Caption := _('Weergavenaam');
    edtName.Text := TRdcServer(FNode).DisplayName;
    edtServer.Text := FNode.Name;
    FServerFollowsName := FNode.Name = ''; // nieuwe server
  end
  else
    edtName.Text := FNode.Name;
  memComment.Text := FNode.Comment;
  LoadWakeOnLan;
end;

procedure TfrmProperties.LoadWakeOnLan;
begin
  edtMac.Text := FWork.Host.MacAddress;
  edtWolBroadcast.Text := FWork.Host.WolBroadcast;
  edtWolPort.Text := IntToStr(FWork.Host.WolPort);
end;

procedure TfrmProperties.SaveGeneral;
begin
  if FNode is TRdcServer then
  begin
    FNode.Name := Trim(edtServer.Text);
    if SameText(Trim(edtName.Text), FNode.Name) then
      TRdcServer(FNode).DisplayName := ''
    else
      TRdcServer(FNode).DisplayName := Trim(edtName.Text);
    SaveWakeOnLan;
  end
  else
    FNode.Name := Trim(edtName.Text);
  FNode.Comment := memComment.Text;
end;

procedure TfrmProperties.SaveWakeOnLan;
var
  lHost: TRdcxHostSettings;
  lMac: TRdcMacAddress;
begin
  lHost := FWork.Host;
  if Trim(edtMac.Text) = '' then
  begin
    // Geen MAC-adres = geen eigen sectie (komt dan ook niet in de sidecar).
    lHost.Inherit := True;
    lHost.Clear;
    Exit;
  end;
  TRdcWakeOnLan.TryParseMac(edtMac.Text, lMac); // al gevalideerd
  lHost.Inherit := False;
  if lHost.MacAddress <> TRdcWakeOnLan.FormatMac(lMac) then
    lHost.MacAddress := TRdcWakeOnLan.FormatMac(lMac);
  if lHost.WolBroadcast <> Trim(edtWolBroadcast.Text) then
    lHost.WolBroadcast := Trim(edtWolBroadcast.Text);
  if lHost.WolPort <> StrToInt(edtWolPort.Text) then
    lHost.WolPort := StrToInt(edtWolPort.Text);
end;

{ Tabbladen per sectie }

function TfrmProperties.AddPage(const ACaption: string; AClass: TRdcSettingsGroupClass): TRdcSectionPage;
begin
  Result := TRdcSectionPage.Create(pcPages, ACaption, InheritCaption, FWork.Find(AClass), InheritedGroup(AClass));
  FPages.Add(Result);
end;

procedure TfrmProperties.ApplyFieldHints;
var
  lPage: TRdcSectionPage;
begin
  // Uitleg (tooltip) bij elk veld van de generieke tabbladen.
  for lPage in FPages do
  begin
    lPage.SetHint('port', _('TCP-poort van Extern bureaublad op de server (standaard 3389).'));
    lPage.SetHint('connectToConsole', _('Verbinden met de beheersessie (console) in plaats van een nieuwe sessie, zoals mstsc /admin.'));
    lPage.SetHint('startProgram', _('Programma dat na het aanmelden start in plaats van het bureaublad (alleen als de server dat toestaat).'));
    lPage.SetHint('workingDir', _('Map waarin het startprogramma begint.'));
    lPage.SetHint('loadBalanceInfo', _('Routeringsinformatie voor een RD Connection Broker (load balancing). Meestal leeg laten.'));
    lPage.SetHint('route', _('Hoe de server bereikt wordt: rechtstreeks (eventueel via de RDCMan-gateway), via een Tailscale-netwerk, of via een RDP-gateway uit de lijst. Alleen de velden van de gekozen route zijn actief.'));
    lPage.SetHint('ping', _('Op de achtergrond controleren of de server bereikbaar is (ping, anders de RDP-poort). In de boom: groen = bereikbaar, rood = niet bereikbaar, oranje = andere computer op dat adres. Interval: Bestand > Opties.'));
    lPage.SetHint('displayMode', _('Dynamisch: de resolutie volgt het vak of venster. Venstergrootte: vast op de grootte bij verbinden. Vaste grootte: de afmeting hieronder. Of volledig scherm.'));
    lPage.SetHint('desktopScale', _('Schaal (DPI) in de sessie. Automatisch volgt de monitor waarop RDCManagerX staat. In dynamische modus meteen toegepast.'));
    lPage.SetHint('size', _('Afmeting bij "Vaste grootte", als breedte x hoogte (bijv. 1920 x 1080).'));
    lPage.SetHint('colorDepth', _('Kleurdiepte van de sessie; 32 bits is standaard.'));
    lPage.SetHint('smartSizeDockedWindows', _('Bij venstergrootte of vaste grootte de inhoud schalen zodat hij in het vak past (niet nodig bij dynamisch).'));
    lPage.SetHint('resizeDebounceMs', _('Hoe lang na het wijzigen van de venstergrootte gewacht wordt voordat de resolutie wordt aangepast.'));
    lPage.SetHint('reconnectOnResizeFallback', _('Ondersteunt de server geen dynamische resolutie, dan opnieuw verbinden met de nieuwe afmeting.'));
    lPage.SetHint('audioRedirection', _('Waar het geluid uit de sessie wordt afgespeeld.'));
    lPage.SetHint('audioRedirectionQuality', _('Geluidskwaliteit; hoger kost meer bandbreedte.'));
    lPage.SetHint('audioCaptureRedirection', _('De microfoon van deze pc in de sessie gebruiken.'));
    lPage.SetHint('keyboardHook', _('Waar Windows-toetscombinaties (zoals Alt+Tab en de Windows-toets) heengaan.'));
    lPage.SetHint('redirectClipboard', _('Kopiëren en plakken tussen deze pc en de sessie (tekst en bestanden). De server moet dit toestaan.'));
    lPage.SetHint('redirectDrives', _('Stations van deze pc beschikbaar maken in de sessie.'));
    lPage.SetHint('redirectPrinters', _('Printers van deze pc gebruiken in de sessie.'));
    lPage.SetHint('redirectPorts', _('COM- en LPT-poorten van deze pc doorgeven aan de sessie.'));
    lPage.SetHint('redirectSmartCards', _('Smartcards van deze pc gebruiken in de sessie (ook om aan te melden).'));
    lPage.SetHint('startFolder', _('Map waarin de shell start, bijv. C:\Projecten\MijnApp of ~\Documents. Leeg = je profielmap. Alleen een lokaal pad (een verbonden netwerkstation zoals W: mag).'));
    lPage.SetHint('runAsAdmin', _('Start deze shell met beheerdersrechten in een eigen venster. Windows vraagt bij elke start toestemming (UAC); je RDP-sessies en andere tabbladen lopen gewoon door. Een netwerkstation (zoals W:) is in een administratorvenster meestal niet zichtbaar. Staat dit in een bestand van iemand anders, dan vraagt RDCManagerX het eerst aan je.'));
    lPage.SetHint('startCommand', _('Opdracht die de shell meteen uitvoert, bijv. claude om Claude Code in die map te starten. Daarna blijft de shell open. Een opdracht uit een bestand van iemand anders wordt de eerste keer eerst aan je voorgelegd.'));
    lPage.SetHint('userName', _('Gebruiker op de SSH-server (ssh -l). Leeg = de gebruiker uit je ssh-config of je Windows-gebruikersnaam.'));
    lPage.SetHint('identityFile', _('Privésleutel voor deze server (ssh -i), als lokaal pad, bijv. ~\.ssh\id_ed25519. Leeg = ssh-agent en de standaardsleutels in ~\.ssh. RDCManagerX leest de sleutel zelf nooit.'));
    lPage.SetHint('sshAgent', _('Welke SSH-agent ssh gebruikt. Pageant (PuTTY 0.75 of nieuwer) moet al draaien met de sleutel erin; dan kan ook een .ppk als sleutelbestand blijven staan, want de sleutel komt uit Pageant. Geen = alleen het sleutelbestand of een wachtwoord.'));
    lPage.SetHint('jumpHost', _('Via een tussenserver verbinden (ssh -J), als [gebruiker@]host[:poort]. Leeg = rechtstreeks.'));
    lPage.SetHint('protocol', _('Extern bureaublad: een RDP-sessie naar de server. SSH: een terminal op de server via de OpenSSH-client van Windows. PowerShell remoting: een PowerShell-sessie op de server via WinRM (Enter-PSSession). Lokale shell: cmd of PowerShell op deze pc (het hostnaamveld wordt dan niet gebruikt).'));
    lPage.SetHint('transport', _('HTTPS gebruikt het certificaat van de WinRM-listener op de server. HTTP werkt zonder certificaat; WinRM versleutelt de berichten dan zelf (Kerberos of NTLM).'));
    lPage.SetHint('remotePort', _('Alleen invullen als de WinRM-listener op een andere poort staat; 0 = 5986 (HTTPS) of 5985 (HTTP).'));
    lPage.SetHint('psAuthentication', _('Standaard: Windows kiest (Kerberos in een domein, anders NTLM). Kerberos: alleen Kerberos, dus geen terugval op NTLM.'));
    lPage.SetHint('lapsEnabled', _('Haalt bij elke verbinding het wachtwoord van de lokale beheerder uit AD: eerst msLAPS-EncryptedPassword (ontsleuteld als je dat mag), dan msLAPS-Password, dan ms-Mcs-AdmPwd (Legacy LAPS). Je account heeft leesrecht op die attributen nodig.'));
    lPage.SetHint('lapsLegacyAccount', _('Legacy LAPS slaat geen accountnaam op: met welk lokaal account wordt aangemeld (standaard Administrator). Windows LAPS geeft de naam zelf mee.'));
    lPage.SetHint('lapsServer', _('Leeg = het domein uit de volledige servernaam, of anders het domein van deze pc. Een domeincontroller moet bij het domein van de server horen.'));
    lPage.SetHint('lapsUser', _('Ander account om AD mee te lezen, bijv. CONTOSO\laps-lezer of laps-lezer@contoso.com. Het wachtwoord wordt bij elke verbinding gevraagd en niet bewaard. Leeg = je eigen Windows-account.'));
    lPage.SetHint('remoteUser', _('Account op de server, bijv. CONTOSO\beheerder. Leeg = je eigen Windows-account. Het wachtwoord vraagt het tabblad bij het verbinden.'));
    lPage.SetHint('configurationName', _('Sessieconfiguratie op de server (bijv. een JEA-eindpunt). Leeg = de standaard (microsoft.powershell).'));
    lPage.SetHint('client', _('Met welke PowerShell op deze pc Enter-PSSession draait. PowerShell 7 moet geïnstalleerd zijn.'));
    lPage.SetHint('shell', _('Welke shell start bij een lokale shell. PowerShell 7 moet geïnstalleerd zijn (standaardinstallatie, onder Program Files).'));
    lPage.SetHint('ouDn', _('Distinguished name van de OU, bijv. OU=Computers,DC=contoso,DC=com. Leeg = geen koppeling.'));
    lPage.SetHint('server', _('Domeincontroller of domein om te bevragen; leeg = het domein van deze pc.'));
    lPage.SetHint('subOus', _('Aan: elke sub-OU wordt een subgroep. Uit: alle computers direct in deze groep.'));
    lPage.SetHint('skipDisabled', _('Computeraccounts die in AD zijn uitgeschakeld niet tonen.'));
    lPage.SetHint('nameFilter', _('Alleen computers waarvan de naam hierop past (* en ? als jokertekens); leeg = alle.'));
    lPage.SetHint('dnsSuffixes', _('DNS-namen van computers moeten eindigen op het domein van de OU (de DC=-delen) of op een van deze suffixen, gescheiden door ; (bijv. corp.contoso.com). Andere namen worden overgeslagen en gemeld.'));
    lPage.SetHint('refreshOnOpen', _('Bij het openen van het bestand automatisch verversen (alleen als deze OU op deze pc al eens is goedgekeurd).'));
    lPage.SetHint('connectionSpeed', _('Snelheid van de verbinding met deze server. Bij een keuze worden de vinkjes hieronder gezet zoals in Verbinding met extern bureaublad (mstsc); u kunt ze daarna aanpassen.'));
    lPage.SetHint('desktopBackground', _('Achtergrondafbeelding van het externe bureaublad tonen (kost bandbreedte).'));
    lPage.SetHint('fontSmoothing', _('ClearType-lettertypen in de sessie.'));
    lPage.SetHint('desktopComposition', _('Transparantie en andere effecten van het externe bureaublad.'));
    lPage.SetHint('showWindowContents', _('De inhoud van een venster tonen terwijl u het versleept, in plaats van alleen de rand.'));
    lPage.SetHint('menuAnimations', _('Menu''s en vensters geanimeerd openen en sluiten.'));
    lPage.SetHint('visualStyles', _('Vensters, knoppen en menu''s in de stijl van Windows tonen.'));
    lPage.SetHint('bitmapCaching', _('Veelgebruikte beelden op deze pc bewaren zodat ze niet opnieuw worden verstuurd (sneller bij een trage verbinding).'));
    lPage.SetHint('autoReconnect', _('Automatisch opnieuw verbinden als de netwerkverbinding kort wegvalt.'));
    lPage.SetHint('connectTimeout', _('Hoe lang de RDP-client wacht tot de verbinding (ook via een RD Gateway) tot stand komt, in seconden (hoogstens 600). 0 = de standaard van Windows (ongeveer 2 minuten).'));
    lPage.SetHint('keepAlive', _('Stuurt af en toe een kleine muisbeweging naar de sessie zolang u er niet in werkt, zodat de server niet vergrendelt of de schermbeveiliging start. Houdt ook de netwerkverbinding actief.'));
    lPage.SetHint('redirectPnpDevices', _('Plug-and-play-apparaten (bijv. camera of telefoon) doorgeven aan de sessie.'));
    lPage.SetHint('authentication', _('Wat te doen als het certificaat van de server niet geverifieerd kan worden: toch verbinden, niet verbinden, of waarschuwen (aanbevolen).'));
  end;
  // "port" is also an element of the SSH tab: there it is the SSH port, not the RDP port.
  if FSshPage <> nil then
    FSshPage.SetHint('port', _('TCP-poort van de SSH-server (standaard 22).'));
end;

procedure TfrmProperties.BuildExperiencePage;
begin
  // As the Experience tab of mstsc (user request). Choosing a connection speed sets the check boxes like mstsc.
  FExperiencePage := AddPage(_('Gebruikerservaring'), TRdcxExperienceSettings);
  FSpeedCombo := FExperiencePage.AddChoice('connectionSpeed', _('Verbindingssnelheid'), cRdcConnectionSpeedNames,
    [_('Automatisch detecteren'), _('Modem (56 kbps)'), _('Breedband met lage snelheid (256 kbps - 2 Mbps)'), _('Satelliet (2 - 16 Mbps met hoge latentie)'),
     _('Breedband met hoge snelheid (2 - 10 Mbps)'), _('WAN (10 Mbps of hoger met hoge latentie)'), _('LAN (10 Mbps of hoger)')]);
  FSpeedChangedByPage := FSpeedCombo.OnChange;
  FSpeedCombo.OnChange := cbConnectionSpeedChange;
  FExperiencePage.AddCheck('desktopBackground', _('Bureaubladachtergrond'));
  FExperiencePage.AddCheck('fontSmoothing', _('Lettertypen vloeiend maken'));
  FExperiencePage.AddCheck('desktopComposition', _('Bureaubladsamenstelling'));
  FExperiencePage.AddCheck('showWindowContents', _('Vensterinhoud tijdens slepen weergeven'));
  FExperiencePage.AddCheck('menuAnimations', _('Animatie van menu''s en vensters'));
  FExperiencePage.AddCheck('visualStyles', _('Visuele stijlen'));
  FExperiencePage.AddCheck('bitmapCaching', _('Bitmapafbeeldingen in permanente cache plaatsen'));
  FExperiencePage.AddCheck('autoReconnect', _('Opnieuw verbinding maken als de verbinding wordt verbroken'));
  FExperiencePage.AddCheck('keepAlive', _('Sessie actief houden (vergrendelen en schermbeveiliging op de server voorkomen)'));
  FExperiencePage.AddNumber('connectTimeout', _('Time-out verbinden (seconden, 0 = standaard)'), 0, cRdcMaxConnectTimeout);
  FExperiencePage.AddHint(_('Bij "Automatisch detecteren" past de server de weergave aan de verbinding aan. Wijzigingen gelden bij de volgende verbinding.'));
end;

procedure TfrmProperties.BuildProtocolPage;
var
  lPage: TRdcSectionPage;
begin
  // What the server is: RDP, SSH or a local shell. Does not inherit (like Wake-on-LAN): no inherit check box, defaults
  // as the start, saved only when it is not RDP (SaveToNode). The first tab: it decides which other tabs matter.
  FWork.Protocol.Inherit := False;
  lPage := TRdcSectionPage.Create(pcPages, _('Type'), '', FWork.Protocol, TRdcNode.AppDefaults.Protocol);
  FPages.Add(lPage);
  FProtocolPage := lPage;
  lPage.HideInherit;
  lPage.Sheet.PageIndex := 0;
  FProtocolCombo := lPage.AddChoice('protocol', _('Soort verbinding'), [cRdcProtocolRdp, cRdcProtocolSsh, cRdcProtocolPsRemoting, cRdcProtocolShell], [_('Extern bureaublad (RDP)'), 'SSH', _('PowerShell remoting (WinRM)'), _('Lokale shell in een terminaltabblad')]);
  lPage.AddChoice('shell', _('Shell'), [cRdcShellPowerShell, cRdcShellPwsh, cRdcShellCmd], ['Windows PowerShell', 'PowerShell 7 (pwsh)', _('Opdrachtprompt (cmd)')]);
  lPage.AddText('startCommand', _('Opdracht bij starten (optioneel)'), 300);
  lPage.AddText('startFolder', _('Starten in map (optioneel)'), 300);
  lPage.AddCheck('runAsAdmin', _('Als administrator (apart venster, met UAC-vraag)'));
  lPage.AddHint(_('Alleen de tabbladen die bij het gekozen type horen zijn zichtbaar. SSH gebruikt de OpenSSH-client van Windows, PowerShell remoting Enter-PSSession; een lokale shell draait op deze pc. Ze openen in een terminaltabblad naast de RDP-sessies.'));
  lPage.FieldApplies :=
    function(const AElement: string): Boolean
    begin
      // Shell, folder and start command only for a local shell.
      Result := ((AElement <> 'shell') and (AElement <> 'startFolder') and (AElement <> 'startCommand') and (AElement <> 'runAsAdmin')) or SameText(lPage.FieldValue('protocol'), cRdcProtocolShell);
    end;
  lPage.OnChanged := ProtocolPageChanged;
end;

procedure TfrmProperties.BuildSshPage;
begin
  // Inherits, so a group can set the user and port for all its SSH servers.
  FSshPage := AddPage('SSH', TRdcxSshSettings);
  FSshPage.AddNumber('port', _('Poort'), 1, 65535);
  FSshPage.AddText('userName', _('Gebruikersnaam'), 200);
  FSshPage.AddText('identityFile', _('Sleutelbestand (optioneel)'), 300);
  FSshPage.AddText('jumpHost', _('Jump host (optioneel)'), 300);
  FSshPage.AddChoice('sshAgent', _('Agent'), [cRdcSshAgentDefault, cRdcSshAgentPageant, cRdcSshAgentNone], [_('Windows OpenSSH-agent (standaard)'), 'Pageant (PuTTY)', _('Geen')]);
  FSshPage.AddHint(_('Sleutels uit ssh-agent en ~\.ssh werken vanzelf. Een wachtwoord typ je in het tabblad; het wordt nergens bewaard. Een onbekende hostsleutel vraagt ssh in het tabblad te bevestigen; een gewijzigde sleutel weigert ssh.'));
end;

procedure TfrmProperties.BuildPsRemotingPage;
begin
  // Inherits, so a group can set transport, authentication and user for all its servers.
  FPsRemotingPage := AddPage('PowerShell remoting', TRdcxPsRemotingSettings);
  FPsRemotingPage.AddChoice('transport', _('Transport'), [cRdcPsTransportHttps, cRdcPsTransportHttp], [_('HTTPS (poort 5986)'), _('HTTP (poort 5985, versleuteld via Kerberos/NTLM)')]);
  FPsRemotingPage.AddNumber('remotePort', _('Andere poort (0 = standaard)'), 0, 65535);
  FPsRemotingPage.AddChoice('psAuthentication', _('Authenticatie'), [cRdcPsAuthDefault, cRdcPsAuthKerberos, cRdcPsAuthNegotiate], [_('Standaard'), 'Kerberos', 'Negotiate']);
  FPsRemotingPage.AddText('remoteUser', _('Gebruikersnaam (optioneel)'), 200);
  FPsRemotingPage.AddText('configurationName', _('Sessieconfiguratie (optioneel)'), 200);
  FPsRemotingPage.AddChoice('client', _('Lokale PowerShell'), [cRdcShellPowerShell, cRdcShellPwsh], ['Windows PowerShell', 'PowerShell 7 (pwsh)']);
  FPsRemotingPage.AddHint(_('Zonder gebruikersnaam meld je aan met je eigen Windows-account. Met een gebruikersnaam typ je het wachtwoord in het tabblad; het wordt nergens bewaard. Basic en CredSSP worden niet aangeboden. Een server buiten je domein (of op IP-adres) moet in de TrustedHosts van deze pc staan of HTTPS gebruiken.'));
end;

function TfrmProperties.ValidatePsRemotingPage: Boolean;
var
  lValue: string;
begin
  Result := False;
  if (FPsRemotingPage = nil) or not FPsRemotingPage.IsOwn or not FPsRemotingPage.Sheet.TabVisible then
    Exit(True);
  lValue := Trim(FPsRemotingPage.FieldValue('remoteUser'));
  if (lValue <> '') and not RdcSshIsValidUser(lValue) then
  begin
    ShowInvalid(FPsRemotingPage.Sheet, nil, _('Ongeldige gebruikersnaam: alleen letters, cijfers en . _ - @ \ (geen spaties).'));
    Exit;
  end;
  lValue := Trim(FPsRemotingPage.FieldValue('configurationName'));
  if (lValue <> '') and not RdcPsIsValidConfigurationName(lValue) then
  begin
    ShowInvalid(FPsRemotingPage.Sheet, nil, _('Ongeldige sessieconfiguratie: alleen letters, cijfers en . _ -'));
    Exit;
  end;
  Result := True;
end;

function TfrmProperties.SelectedProtocol: string;
begin
  if FProtocolPage = nil then
    Result := ''
  else
    Result := FProtocolPage.FieldValue('protocol');
end;

procedure TfrmProperties.ProtocolPageChanged(ASender: TObject);
begin
  ApplyProtocolLayout;
end;

procedure TfrmProperties.ApplyProtocolLayout;
var
  lIndex: Integer;
  lProtocol: string;
  lSheet: TTabSheet;
  lPs: Boolean;
  lShell: Boolean;
  lSsh: Boolean;
begin
  // Groups show every tab: their servers can be of any type.
  if FProtocolPage = nil then
    Exit;
  lProtocol := SelectedProtocol;
  lShell := SameText(lProtocol, cRdcProtocolShell);
  lSsh := SameText(lProtocol, cRdcProtocolSsh);
  lPs := SameText(lProtocol, cRdcProtocolPsRemoting);
  for lIndex := 0 to pcPages.PageCount - 1 do
  begin
    lSheet := pcPages.Pages[lIndex];
    if (lSheet = tsGeneral) or (lSheet = FProtocolPage.Sheet) then
      lSheet.TabVisible := True
    else if lShell then
      lSheet.TabVisible := False
    else if lSsh then
      lSheet.TabVisible := (lSheet = FSshPage.Sheet) or (lSheet = FRoutePage.Sheet)
    else if lPs then
      lSheet.TabVisible := (lSheet = FPsRemotingPage.Sheet) or (lSheet = FRoutePage.Sheet)
    else
      lSheet.TabVisible := (lSheet <> FSshPage.Sheet) and (lSheet <> FPsRemotingPage.Sheet);
  end;
  // A local shell has no host and no Wake-on-LAN.
  lblServer.Enabled := not lShell;
  edtServer.Enabled := not lShell;
  gbWakeOnLan.Enabled := not lShell;
  lblMac.Enabled := not lShell;
  lblWolBroadcast.Enabled := not lShell;
  lblWolPort.Enabled := not lShell;
  edtMac.Enabled := not lShell;
  edtWolBroadcast.Enabled := not lShell;
  edtWolPort.Enabled := not lShell;
end;

function TfrmProperties.ValidateShellStart: Boolean;
var
  lCommand: string;
  lValue: string;
begin
  Result := False;
  if not SameText(SelectedProtocol, cRdcProtocolShell) then
    Exit(True);
  lValue := Trim(FProtocolPage.FieldValue('startFolder'));
  lCommand := Trim(FProtocolPage.FieldValue('startCommand'));
  if (lValue <> '') and not RdcShellIsValidFolder(lValue) then
  begin
    // Most likely the two fields were filled the other way round.
    if (lCommand <> '') and RdcShellIsValidFolder(lCommand) then
      ShowInvalid(FProtocolPage.Sheet, nil, Format(_('"%s" is geen map, maar "%s" wel. Zijn de velden omgewisseld? De opdracht (bijv. claude) hoort bij "Opdracht bij starten", de map bij "Starten in map".'), [lValue, lCommand]))
    else if (Copy(lValue, 1, 2) = '\\') or (Copy(lValue, 1, 2) = '//') then
      ShowInvalid(FProtocolPage.Sheet, nil, _('Ongeldige startmap: een netwerkpad (\\server\share) is niet toegestaan. Gebruik een lokaal pad of een verbonden netwerkstation (bijv. W:\Projecten).'))
    else
      ShowInvalid(FProtocolPage.Sheet, nil, Format(_('Ongeldige startmap: "%s". Geef een volledig pad op, bijv. C:\Projecten\MijnApp of ~\Documents.'), [lValue]));
    Exit;
  end;
  if (lValue <> '') and not DirectoryExists(RdcShellExpandFolder(lValue)) then
  begin
    ShowInvalid(FProtocolPage.Sheet, nil, Format(_('De startmap bestaat niet: %s'), [RdcShellExpandFolder(lValue)]));
    Exit;
  end;
  if not RdcShellIsValidCommand(Trim(FProtocolPage.FieldValue('startCommand'))) then
  begin
    ShowInvalid(FProtocolPage.Sheet, nil, _('De opdracht bij starten mag maar één regel zijn.'));
    Exit;
  end;
  Result := True;
end;

function TfrmProperties.ValidateSshPage: Boolean;
var
  lValue: string;
begin
  Result := False;
  if (FSshPage = nil) or not FSshPage.IsOwn or not FSshPage.Sheet.TabVisible then
    Exit(True);
  lValue := Trim(FSshPage.FieldValue('userName'));
  if (lValue <> '') and not RdcSshIsValidUser(lValue) then
  begin
    ShowInvalid(FSshPage.Sheet, nil, _('Ongeldige gebruikersnaam: alleen letters, cijfers en . _ - @ \ (geen spaties).'));
    Exit;
  end;
  lValue := Trim(FSshPage.FieldValue('identityFile'));
  if (lValue <> '') and not RdcSshIsValidIdentityPath(lValue) then
  begin
    ShowInvalid(FSshPage.Sheet, nil, _('Ongeldig sleutelbestand: alleen een lokaal pad (bijv. C:\... of ~\.ssh\id_ed25519), geen netwerkpad.'));
    Exit;
  end;
  lValue := Trim(FSshPage.FieldValue('jumpHost'));
  if (lValue <> '') and not RdcSshIsValidJumpHost(lValue) then
  begin
    ShowInvalid(FSshPage.Sheet, nil, _('Ongeldige jump host. Gebruik [gebruiker@]host[:poort].'));
    Exit;
  end;
  Result := True;
end;

procedure TfrmProperties.BuildAdPage;
var
  lPage: TRdcSectionPage;
begin
  // AD link of this group (user request): does not inherit, so no inherit check box and the defaults (never the
  // parent's link) as the start. Saved only when an OU is filled in (SaveToNode).
  FWork.Ad.Inherit := False;
  lPage := TRdcSectionPage.Create(pcPages, _('Active Directory'), '', FWork.Ad, TRdcNode.AppDefaults.Ad);
  FPages.Add(lPage);
  FAdPage := lPage;
  lPage.HideInherit;
  lPage.AddText('ouDn', _('OU (distinguished name)'), 300);
  lPage.AddText('server', _('Domeincontroller (optioneel)'), 300);
  lPage.AddCheck('subOus', _('Sub-OU''s als subgroepen tonen'));
  lPage.AddCheck('skipDisabled', _('Uitgeschakelde computeraccounts overslaan'));
  lPage.AddText('nameFilter', _('Alleen computernamen als (bijv. SRV*)'), 160);
  lPage.AddText('dnsSuffixes', _('Toegestane DNS-suffixen (optioneel)'), 300);
  lPage.AddCheck('refreshOnOpen', _('Verversen bij het openen van het bestand'));
  lPage.AddHint(_('Server > Verversen vanuit Active Directory vult deze groep met de computers in de OU (met je Windows-account). Ze worden gewone servers; verdwenen computers gaan bij verversen weg, zelf toegevoegde blijven. Erft niet over.'));
end;

procedure TfrmProperties.cbConnectionSpeedChange(Sender: TObject);
begin
  ApplyExperiencePreset;
  if Assigned(FSpeedChangedByPage) then
    FSpeedChangedByPage(Sender);
end;

procedure TfrmProperties.ApplyExperiencePreset;
var
  lOption: TRdcExperienceOption;
  lPreset: TRdcExperienceOptions;
begin
  if (FSpeedCombo = nil) or (FSpeedCombo.ItemIndex < 0) then
    Exit;
  lPreset := TRdcxExperienceSettings.PresetFor(TRdcConnectionSpeed(FSpeedCombo.ItemIndex));
  for lOption := Low(TRdcExperienceOption) to High(TRdcExperienceOption) do
    FExperiencePage.SetFieldValue(cRdcExperienceElements[lOption], BoolToStr(lOption in lPreset, True));
end;

procedure TfrmProperties.BuildRoutePage;
var
  lCaptions: TArray<string>;
  lFields: TRdcRouteFieldsAdapter;
  lFieldsIntf: IRdcRouteFields;
  lIds: TArray<string>;
  lOwners: TDictionary<string, string>;
  lPage: TRdcSectionPage;
  lProvider: TRdcRouteProvider;
begin
  // Route plus the fields of every route provider (RdcmX.Routes) on one tab with one inherit box: together they
  // decide how the server is reached. Only the fields of the chosen route are enabled. Choice lists come from the
  // file's definitions; a new server/group is not in the file yet: then the file of its future parent.
  lPage := AddPage(_('Route'), TRdcxRouteSettings);
  lIds := [];
  lCaptions := [];
  for lProvider in TRdcRouteRegistry.Providers do
  begin
    lIds := lIds + [lProvider.Id];
    lCaptions := lCaptions + [lProvider.Caption];
  end;
  FRoutePage := lPage;
  lPage.AddChoice('route', _('Verbindingsroute'), lIds, lCaptions);
  lPage.AddCheck('ping', _('Bereikbaarheid tonen in de boom (ping op de achtergrond, alleen bij Direct)'));

  lOwners := FRouteFieldOwners;
  lFields := TRdcRouteFieldsAdapter.Create(lPage, FWork, InheritedGroup, lOwners);
  lFieldsIntf := lFields;
  for lProvider in TRdcRouteRegistry.Providers do
  begin
    lFields.BeginRoute(lProvider.Id);
    lProvider.DescribeFields(ProfilesFile, lFieldsIntf);
  end;

  lPage.FieldApplies :=
    function(const AElement: string): Boolean
    var
      lOwner: string;
      lRoute: string;
    begin
      if not lOwners.TryGetValue(AElement, lOwner) then
        Exit(True); // route and ping
      lRoute := Trim(lPage.FieldValue('route'));
      if lRoute = '' then
        lRoute := cRdcRouteDirect;
      Result := SameText(lOwner, lRoute);
    end;
end;

procedure TfrmProperties.BuildSectionPages;
var
  lPage: TRdcSectionPage;
begin
  if FNode is TRdcServer then
    BuildProtocolPage;

  lPage := AddPage(_('Verbinding'), TRdcConnectionSettings);
  lPage.AddNumber('port', _('Poort'), 1, 65535);
  lPage.AddCheck('connectToConsole', _('Verbinden met de beheersessie (console)'));
  lPage.AddText('startProgram', _('Programma starten na aanmelden'));
  lPage.AddText('workingDir', _('Werkmap van dat programma'));
  lPage.AddText('loadBalanceInfo', _('Load-balancinginformatie'));
  lPage.AddHint(_('Een startprogramma werkt alleen als de server dat toestaat (groepsbeleid/RemoteApp).'));

  BuildRoutePage;
  BuildSshPage;
  BuildPsRemotingPage;

  // LAPS (issue #55): RDP only, so ApplyProtocolLayout hides it for the terminal types like the other RDP tabs.
  lPage := AddPage('LAPS', TRdcxLapsSettings);
  lPage.AddCheck('lapsEnabled', _('Wachtwoord van de lokale beheerder uit Active Directory halen (LAPS)'));
  lPage.AddText('lapsLegacyAccount', _('Accountnaam bij Legacy LAPS'), 200);
  lPage.AddText('lapsServer', _('Domein of domeincontroller (optioneel)'), 300);
  lPage.AddText('lapsUser', _('AD-account om mee te lezen (optioneel)'), 200);
  lPage.AddHint(_('Bij verbinden haalt RDCManagerX het actuele wachtwoord op (Windows LAPS of Legacy LAPS) en meldt aan als die lokale beheerder. Het wachtwoord wordt nergens opgeslagen. Alleen voor route Direct of RDP-gateway, en de server moet zich dan met een geldig certificaat bekendmaken.'));

  // Weergave: één tabblad en één vinkje voor drie secties (rdcmx, remoteDesktop, displaySettings), zodat er geen
  // tegenstrijdige combinaties ontstaan. Miniatuur-instellingen staan er niet op (geen miniaturen in RDCManX);
  // ze gaan ongewijzigd mee voor RDCMan. sameSizeAsClientArea/fullScreen worden bij opslaan uit de modus afgeleid.
  FDisplayPage := AddPage(_('Weergave'), TRdcxSettings);
  FDisplayPage.AddSection(FWork.RemoteDesktop, InheritedGroup(TRdcRemoteDesktopSettings));
  FDisplayPage.AddSection(FWork.Display, InheritedGroup(TRdcDisplaySettings));
  FDisplayPage.UseSection(FWork.Extras);
  FDisplayPage.AddChoice('displayMode', _('Weergavemodus'), cRdcDisplayModeNames, [_('Dynamisch (volgt het venster)'), _('Venstergrootte bij verbinden'), _('Vaste grootte'), _('Volledig scherm')]);
  FDisplayPage.AddChoice('desktopScale', _('Schaal in de sessie'), ['0', '100', '125', '150', '175', '200', '250', '300'], [_('Automatisch (volgt de monitor)'), '100%', '125%', '150%', '175%', '200%', '250%', '300%']);
  FDisplayPage.UseSection(FWork.RemoteDesktop);
  FDisplayPage.AddSuggestions('size', _('Vaste grootte (breedte x hoogte)'), ['1024 x 768', '1280 x 720', '1280 x 1024', '1366 x 768', '1600 x 900', '1920 x 1080', '1920 x 1200', '2560 x 1440']);
  FDisplayPage.AddChoice('colorDepth', _('Kleurdiepte'), ['15', '16', '24', '32'], [_('15 bits'), _('16 bits'), _('24 bits'), _('32 bits')]);
  FDisplayPage.UseSection(FWork.Display);
  FDisplayPage.AddChoice('smartSizeDockedWindows', _('Inhoud schalen (smart sizing)'), cRdcSmartSizeNames, [_('Nee'), _('Ja, bij venstergrootte of vaste grootte')]);
  FDisplayPage.UseSection(FWork.Extras);
  FDisplayPage.AddNumber('resizeDebounceMs', _('Wachttijd na formaatwijziging (ms)'), 100, 5000);
  FDisplayPage.AddCheck('reconnectOnResizeFallback', _('Opnieuw verbinden als dynamisch aanpassen niet werkt'));
  FDisplayPage.AddHint(_('Dynamisch: de resolutie volgt het vak of venster (schalen niet nodig). Vaste grootte gebruikt de opgegeven afmeting. Een gewijzigde schaal geldt direct voor open sessies; de andere instellingen bij de volgende verbinding.'));

  lPage := AddPage(_('Lokale bronnen'), TRdcLocalResources);
  lPage.AddChoice('audioRedirection', _('Geluid'), cRdcAudioRedirectionNames, [_('Op deze computer afspelen'), _('Op de externe computer afspelen'), _('Niet afspelen')]);
  lPage.AddChoice('audioRedirectionQuality', _('Geluidskwaliteit'), cRdcAudioQualityNames, [_('Automatisch'), _('Gemiddeld'), _('Hoog')]);
  lPage.AddChoice('audioCaptureRedirection', _('Microfoon'), cRdcAudioCaptureNames, [_('Opnemen vanaf deze computer'), _('Niet opnemen')]);
  lPage.AddChoice('keyboardHook', _('Windows-toetscombinaties'), cRdcKeyboardHookNames, [_('Op deze computer'), _('Op de externe computer'), _('Alleen bij volledig scherm')]);
  lPage.AddCheck('redirectClipboard', _('Klembord (tekst en bestanden kopiëren/plakken)'));
  lPage.AddCheck('redirectDrives', _('Stations van deze computer'));
  lPage.AddCheck('redirectPrinters', _('Printers'));
  lPage.AddCheck('redirectPorts', _('Poorten (COM/LPT)'));
  lPage.AddCheck('redirectSmartCards', _('Smartcards'));
  lPage.AddCheck('redirectPnpDevices', _('Plug-and-play-apparaten'));
  lPage.AddHint(_('Wijzigingen gelden bij de volgende verbinding.'));

  BuildExperiencePage;

  lPage := AddPage(_('Beveiliging'), TRdcSecuritySettings);
  lPage.AddChoice('authentication', _('Serverauthenticatie'), cRdcAuthenticationNames, [_('Verbinden zonder waarschuwing'), _('Niet verbinden als verificatie mislukt'), _('Waarschuwen als verificatie mislukt')]);

  if FNode is TRdcGroup then
    BuildAdPage;

  for lPage in FPages do
    lPage.Refresh;
  ApplyFieldHints;
  ApplyProtocolLayout;
  FInitialDisplayMode := FDisplayPage.FieldValue('displayMode');
end;

procedure TfrmProperties.SyncRemoteDesktopWithDisplayMode;
var
  lMode: TRdcDisplayMode;
begin
  // RDCMan-compatibel houden: wie het bestand in RDCMan opent, krijgt een vergelijkbare weergave. Alleen als de
  // modus gewijzigd is en remoteDesktop een eigen sectie is (na ApplyToWork).
  if FWork.RemoteDesktop.Inherit or (FDisplayPage.FieldValue('displayMode') = FInitialDisplayMode) then
    Exit;
  lMode := TRdcDisplayMode(RdcTextToEnum(FDisplayPage.FieldValue('displayMode'), cRdcDisplayModeNames, Ord(dmDynamic)));
  case lMode of
    dmDynamic, dmClientArea:
      begin
        FWork.RemoteDesktop.SameSizeAsClientArea := True;
        FWork.RemoteDesktop.FullScreen := False;
      end;
    dmFixed:
      begin
        FWork.RemoteDesktop.SameSizeAsClientArea := False;
        FWork.RemoteDesktop.FullScreen := False;
      end;
    dmFullScreen:
      FWork.RemoteDesktop.FullScreen := True;
  end;
end;

{ Aanmelden }

procedure TfrmProperties.BuildLogonChoices(ASettings: TRdcLogonCredentials; const AExtraLocal: string);
var
  lChoice: TRdcLogonChoice;
  lFile: TRdcFile;
  lFound: Boolean;
  lLocalNames: TArray<string>;
  lName: string;
  lProfile: TRdcCredentialProfile;

  procedure AddLocal(const AName: string; ADefined: Boolean);
  begin
    lChoice := Default(TRdcLogonChoice);
    lChoice.Scope := psLocal;
    lChoice.ProfileName := AName;
    lChoice.Available := True;
    FLogonChoices := FLogonChoices + [lChoice];
    if ADefined then
      cbProfile.Items.Add(Format(_('Lokaal profiel: %s (alleen op deze pc)'), [AName]))
    else
      cbProfile.Items.Add(Format(_('Lokaal profiel: %s (nog niet ingevuld op deze pc)'), [AName]));
  end;

  function InLocal(const AName: string): Boolean;
  var
    lLocal: string;
  begin
    for lLocal in lLocalNames do
      if SameText(lLocal, AName) then
        Exit(True);
    Result := False;
  end;

begin
  cbProfile.Items.Clear;
  FLogonChoices := [];
  lChoice := Default(TRdcLogonChoice);
  lChoice.Custom := True;
  lChoice.Available := True;
  FLogonChoices := FLogonChoices + [lChoice];
  cbProfile.Items.Add(_('(eigen gebruikersnaam en domein)'));

  lFile := ProfilesFile;
  if lFile <> nil then
    for lProfile in lFile.Profiles do
    begin
      lChoice := Default(TRdcLogonChoice);
      lChoice.Scope := psFile;
      lChoice.ProfileName := lProfile.ProfileName;
      lChoice.Available := True;
      FLogonChoices := FLogonChoices + [lChoice];
      cbProfile.Items.Add(Format(_('Profiel: %s'), [lProfile.ProfileName]));
    end;

  // Local profiles (scope="Local"): defined per user on this PC, the file only names them (issue #4).
  lLocalNames := [];
  if RdcLocalProfiles <> nil then
    lLocalNames := RdcLocalProfiles.Names;
  for lName in lLocalNames do
    AddLocal(lName, True);
  if ASettings.IsExternalProfile and not InLocal(ASettings.ProfileName) then
  begin
    AddLocal(ASettings.ProfileName, False);
    lLocalNames := lLocalNames + [ASettings.ProfileName];
  end;
  if (AExtraLocal <> '') and not InLocal(AExtraLocal) then
    AddLocal(AExtraLocal, False);

  // Verwijzing naar een profiel dat hier niet bestaat (verwijderd bestandsprofiel): toch tonen, zodat het blijft staan.
  if ASettings.IsFileProfile then
  begin
    lFound := (lFile <> nil) and (lFile.FindProfile(ASettings.ProfileName) <> nil);
    if not lFound then
    begin
      lChoice := Default(TRdcLogonChoice);
      lChoice.Scope := ASettings.ProfileScope;
      lChoice.ProfileName := ASettings.ProfileName;
      FLogonChoices := FLogonChoices + [lChoice];
      cbProfile.Items.Add(Format(_('%s (niet beschikbaar in RDCManX)'), [ASettings.ProfileName]));
    end;
  end;

  if RdcLocalProfiles <> nil then
  begin
    lChoice := Default(TRdcLogonChoice);
    lChoice.NewLocal := True;
    FLogonChoices := FLogonChoices + [lChoice];
    cbProfile.Items.Add(_('Nieuw lokaal profiel...'));
  end;
end;

function TfrmProperties.SelectedLogonChoice: TRdcLogonChoice;
begin
  if (cbProfile.ItemIndex >= 0) and (cbProfile.ItemIndex <= High(FLogonChoices)) then
    Result := FLogonChoices[cbProfile.ItemIndex]
  else
    Result := FLogonChoices[0];
end;

procedure TfrmProperties.ShowLogonValues(ASettings: TRdcLogonCredentials);
var
  lChoice: TRdcLogonChoice;
  lDomain: string;
  lFile: TRdcFile;
  lLogon: string;
  lProfile: TRdcCredentialProfile;
  lUser: string;
begin
  lChoice := SelectedLogonChoice;
  lblLogonHint.Caption := _('Wachtwoorden staan nooit in het bestand; bij het verbinden wordt erom gevraagd, tenzij het in de wachtwoordkluis onthouden is.');
  if lChoice.Custom then
  begin
    edtUser.Text := ASettings.UserName;
    edtDomain.Text := ASettings.Domain;
    Exit;
  end;
  if lChoice.Scope = psLocal then
  begin
    if (RdcLocalProfiles = nil) or not RdcLocalProfiles.Find(lChoice.ProfileName, lLogon) then
      lLogon := '';
    TRdcCredentialsSettings.SplitLogon(lLogon, '', lDomain, lUser);
    edtUser.Text := lUser;
    edtDomain.Text := lDomain;
    lblLogonHint.Caption := _('Lokaal profiel: gebruikersnaam en domein staan alleen op deze pc, niet in het bestand. Het bestand noemt alleen de profielnaam, zodat iedere gebruiker van een gedeeld bestand het eigen account invult. %USERNAME% en %USERDOMAIN% mogen.') + sLineBreak + lblLogonHint.Caption;
    Exit;
  end;
  lFile := ProfilesFile;
  lProfile := nil;
  if lChoice.Available and (lFile <> nil) then
    lProfile := lFile.FindProfile(lChoice.ProfileName);
  if lProfile <> nil then
  begin
    edtUser.Text := lProfile.UserName;
    edtDomain.Text := lProfile.Domain;
    lblLogonHint.Caption := _('Gebruikersnaam en domein komen uit het profiel (beheer: Bestand > Credential-profielen).') + sLineBreak + lblLogonHint.Caption;
  end
  else
  begin
    edtUser.Text := '';
    edtDomain.Text := '';
    lblLogonHint.Caption := Format(_('Profiel "%s" is niet beschikbaar; bij verbinden wordt om de gebruikersnaam gevraagd.'), [lChoice.ProfileName]);
  end;
end;

procedure TfrmProperties.ShowLogon(const ASelectLocal: string);
var
  lIndex: Integer;
  lSettings: TRdcLogonCredentials;
begin
  if chkLogonInherit.Checked then
    lSettings := TRdcLogonCredentials(InheritedGroup(TRdcLogonCredentials))
  else
    lSettings := FWork.Logon;
  FLoading := True;
  try
    BuildLogonChoices(lSettings, ASelectLocal);
    cbProfile.ItemIndex := 0;
    for lIndex := 1 to High(FLogonChoices) do
      if FLogonChoices[lIndex].NewLocal then
        Continue
      else if ASelectLocal <> '' then
      begin
        if (FLogonChoices[lIndex].Scope = psLocal) and SameText(FLogonChoices[lIndex].ProfileName, ASelectLocal) then
          cbProfile.ItemIndex := lIndex;
      end
      else if not lSettings.IsCustom and (FLogonChoices[lIndex].Scope = lSettings.ProfileScope) and SameText(FLogonChoices[lIndex].ProfileName, lSettings.ProfileName) then
        cbProfile.ItemIndex := lIndex;
    ShowLogonValues(lSettings);
  finally
    FLoading := False;
  end;
  cbProfile.Enabled := not chkLogonInherit.Checked;
  edtUser.Enabled := not chkLogonInherit.Checked and LogonChoiceEditable(SelectedLogonChoice);
  edtDomain.Enabled := edtUser.Enabled;
end;

function TfrmProperties.LogonChoiceEditable(const AChoice: TRdcLogonChoice): Boolean;
begin
  Result := AChoice.Custom or ((AChoice.Scope = psLocal) and not AChoice.NewLocal and (RdcLocalProfiles <> nil));
end;

procedure TfrmProperties.AddNewLocalProfile;
var
  lName: string;
begin
  lName := '';
  if not InputQuery(_('Nieuw lokaal profiel'), _('Naam van het profiel (bijv. Beheer):'), lName) or (Trim(lName) = '') then
  begin
    ShowLogon('');
    Exit;
  end;
  lName := Trim(lName);
  if (Pos('=', lName) > 0) or SameText(lName, cRdcCustomProfileName) then
  begin
    MessageDlg(Format(_('"%s" kan geen profielnaam zijn.'), [lName]), mtWarning, [mbOK], 0);
    ShowLogon('');
    Exit;
  end;
  ShowLogon(lName);
  if edtUser.CanFocus then
    edtUser.SetFocus;
end;

procedure TfrmProperties.LogonInheritChanged;
begin
  if FLoading then
    Exit;
  if chkLogonInherit.Checked then
    SaveLogon(FWork.Logon) // eigen waarden bewaren voor als het vinkje weer uit gaat
  else if FWork.Logon.Node.Children.Count = 0 then
    FWork.Logon.ReplaceNode(InheritedGroup(TRdcLogonCredentials).Node.Clone); // geërfde waarden als startpunt
  ShowLogon;
end;

procedure TfrmProperties.LogonChoiceChanged;
begin
  if FLoading then
    Exit;
  if SelectedLogonChoice.NewLocal then
  begin
    AddNewLocalProfile;
    Exit;
  end;
  ShowLogonValues(FWork.Logon);
  edtUser.Enabled := LogonChoiceEditable(SelectedLogonChoice);
  edtDomain.Enabled := edtUser.Enabled;
end;

procedure TfrmProperties.SaveLogon(ASettings: TRdcLogonCredentials);
var
  lChoice: TRdcLogonChoice;
begin
  lChoice := SelectedLogonChoice;
  if lChoice.Custom then
  begin
    if not ASettings.IsCustom then
    begin
      ASettings.ProfileName := cRdcCustomProfileName;
      ASettings.ProfileScope := psLocal;
    end;
    if ASettings.UserName <> Trim(edtUser.Text) then
      ASettings.UserName := Trim(edtUser.Text);
    if ASettings.Domain <> Trim(edtDomain.Text) then
      ASettings.Domain := Trim(edtDomain.Text);
  end
  else if (ASettings.ProfileScope <> lChoice.Scope) or not SameText(ASettings.ProfileName, lChoice.ProfileName) then
  begin
    ASettings.ProfileName := lChoice.ProfileName;
    ASettings.ProfileScope := lChoice.Scope;
  end;
end;

procedure TfrmProperties.SaveLogonSection;
begin
  FWork.Logon.Inherit := chkLogonInherit.Checked;
  if FWork.Logon.Inherit then
  begin
    FWork.Logon.Clear;
    Exit;
  end;
  if FWork.Logon.Node.Children.Count = 0 then
    FWork.Logon.FillDefaults;
  SaveLogon(FWork.Logon);
  SaveLocalProfile;
end;

procedure TfrmProperties.SaveLocalProfile;
var
  lChoice: TRdcLogonChoice;
  lNew: string;
  lOld: string;
begin
  // Values of a local profile go to settings.json on this PC, never into the file.
  lChoice := SelectedLogonChoice;
  if lChoice.Custom or lChoice.NewLocal or (lChoice.Scope <> psLocal) or (RdcLocalProfiles = nil) then
    Exit;
  lNew := RdcJoinLogon(Trim(edtUser.Text), Trim(edtDomain.Text));
  if not RdcLocalProfiles.Find(lChoice.ProfileName, lOld) then
    lOld := '';
  if lNew <> lOld then
    RdcLocalProfiles.Store(lChoice.ProfileName, lNew);
end;

{ Laden / opslaan / valideren }

procedure TfrmProperties.LoadFromNode;
begin
  FLoading := True;
  try
    FWork.Assign(FNode.Settings);
    LoadGeneral;
    chkLogonInherit.Caption := InheritCaption;
    chkLogonInherit.Checked := FWork.Logon.Inherit;
  finally
    FLoading := False;
  end;
  ShowLogon;
  LoadLocalLogon;
  BuildSectionPages;
end;

procedure TfrmProperties.LoadLocalLogon;
var
  lDomain: string;
  lRaw: string;
  lUser: string;
begin
  // Only for a node in an open file (not a new or duplicated one until it is added), and only with the main form.
  gbLocalLogon.Visible := (RdcLocalLogons <> nil) and (FNode.RdcFile <> nil);
  if not gbLocalLogon.Visible then
    Exit;
  if not RdcLocalLogons.Find(FNode, lRaw) then
    lRaw := '';
  TRdcCredentialsSettings.SplitLogon(lRaw, '', lDomain, lUser);
  FLoading := True;
  try
    chkLocalLogon.Checked := lRaw <> '';
    edtLocalUser.Text := lUser;
    edtLocalDomain.Text := lDomain;
  finally
    FLoading := False;
  end;
  LocalLogonChanged;
end;

procedure TfrmProperties.LocalLogonChanged;
var
  lRaw: string;
  lSource: TRdcNode;
begin
  edtLocalUser.Enabled := chkLocalLogon.Checked;
  edtLocalDomain.Enabled := chkLocalLogon.Checked;
  lblLocalUser.Enabled := chkLocalLogon.Checked;
  lblLocalDomain.Enabled := chkLocalLogon.Checked;
  if chkLocalLogon.Checked then
  begin
    if FNode is TRdcServer then
      lblLocalHint.Caption := _('Geldt alleen voor jou en gaat voor wat het bestand zegt. Het bestand verandert niet.')
    else
      lblLocalHint.Caption := _('Geldt alleen voor jou, voor alle servers in deze groep (tenzij een server zelf een waarde op deze pc heeft), en gaat voor wat het bestand zegt. Het bestand verandert niet.');
  end
  else if (FNode.Parent <> nil) and FNode.Parent.LocalLogonSource(lSource, lRaw) then
    lblLocalHint.Caption := Format(_('Nu geldt de waarde op deze pc van "%s": %s.'), [lSource.Caption, lRaw])
  else
    lblLocalHint.Caption := _('Uit: de gebruikersnaam hierboven, uit het bestand, wordt gebruikt.');
  if not FLoading and chkLocalLogon.Checked and (Trim(edtLocalUser.Text) = '') and edtLocalUser.CanFocus then
    edtLocalUser.SetFocus;
end;

function TfrmProperties.ValidateLocalLogon: Boolean;
begin
  Result := True;
  if gbLocalLogon.Visible and chkLocalLogon.Checked and (Trim(edtLocalUser.Text) = '') then
  begin
    ShowInvalid(tsLogon, edtLocalUser, _('Vul de gebruikersnaam voor deze pc in, of zet het vinkje "Eigen gebruikersnaam en domein op deze pc gebruiken" uit.'));
    Result := False;
  end;
end;

procedure TfrmProperties.SaveLocalLogon;
begin
  // Straight to settings.json through the main form, never into the file (issue #66).
  if not gbLocalLogon.Visible then
    Exit;
  if chkLocalLogon.Checked then
    RdcLocalLogons.Store(FNode, RdcJoinLogon(Trim(edtLocalUser.Text), Trim(edtLocalDomain.Text)))
  else
    RdcLocalLogons.Store(FNode, '');
end;

procedure TfrmProperties.SaveToNode;
var
  lPage: TRdcSectionPage;
begin
  SaveGeneral;
  SaveLogonSection;
  for lPage in FPages do
    lPage.ApplyToWork;
  SyncRemoteDesktopWithDisplayMode;
  // No OU = no AD link: no own section (so nothing in the sidecar), like Wake-on-LAN.
  if FWork.Ad.OuDn = '' then
  begin
    FWork.Ad.Inherit := True;
    FWork.Ad.Clear;
  end;
  // RDP is the default: no own protocol section (every other type keeps it: SSH used to be dropped here).
  if not FWork.Protocol.IsTerminal then
  begin
    FWork.Protocol.Inherit := True;
    FWork.Protocol.Clear;
  end;
  FNode.Settings.Assign(FWork);
  SaveLocalLogon;
end;

procedure TfrmProperties.ShowInvalid(APage: TTabSheet; AControl: TWinControl; const AMessage: string);
begin
  pcPages.ActivePage := APage;
  if (AControl <> nil) and AControl.CanFocus then
    AControl.SetFocus;
  MessageDlg(AMessage, mtWarning, [mbOK], 0);
end;

function TfrmProperties.ValidateGeneral: Boolean;
var
  lMac: TRdcMacAddress;
  lPort: Integer;
begin
  Result := False;
  // Bij een server is de weergavenaam optioneel (dan wordt de hostnaam getoond).
  if (Trim(edtName.Text) = '') and not (FNode is TRdcServer) then
  begin
    ShowInvalid(tsGeneral, edtName, _('Vul een naam in.'));
    Exit;
  end;
  if FNode is TRdcServer then
  begin
    // A local shell has no host: the name stands in for it (the tree and the tab show it).
    if SameText(SelectedProtocol, cRdcProtocolShell) and (Trim(edtServer.Text) = '') then
      edtServer.Text := Trim(edtName.Text);
    if Trim(edtServer.Text) = '' then
    begin
      ShowInvalid(tsGeneral, edtServer, _('Vul de servernaam of het IP-adres in.'));
      Exit;
    end;
    if Trim(edtMac.Text) <> '' then
    begin
      if not TRdcWakeOnLan.TryParseMac(edtMac.Text, lMac) then
      begin
        ShowInvalid(tsGeneral, edtMac, _('Ongeldig MAC-adres. Voorbeeld: 00-11-22-33-44-55.'));
        Exit;
      end;
      if Trim(edtWolBroadcast.Text) = '' then
      begin
        ShowInvalid(tsGeneral, edtWolBroadcast, _('Vul het broadcastadres in (meestal 255.255.255.255).'));
        Exit;
      end;
      if not TryStrToInt(edtWolPort.Text, lPort) or (lPort < 1) or (lPort > 65535) then
      begin
        ShowInvalid(tsGeneral, edtWolPort, _('De UDP-poort moet een getal tussen 1 en 65535 zijn (meestal 9 of 7).'));
        Exit;
      end;
    end;
  end;
  Result := True;
end;

function TfrmProperties.ValidatePages: Boolean;
var
  lControl: TWinControl;
  lHeight: Integer;
  lMessage: string;
  lPage: TRdcSectionPage;
  lWidth: Integer;
begin
  Result := False;
  for lPage in FPages do
    if not lPage.Validate(lControl, lMessage) then
    begin
      ShowInvalid(lPage.Sheet, lControl, lMessage);
      Exit;
    end;
  if FDisplayPage.IsOwn and not TryParseDesktopSize(FDisplayPage.FieldValue('size'), lWidth, lHeight) then
  begin
    ShowInvalid(FDisplayPage.Sheet, nil, _('Ongeldige vaste grootte. Gebruik breedte x hoogte, bijvoorbeeld 1920 x 1080.'));
    Exit;
  end;
  if (FAdPage <> nil) and not RdcAdIsValidNameFilter(FAdPage.FieldValue('nameFilter')) then
  begin
    ShowInvalid(FAdPage.Sheet, nil, _('Ongeldig naamfilter. Gebruik * en ? als jokertekens (bijv. SRV*); [ ] alleen als paar.'));
    Exit;
  end;
  if not ValidateSshPage then
    Exit;
  if not ValidatePsRemotingPage then
    Exit;
  if not ValidateShellStart then
    Exit;
  Result := True;
end;

function TfrmProperties.ValidateInput: Boolean;
begin
  Result := ValidateGeneral and ValidateLocalLogon and ValidatePages;
end;

end.
