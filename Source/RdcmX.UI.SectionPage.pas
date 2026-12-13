unit RdcmX.UI.SectionPage;

{
  Generiek tabblad in de eigenschappen-dialoog: een vinkje "Overnemen van ..." plus velden die elk aan één
  kind-element van een instellingssectie gekoppeld zijn (tekst, getal, ja/nee of keuzelijst).

  - Een tabblad kan velden uit meerdere secties bevatten (AddSection; bijv. Weergave = remoteDesktop +
    displaySettings + rdcmx). Het ene vinkje geldt dan voor al die secties samen, zodat er geen tegenstrijdige
    combinaties ontstaan (bijv. schaal geërfd van de groep maar weergavemodus eigen).
  - Vinkje aan: de velden tonen (uitgeschakeld) de geërfde waarden; de eigen waarden blijven in de werkkopie.
  - Vinkje uit: secties die nog leeg zijn krijgen de geërfde waarden als startpunt (zoals RDCMan).
  - Een sectie die bij openen geërfd werd en waarvan de gebruiker niets wijzigde, blijft erven. Zo verandert
    een OK zonder wijzigingen niets aan het bestand.
  - Opslaan schrijft alleen velden waarvan de waarde echt veranderd is. Een onbekende waarde uit het bestand
    (bijv. een enum-waarde die RDCManX niet kent) blijft daardoor staan zolang de gebruiker het veld niet wijzigt.
}

interface

uses
  Winapi.Windows,
  System.Classes, System.Generics.Collections, System.SysUtils,
  Vcl.ComCtrls, Vcl.Controls, Vcl.Graphics, Vcl.StdCtrls,
  RdcmX.Model;

