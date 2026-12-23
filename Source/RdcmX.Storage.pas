unit RdcmX.Storage;

{
  Gemeenschappelijke opslaglaag.

  - IRdcFileStorage (Load/Save) per formaat, gekozen op extensie: .rdg (RDCMan, + sidecar) en .rdcx (JSON).
  - Externe wijziging: bij laden worden SHA-256 en tijdstempel onthouden. Bij opslaan naar hetzelfde bestand
    wordt gecontroleerd of het (of de sidecar) intussen door iets anders (bijv. RDCMan) is gewijzigd; zo ja, dan beslist de
    callback: herladen / overschrijven / annuleren. Zonder callback wordt niet overschreven.
  - Atomic save through TAtomicFile (mvrCommon mvr.Core.Files): <file>.tmp first, then replaced with MoveFileEx
    (REPLACE_EXISTING | WRITE_THROUGH). The first time a loaded file is overwritten, a <file>.bak is made.
  - "Opslaan als" naar de andere extensie converteert: .rdg -> .rdcx neemt de sidecar-extra's mee in de JSON,
    .rdcx -> .rdg schrijft de extra's naar een nieuwe sidecar.
}

interface

uses
  System.SysUtils,
  RdcmX.Model;

type
  ERdcStorageError = class(Exception);

  TRdcExternalChangeAction = (ecaReload, ecaOverwrite, ecaCancel);
  TRdcExternalChangeEvent = reference to function(AFile: TRdcFile): TRdcExternalChangeAction;
  TRdcSaveResult = (srSaved, srCancelled, srReloadRequested);

  IRdcFileStorage = interface
    ['{7B0B8E8C-2A55-4F0E-9C51-6B6F3F1E2D11}']
    function Load(const AFileName: string): TRdcFile;
    /// <summary>Schrijft (atomisch) zonder controle op externe wijzigingen; zie TRdcStorage.Save.</summary>
    procedure Save(AFile: TRdcFile; const AFileName: string);
  end;

  TRdcStorage = class abstract
  public
    class function ForFileName(const AFileName: string): IRdcFileStorage; static;
    class function Load(const AFileName: string): TRdcFile; static;
    /// <summary>Opslaan (AFileName leeg = huidige bestandsnaam). Bij een externe wijziging wordt AOnExternalChange gevraagd.</summary>
    class function Save(AFile: TRdcFile; const AFileName: string = ''; const AOnExternalChange: TRdcExternalChangeEvent = nil): TRdcSaveResult; static;
    class function HasExternalChange(AFile: TRdcFile): Boolean; static;
    class function FileHash(const AFileName: string): string; static;
    /// <summary>Hash of the sidecar that belongs to an .rdg; '' when there is none (or for another file type).</summary>
    class function SidecarHash(const AFileName: string): string; static;
  end;

implementation

uses
  System.Classes, System.Hash, System.IOUtils,
  mvr.Core.Files,
  mvr.Core.Lang,
  RdcmX.Storage.Json, RdcmX.Storage.Rdg, RdcmX.Storage.Sidecar;

type
  TRdgStorage = class(TInterfacedObject, IRdcFileStorage)
  public
    function Load(const AFileName: string): TRdcFile;
    procedure Save(AFile: TRdcFile; const AFileName: string);
  end;

  TJsonStorage = class(TInterfacedObject, IRdcFileStorage)
  public
    function Load(const AFileName: string): TRdcFile;
    procedure Save(AFile: TRdcFile; const AFileName: string);
  end;

{ TRdgStorage }

/// <summary>Copies a sidecar this version could not read to a free name (.unread, .unread2, ...), so that writing the
/// new sidecar loses nothing.</summary>
procedure KeepUnreadSidecar(const ASidecar: string);
var
  lNumber: Integer;
  lTarget: string;
begin
  lTarget := ASidecar + '.unread';
  lNumber := 1;
  while TFile.Exists(lTarget) do
  begin
    Inc(lNumber);
    lTarget := ASidecar + '.unread' + IntToStr(lNumber);
  end;
  TFile.Copy(ASidecar, lTarget, False);
end;

function TRdgStorage.Load(const AFileName: string): TRdcFile;
var
  lSidecar: string;
begin
  Result := TRdcRdgFormat.Read(TFile.ReadAllBytes(AFileName), AFileName);
  try
    lSidecar := TRdcSidecar.FileNameFor(AFileName);
    if TFile.Exists(lSidecar) then
      TRdcSidecar.Apply(Result, TFile.ReadAllText(lSidecar, TEncoding.UTF8));
  except
    Result.Free;
    raise;
  end;
end;

procedure TRdgStorage.Save(AFile: TRdcFile; const AFileName: string);
var
  lSidecar: string;
  lSidecarText: string;
  lUnread: Boolean;
begin
  lSidecar := TRdcSidecar.FileNameFor(AFileName);
  lSidecarText := TRdcSidecar.Build(AFile);
  // A sidecar that could not be read holds settings we do not know: leave it alone as long as there is nothing to
  // write, otherwise copy it first. Before the .rdg is written, so a failed copy changes nothing.
  lUnread := AFile.SidecarIgnored and SameFileName(ExpandFileName(AFileName), ExpandFileName(AFile.FileName)) and TFile.Exists(lSidecar);
  if lUnread and (lSidecarText <> '') then
    KeepUnreadSidecar(lSidecar);
  TAtomicFile.WriteBytes(AFileName, TRdcRdgFormat.Write(AFile));
  if lUnread and (lSidecarText = '') then
    Exit;
  AFile.SidecarIgnored := False;
  if lSidecarText <> '' then
    TAtomicFile.WriteBytes(lSidecar, TEncoding.UTF8.GetBytes(lSidecarText))
  else if TFile.Exists(lSidecar) then
    TFile.Delete(lSidecar); // niets meer te bewaren: verouderde sidecar opruimen