type
  TRdcFieldKind = (fkText, fkInt, fkBool, fkChoice);

  TRdcPageSection = class
  public
    Work: TRdcSettingsGroup;
    InheritedFrom: TRdcSettingsGroup;
    /// <summary>Sectie erfde bij het openen van de dialoog.</summary>
    InitiallyInherited: Boolean;
    /// <summary>Gebruiker wijzigde een veld van deze sectie (of zette het vinkje bewust uit).</summary>
    Touched: Boolean;
  end;

  TRdcFieldBinding = class
  public
    Section: TRdcPageSection;
    Element: string;
    Kind: TRdcFieldKind;
    Caption: string;
    Control: TWinControl;
    LabelControl: TLabel;
    /// <summary>fkChoice: de RDCMan-waarden, in dezelfde volgorde als de items van de keuzelijst.</summary>
    Values: TArray<string>;
    MinValue: Integer;
    MaxValue: Integer;
  end;

  /// <summary>Is het veld (element) nu van toepassing? Bijv. alleen bij een bepaalde keuze in een ander veld.</summary>
  TRdcFieldApplies = reference to function(const AElement: string): Boolean;

  TRdcSectionPage = class
  private
    FSheet: TTabSheet;
    FInheritBox: TCheckBox;
    FSections: TObjectList<TRdcPageSection>;
    FCurrent: TRdcPageSection;
    FFields: TObjectList<TRdcFieldBinding>;
    FTop: Integer;
    FLoading: Boolean;
    FPrepared: Boolean;
    FOnChanged: TNotifyEvent;
    FFieldApplies: TRdcFieldApplies;
    procedure UpdateEnabled;
    procedure InheritClick(Sender: TObject);
    procedure FieldChanged(Sender: TObject);
    function Scale(AValue: Integer): Integer;
    function NewLabel(const ACaption: string): TLabel;
    function AddField(AKind: TRdcFieldKind; const AElement, ACaption: string; AControl: TWinControl; ALabel: TLabel): TRdcFieldBinding;
    function FindField(const AElement: string): TRdcFieldBinding;
    function FieldOfControl(AControl: TObject): TRdcFieldBinding;
    function ChoiceIndex(AField: TRdcFieldBinding; const AStored: string): Integer;
    function ControlText(AField: TRdcFieldBinding): string;
    function NormalizedText(AField: TRdcFieldBinding; const AStored: string): string;
    procedure ShowField(AField: TRdcFieldBinding; const AStored: string);
    procedure ShowValues(AInherited: Boolean);
    procedure StoreInto(ASection: TRdcPageSection);
    procedure UseInheritedAsStart;
    procedure PrepareOnce;
    procedure InheritToggled;
    procedure FieldEdited(ASender: TObject);
    function GetIsOwn: Boolean;
  public
    constructor Create(APageControl: TPageControl; const ACaption, AInheritCaption: string; AWork, AInherited: TRdcSettingsGroup);
    destructor Destroy; override;
    /// <summary>Nog een sectie op dit tabblad (de volgende Add*-velden horen erbij); valt onder hetzelfde vinkje.</summary>
    procedure AddSection(AWork, AInherited: TRdcSettingsGroup);
    /// <summary>Volgende Add*-velden horen bij deze (eerder toegevoegde) sectie.</summary>
    procedure UseSection(AWork: TRdcSettingsGroup);
    function AddCheck(const AElement, ACaption: string): TCheckBox;
    function AddText(const AElement, ACaption: string; AWidth: Integer = 300): TEdit;
    function AddNumber(const AElement, ACaption: string; AMin, AMax: Integer): TEdit;
    function AddChoice(const AElement, ACaption: string; const AValues, ACaptions: array of string): TComboBox;
    /// <summary>Vrije tekst met suggesties (bijv. de schermgrootte "1920 x 1080").</summary>
    function AddSuggestions(const AElement, ACaption: string; const AItems: array of string): TComboBox;
    procedure AddHint(const AText: string);
    /// <summary>Velden vullen volgens het vinkje (geërfd of eigen) en in-/uitschakelen.</summary>
    procedure Refresh;
    /// <summary>Inherit-vlaggen en gewijzigde waarden naar de werkkopie (bij OK).</summary>
    procedure ApplyToWork;
    function Validate(out AControl: TWinControl; out AMessage: string): Boolean;
    /// <summary>Huidige waarde van een veld als RDCMan-tekst.</summary>
    function FieldValue(const AElement: string): string;
    /// <summary>Veld programmatisch zetten (alleen als het tabblad eigen waarden heeft); geen OnChanged.</summary>
    procedure SetFieldValue(const AElement, AText: string);
    /// <summary>Uitleg (tooltip) bij een veld en zijn label; onbekend veld = niets doen.</summary>
    procedure SetHint(const AElement, AHint: string);
    /// <summary>For a section that does not inherit (AD link): no inherit check box, always own values.</summary>
    procedure HideInherit;
    property IsOwn: Boolean read GetIsOwn;
    property Sheet: TTabSheet read FSheet;
    /// <summary>Na een wijziging door de gebruiker (niet tijdens laden).</summary>
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
    /// <summary>Optioneel: velden die nu niet van toepassing zijn worden grijs (ook met eigen waarden).</summary>
    property FieldApplies: TRdcFieldApplies read FFieldApplies write FFieldApplies;
  end;

implementation

uses
  mvr.Core.Lang;

const
  cLeft = 12;
  cControlLeft = 230;
  cControlWidth = 280;
  cRowHeight = 30;
  cCheckHeight = 24;