end;

{ TJsonStorage }

function TJsonStorage.Load(const AFileName: string): TRdcFile;
begin
  Result := TRdcJsonFormat.Read(TFile.ReadAllBytes(AFileName), AFileName);
end;

procedure TJsonStorage.Save(AFile: TRdcFile; const AFileName: string);
begin
  TAtomicFile.WriteBytes(AFileName, TRdcJsonFormat.Write(AFile));
end;

{ TRdcStorage }

class function TRdcStorage.ForFileName(const AFileName: string): IRdcFileStorage;
var
  lExtension: string;
begin
  lExtension := LowerCase(ExtractFileExt(AFileName));
  if lExtension = '.rdg' then
    Result := TRdgStorage.Create
  else if lExtension = '.rdcx' then
    Result := TJsonStorage.Create
  else
    raise ERdcStorageError.CreateFmt(_('Onbekend bestandstype "%s" (verwacht .rdg of .rdcx).'), [lExtension]);
end;

class function TRdcStorage.FileHash(const AFileName: string): string;
begin
  Result := THashSHA2.GetHashStringFromFile(AFileName, THashSHA2.TSHA2Version.SHA256);
end;

class function TRdcStorage.SidecarHash(const AFileName: string): string;
var
  lSidecar: string;
begin
  Result := '';
  if not SameText(ExtractFileExt(AFileName), '.rdg') then
    Exit;
  lSidecar := TRdcSidecar.FileNameFor(AFileName);
  if TFile.Exists(lSidecar) then
    Result := FileHash(lSidecar);
end;

class function TRdcStorage.Load(const AFileName: string): TRdcFile;
var
  lHash: string;
  lSidecarHash: string;
  lStorage: IRdcFileStorage;
  lTimestamp: TDateTime;
begin
  lStorage := ForFileName(AFileName);
  // Before reading: a change by someone else while we read then counts as an external change, instead of being
  // taken for what we loaded.
  lTimestamp := TFile.GetLastWriteTimeUtc(AFileName);
  lHash := FileHash(AFileName);
  lSidecarHash := SidecarHash(AFileName);
  Result := lStorage.Load(AFileName);
  try
    Result.FileName := AFileName;
    if SameText(ExtractFileExt(AFileName), '.rdcx') then
      Result.Format := ffRdcx
    else
      Result.Format := ffRdg;
    Result.LoadedHash := lHash;
    Result.LoadedSidecarHash := lSidecarHash;
    Result.LoadedTimestamp := lTimestamp;
    Result.BackupMade := False;
    Result.Modified := False;
  except
    Result.Free;
    raise;
  end;
end;

class function TRdcStorage.HasExternalChange(AFile: TRdcFile): Boolean;
begin
  Result := False;
  if (AFile.FileName = '') or (AFile.LoadedHash = '') then
    Exit;
  if not TFile.Exists(AFile.FileName) then
    Exit(True);
  // Tijdstempel als snelle check; de hash beslist (een touch zonder inhoudswijziging telt niet).
  if (TFile.GetLastWriteTimeUtc(AFile.FileName) <> AFile.LoadedTimestamp) and (FileHash(AFile.FileName) <> AFile.LoadedHash) then
    Exit(True);
  // Another PC that only changed RDCManagerX settings (route, SSH, ...) touches only the sidecar.
  Result := SidecarHash(AFile.FileName) <> AFile.LoadedSidecarHash;
end;

class function TRdcStorage.Save(AFile: TRdcFile; const AFileName: string; const AOnExternalChange: TRdcExternalChangeEvent): TRdcSaveResult;
var
  lAction: TRdcExternalChangeAction;
  lSameFile: Boolean;
  lTarget: string;
begin
  lTarget := AFileName;
  if lTarget = '' then
    lTarget := AFile.FileName;
  if lTarget = '' then
    raise ERdcStorageError.Create(_('Geen bestandsnaam om naar op te slaan.'));
  lSameFile := SameFileName(ExpandFileName(lTarget), ExpandFileName(AFile.FileName));

  if lSameFile and HasExternalChange(AFile) then
  begin
    if Assigned(AOnExternalChange) then
      lAction := AOnExternalChange(AFile)
    else
      lAction := ecaCancel;
    case lAction of
      ecaReload:
        Exit(srReloadRequested);
      ecaCancel:
        Exit(srCancelled);
    end;
  end;

  // Eenmalig een .bak van het origineel voordat een geladen bestand voor het eerst wordt overschreven.
  if lSameFile and not AFile.BackupMade and TFile.Exists(lTarget) then
  begin
    TFile.Copy(lTarget, lTarget + '.bak', True);
    AFile.BackupMade := True;
  end;

  ForFileName(lTarget).Save(AFile, lTarget);

  if not lSameFile then
    AFile.BackupMade := False;
  AFile.FileName := lTarget;
  if SameText(ExtractFileExt(lTarget), '.rdcx') then
    AFile.Format := ffRdcx
  else
    AFile.Format := ffRdg;
  AFile.LoadedHash := FileHash(lTarget);
  AFile.LoadedSidecarHash := SidecarHash(lTarget);
  AFile.LoadedTimestamp := TFile.GetLastWriteTimeUtc(lTarget);
  AFile.Modified := False;
  Result := srSaved;
end;

end.