constructor TRdcSectionPage.Create(APageControl: TPageControl; const ACaption, AInheritCaption: string; AWork, AInherited: TRdcSettingsGroup);
begin
  inherited Create;
  FSections := TObjectList<TRdcPageSection>.Create(True);
  FFields := TObjectList<TRdcFieldBinding>.Create(True);
  FSheet := TTabSheet.Create(APageControl.Owner);
  FSheet.PageControl := APageControl;
  FSheet.Caption := ACaption;
  FTop := Scale(14);
  FInheritBox := TCheckBox.Create(FSheet);
  FInheritBox.Parent := FSheet;
  FInheritBox.SetBounds(Scale(cLeft), FTop, Scale(cControlLeft + cControlWidth - cLeft), Scale(17));
  FInheritBox.Hint := _('Aan: deze instellingen komen van de bovenliggende groep (of de standaard). Uit: eigen instellingen voor deze server of groep.');
  FInheritBox.ShowHint := True;
  FInheritBox.Caption := AInheritCaption;
  FInheritBox.OnClick := InheritClick;
  Inc(FTop, Scale(34));
  AddSection(AWork, AInherited);
end;

destructor TRdcSectionPage.Destroy;
begin
  FFields.Free;
  FSections.Free;
  inherited Destroy;
end;

procedure TRdcSectionPage.AddSection(AWork, AInherited: TRdcSettingsGroup);
var
  lAllInherit: Boolean;
  lSection: TRdcPageSection;
begin
  FCurrent := TRdcPageSection.Create;
  FCurrent.Work := AWork;
  FCurrent.InheritedFrom := AInherited;
  FCurrent.InitiallyInherited := AWork.Inherit;
  FSections.Add(FCurrent);
  // Het vinkje staat alleen aan als álle secties van dit tabblad erven.
  lAllInherit := True;
  for lSection in FSections do
    lAllInherit := lAllInherit and lSection.Work.Inherit;
  FLoading := True;
  try
    FInheritBox.Checked := lAllInherit;
  finally
    FLoading := False;
  end;
end;

procedure TRdcSectionPage.UseSection(AWork: TRdcSettingsGroup);
var
  lSection: TRdcPageSection;
begin
  for lSection in FSections do
    if lSection.Work = AWork then
    begin
      FCurrent := lSection;
      Exit;
    end;
  raise EArgumentException.Create('Sectie hoort niet bij dit tabblad');
end;

function TRdcSectionPage.Scale(AValue: Integer): Integer;
begin
  Result := MulDiv(AValue, FSheet.PageControl.CurrentPPI, 96);
end;

function TRdcSectionPage.NewLabel(const ACaption: string): TLabel;
begin
  Result := TLabel.Create(FSheet);
  Result.Parent := FSheet;
  Result.Left := Scale(cLeft);
  Result.Top := FTop + Scale(4);
  Result.Caption := ACaption;
end;

function TRdcSectionPage.AddField(AKind: TRdcFieldKind; const AElement, ACaption: string; AControl: TWinControl; ALabel: TLabel): TRdcFieldBinding;
begin
  Result := TRdcFieldBinding.Create;
  Result.Section := FCurrent;
  Result.Kind := AKind;
  Result.Element := AElement;
  Result.Caption := ACaption;
  Result.Control := AControl;
  Result.LabelControl := ALabel;
  FFields.Add(Result);
end;

function TRdcSectionPage.AddCheck(const AElement, ACaption: string): TCheckBox;
begin
  Result := TCheckBox.Create(FSheet);
  Result.Parent := FSheet;
  Result.SetBounds(Scale(cLeft), FTop, Scale(cControlLeft + cControlWidth - cLeft), Scale(17));
  Result.Caption := ACaption;
  Result.OnClick := FieldChanged;
  AddField(fkBool, AElement, ACaption, Result, nil);
  Inc(FTop, Scale(cCheckHeight));
end;

function TRdcSectionPage.AddText(const AElement, ACaption: string; AWidth: Integer): TEdit;
var
  lLabel: TLabel;
begin
  lLabel := NewLabel(ACaption);
  Result := TEdit.Create(FSheet);
  Result.Parent := FSheet;
  Result.SetBounds(Scale(cControlLeft), FTop, Scale(AWidth), Result.Height);
  Result.OnChange := FieldChanged;
  AddField(fkText, AElement, ACaption, Result, lLabel);
  Inc(FTop, Scale(cRowHeight));
end;

function TRdcSectionPage.AddNumber(const AElement, ACaption: string; AMin, AMax: Integer): TEdit;
var
  lField: TRdcFieldBinding;
begin
  Result := AddText(AElement, ACaption, 80);
  Result.NumbersOnly := True;
  lField := FFields.Last;
  lField.Kind := fkInt;
  lField.MinValue := AMin;
  lField.MaxValue := AMax;
end;

function TRdcSectionPage.AddChoice(const AElement, ACaption: string; const AValues, ACaptions: array of string): TComboBox;
var
  lCaption: string;
  lField: TRdcFieldBinding;
  lLabel: TLabel;
  lValue: string;
begin
  lLabel := NewLabel(ACaption);
  Result := TComboBox.Create(FSheet);
  Result.Parent := FSheet;
  Result.Style := csDropDownList;
  Result.SetBounds(Scale(cControlLeft), FTop, Scale(cControlWidth), Result.Height);
  for lCaption in ACaptions do
    Result.Items.Add(lCaption);
  Result.OnChange := FieldChanged;
  lField := AddField(fkChoice, AElement, ACaption, Result, lLabel);
  for lValue in AValues do
    lField.Values := lField.Values + [lValue];
  Inc(FTop, Scale(cRowHeight));
end;

function TRdcSectionPage.AddSuggestions(const AElement, ACaption: string; const AItems: array of string): TComboBox;
var
  lItem: string;
  lLabel: TLabel;
begin
  lLabel := NewLabel(ACaption);
  Result := TComboBox.Create(FSheet);
  Result.Parent := FSheet;
  Result.Style := csDropDown;
  Result.SetBounds(Scale(cControlLeft), FTop, Scale(160), Result.Height);
  for lItem in AItems do
    Result.Items.Add(lItem);
  Result.OnChange := FieldChanged;
  AddField(fkText, AElement, ACaption, Result, lLabel);
  Inc(FTop, Scale(cRowHeight));
end;

procedure TRdcSectionPage.AddHint(const AText: string);
var
  lLabel: TLabel;
begin
  Inc(FTop, Scale(6));
  lLabel := TLabel.Create(FSheet);
  lLabel.Parent := FSheet;
  lLabel.AutoSize := False;
  lLabel.WordWrap := True;
  lLabel.SetBounds(Scale(cLeft), FTop, Scale(cControlLeft + cControlWidth - cLeft), Scale(48));
  lLabel.Font.Color := clGrayText;
  lLabel.Caption := AText;
  Inc(FTop, Scale(52));
end;

procedure TRdcSectionPage.SetHint(const AElement, AHint: string);
var
  lField: TRdcFieldBinding;
begin
  for lField in FFields do
    if lField.Element = AElement then
    begin
      lField.Control.Hint := AHint;
      lField.Control.ShowHint := True;
      if lField.LabelControl <> nil then
      begin
        lField.LabelControl.Hint := AHint;
        lField.LabelControl.ShowHint := True;
      end;
    end;
end;

function TRdcSectionPage.FindField(const AElement: string): TRdcFieldBinding;
var
  lField: TRdcFieldBinding;
begin
  for lField in FFields do
    if lField.Element = AElement then
      Exit(lField);
  raise EArgumentException.CreateFmt('Onbekend veld %s', [AElement]);
end;

function TRdcSectionPage.FieldOfControl(AControl: TObject): TRdcFieldBinding;
var
  lField: TRdcFieldBinding;
begin
  for lField in FFields do
    if lField.Control = AControl then
      Exit(lField);
  Result := nil;
end;

function TRdcSectionPage.ChoiceIndex(AField: TRdcFieldBinding; const AStored: string): Integer;
var
  lIndex: Integer;
begin
  for lIndex := 0 to High(AField.Values) do
    if SameText(AField.Values[lIndex], AStored) then
      Exit(lIndex);
  // Onbekende waarde: de default tonen (de waarde zelf blijft bewaard zolang het veld niet gewijzigd wordt).
  for lIndex := 0 to High(AField.Values) do
    if SameText(AField.Values[lIndex], AField.Section.Work.DefaultFor(AField.Element)) then
      Exit(lIndex);
  Result := 0;
end;

function TRdcSectionPage.ControlText(AField: TRdcFieldBinding): string;
begin
  case AField.Kind of
    fkBool:
      Result := RdcBoolText(TCheckBox(AField.Control).Checked);
    fkChoice:
      if TComboBox(AField.Control).ItemIndex >= 0 then
        Result := AField.Values[TComboBox(AField.Control).ItemIndex]
      else
        Result := '';
    fkInt:
      Result := IntToStr(StrToIntDef(Trim(TEdit(AField.Control).Text), StrToIntDef(AField.Section.Work.DefaultFor(AField.Element), 0)));
  else
    if AField.Control is TComboBox then
      Result := Trim(TComboBox(AField.Control).Text)
    else
      Result := Trim(TEdit(AField.Control).Text);
  end;
end;

function TRdcSectionPage.NormalizedText(AField: TRdcFieldBinding; const AStored: string): string;
begin
  case AField.Kind of
    fkBool:
      Result := RdcBoolText(RdcTextToBool(AStored, RdcTextToBool(AField.Section.Work.DefaultFor(AField.Element), False)));
    fkChoice:
      Result := AField.Values[ChoiceIndex(AField, AStored)];
    fkInt:
      Result := IntToStr(StrToIntDef(AStored, StrToIntDef(AField.Section.Work.DefaultFor(AField.Element), 0)));
  else
    Result := Trim(AStored);
  end;
end;

procedure TRdcSectionPage.ShowField(AField: TRdcFieldBinding; const AStored: string);
begin
  case AField.Kind of
    fkBool:
      TCheckBox(AField.Control).Checked := RdcTextToBool(NormalizedText(AField, AStored), False);
    fkChoice:
      TComboBox(AField.Control).ItemIndex := ChoiceIndex(AField, AStored);
    fkInt:
      TEdit(AField.Control).Text := NormalizedText(AField, AStored);
  else
    if AField.Control is TComboBox then
      TComboBox(AField.Control).Text := AStored
    else
      TEdit(AField.Control).Text := AStored;
  end;
end;

procedure TRdcSectionPage.ShowValues(AInherited: Boolean);
var
  lField: TRdcFieldBinding;
begin
  for lField in FFields do
    if AInherited then
      ShowField(lField, lField.Section.InheritedFrom.Values[lField.Element])
    else
      ShowField(lField, lField.Section.Work.Values[lField.Element]);
end;

procedure TRdcSectionPage.StoreInto(ASection: TRdcPageSection);
var
  lField: TRdcFieldBinding;
  lText: string;
begin
  for lField in FFields do
  begin
    if lField.Section <> ASection then
      Continue;
    lText := ControlText(lField);
    if NormalizedText(lField, ASection.Work.Values[lField.Element]) <> lText then
      ASection.Work.Values[lField.Element] := lText;
  end;
end;

procedure TRdcSectionPage.UseInheritedAsStart;
var
  lSection: TRdcPageSection;
begin
  // Lege secties: de geërfde waarden als startpunt, zodat het tabblad een consistent geheel toont.
  for lSection in FSections do
    if lSection.Work.Node.Children.Count = 0 then
      lSection.Work.ReplaceNode(lSection.InheritedFrom.Node.Clone);
end;

procedure TRdcSectionPage.PrepareOnce;
begin
  if FPrepared then
    Exit;
  FPrepared := True;
  if not FInheritBox.Checked then
    UseInheritedAsStart;
end;

procedure TRdcSectionPage.Refresh;
begin
  PrepareOnce;
  FLoading := True;
  try
    ShowValues(FInheritBox.Checked);
  finally
    FLoading := False;
  end;
  UpdateEnabled;
end;

procedure TRdcSectionPage.UpdateEnabled;
var
  lApplies: Boolean;
  lField: TRdcFieldBinding;
begin
  for lField in FFields do
  begin
    lApplies := not Assigned(FFieldApplies) or FFieldApplies(lField.Element);
    lField.Control.Enabled := not FInheritBox.Checked and lApplies;
    if lField.LabelControl <> nil then
      lField.LabelControl.Enabled := lApplies;
  end;
end;

procedure TRdcSectionPage.InheritClick(Sender: TObject);
begin
  InheritToggled;
end;

procedure TRdcSectionPage.FieldChanged(Sender: TObject);
begin
  FieldEdited(Sender);
end;

procedure TRdcSectionPage.FieldEdited(ASender: TObject);
var
  lField: TRdcFieldBinding;
begin
  if FLoading then
    Exit;
  lField := FieldOfControl(ASender);
  if lField <> nil then
    lField.Section.Touched := True;
  UpdateEnabled;
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TRdcSectionPage.InheritToggled;
var
  lSection: TRdcPageSection;
begin
  if FLoading then
    Exit;
  if FInheritBox.Checked then
  begin
    // Eigen waarden bewaren voor als het vinkje weer uit gaat.
    for lSection in FSections do
      StoreInto(lSection);
  end
  else
  begin
    // Bewust uitgezet: alle secties van dit tabblad worden eigen.
    UseInheritedAsStart;
    for lSection in FSections do
      lSection.Touched := True;
  end;
  Refresh;
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure TRdcSectionPage.ApplyToWork;
var
  lSection: TRdcPageSection;
begin
  for lSection in FSections do
  begin
    // Geërfd (vinkje aan), of bij openen geërfd en niet aangeraakt: blijft erven; RDCMan schrijft de sectie niet.
    if FInheritBox.Checked or (lSection.InitiallyInherited and not lSection.Touched) then
    begin
      lSection.Work.Inherit := True;
      lSection.Work.Clear;
      Continue;
    end;
    lSection.Work.Inherit := False;
    // Nieuwe eigen sectie: volledig (met defaults) wegschrijven, zoals RDCMan dat doet. Een bestaande sectie
    // niet aanvullen: ontbrekende elementen blijven ontbreken zolang het veld niet gewijzigd wordt.
    if lSection.Work.Node.Children.Count = 0 then
      lSection.Work.FillDefaults;
    StoreInto(lSection);
  end;
end;

function TRdcSectionPage.Validate(out AControl: TWinControl; out AMessage: string): Boolean;
var
  lField: TRdcFieldBinding;
  lValue: Integer;
begin
  AControl := nil;
  AMessage := '';
  if FInheritBox.Checked then
    Exit(True);
  for lField in FFields do
    if (lField.Kind = fkInt) and (not TryStrToInt(Trim(TEdit(lField.Control).Text), lValue) or (lValue < lField.MinValue) or (lValue > lField.MaxValue)) then
    begin
      AControl := lField.Control;
      AMessage := Format(_('"%s" moet een getal tussen %d en %d zijn.'), [lField.Caption, lField.MinValue, lField.MaxValue]);
      Exit(False);
    end;
  Result := True;
end;

function TRdcSectionPage.FieldValue(const AElement: string): string;
begin
  Result := ControlText(FindField(AElement));
end;

procedure TRdcSectionPage.SetFieldValue(const AElement, AText: string);
begin
  if FInheritBox.Checked then
    Exit;
  FLoading := True;
  try
    ShowField(FindField(AElement), AText);
  finally
    FLoading := False;
  end;
end;

procedure TRdcSectionPage.HideInherit;
begin
  FInheritBox.Checked := False;
  FInheritBox.Visible := False;
end;

function TRdcSectionPage.GetIsOwn: Boolean;
begin
  Result := not FInheritBox.Checked;
end;

end.
