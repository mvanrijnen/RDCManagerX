unit RdcmX.PinnedDll;

{
  Loads a DLL that is embedded in the exe (RCDATA, uncompressed) and pinned by SHA-256, the same way tsbridge.dll is
  loaded (RdcmX.Tailscale; not migrated yet, see TODO.md):
  - installed versions (setup.exe/MSI) put <name>.dll next to the exe (Program Files, admin-only, and allowed by
    AppLocker/WDAC rules that block DLLs from the profile): used when its hash matches, nothing is extracted;
  - otherwise (portable zip) extracted to %LOCALAPPDATA%\RDCManagerX\bin\<name>-<hash16>.dll (temp file + MoveFileEx; older versions cleaned up);
  - opened without write/delete sharing, hashed, and loaded by full path while still held open, so it cannot be
    replaced between the check and the load;
  - LOAD_LIBRARY_SEARCH_SYSTEM32: its own imports come only from System32, never from the user-writable folder.
  The DLL is never unloaded.
}

interface

uses
  Winapi.Windows;

/// <summary>aResource: RCDATA name; aBaseName: file name without extension (e.g. WebView2Loader); aSha256: lower-case
/// hex. Returns the module (0 with aError) and the full path it was loaded from.</summary>
function RdcLoadPinnedDll(const aResource, aBaseName, aSha256: string; out aPath, aError: string): HMODULE;
/// <summary>Same, with the folder an installer puts the DLL in (RdcLoadPinnedDll: the exe folder; tests pass their own).</summary>
function RdcLoadPinnedDllFrom(const aInstallFolder, aResource, aBaseName, aSha256: string; out aPath, aError: string): HMODULE;

implementation

uses
  System.Classes, System.Hash, System.IOUtils, System.SysUtils;

const
  // LoadLibraryEx flag (Windows 8+, not in Winapi.Windows of Delphi 12).
  LOAD_LIBRARY_SEARCH_SYSTEM32 = $00000800;

function StreamSha256(aStream: TStream): string;
begin
  aStream.Position := 0;
  Result := LowerCase(THashSHA2.GetHashString(aStream, THashSHA2.TSHA2Version.SHA256));
end;

function FileHasHash(const aPath, aSha256: string): Boolean;
var
  lStream: TFileStream;
begin
  Result := False;
  if not TFile.Exists(aPath) then
    Exit;
  try
    lStream := TFileStream.Create(aPath, fmOpenRead or fmShareDenyWrite);
    try
      Result := SameText(StreamSha256(lStream), aSha256);
    finally
      lStream.Free;
    end;
  except
    Result := False;
  end;
end;

procedure CleanupOld(const aKeep, aBaseName: string);
var
  lFile: string;
begin
  // Extracted copies of earlier versions (fails while another RDCManagerX uses one; then later).
  for lFile in TDirectory.GetFiles(ExtractFilePath(aKeep), aBaseName + '-*.dll') do
    if not SameText(lFile, aKeep) then
      try
        TFile.Delete(lFile);
      except
        // in use
      end;
end;

function Extract(const aResource, aBaseName, aPath, aSha256: string; out aError: string): Boolean;
var
  lOutput: TFileStream;
  lResource: TResourceStream;
  lTemp: string;
begin
  aError := '';
  if FileHasHash(aPath, aSha256) then
    Exit(True);
  lTemp := '';
  try
    TDirectory.CreateDirectory(ExtractFilePath(aPath));
    lTemp := aPath + '.' + TGUID.NewGuid.ToString + '.tmp';
    lResource := TResourceStream.Create(HInstance, aResource, RT_RCDATA);
    try
      lOutput := TFileStream.Create(lTemp, fmCreate or fmShareExclusive);
      try
        lOutput.CopyFrom(lResource, 0);
      finally
        lOutput.Free;
      end;
    finally
      lResource.Free;
    end;
    if not MoveFileEx(PChar(lTemp), PChar(aPath), MOVEFILE_REPLACE_EXISTING) then
    begin
      aError := SysErrorMessage(GetLastError);
      DeleteFile(lTemp);
      // Another RDCManagerX may just have extracted (and loaded) it: then that file is fine.
      Exit(FileHasHash(aPath, aSha256));
    end;
    CleanupOld(aPath, aBaseName);
    Result := True;
  except
    on E: Exception do
    begin
      aError := E.Message;
      if (lTemp <> '') and TFile.Exists(lTemp) then
        DeleteFile(lTemp);
      Result := False;
    end;
  end;
end;

function RdcLoadPinnedDll(const aResource, aBaseName, aSha256: string; out aPath, aError: string): HMODULE;
begin
  Result := RdcLoadPinnedDllFrom(ExtractFilePath(ParamStr(0)), aResource, aBaseName, aSha256, aPath, aError);
end;

function RdcLoadPinnedDllFrom(const aInstallFolder, aResource, aBaseName, aSha256: string; out aPath, aError: string): HMODULE;
var
  lFile: THandle;
  lStream: THandleStream;
  lHash: string;
begin
  Result := 0;
  aError := '';
  if aSha256 = '' then
  begin
    aError := Format('%s has no pinned hash in this build', [aBaseName]);
    Exit;
  end;
  // Installed next to the exe (setup.exe/MSI): only the copy of this build. The hash is checked again below, while
  // the file is held open.
  aPath := TPath.Combine(aInstallFolder, aBaseName + '.dll');
  if not FileHasHash(aPath, aSha256) then
  begin
    aPath := TPath.Combine(TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'bin'), Format('%s-%s.dll', [aBaseName, Copy(aSha256, 1, 16)]));
    if FindResource(HInstance, PChar(aResource), RT_RCDATA) = 0 then
    begin
      aError := Format('%s is not embedded in this build', [aBaseName]);
      Exit;
    end;
    if not Extract(aResource, aBaseName, aPath, aSha256, aError) then
      Exit;
  end;
  lFile := CreateFile(PChar(aPath), GENERIC_READ, FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if lFile = INVALID_HANDLE_VALUE then
  begin
    aError := SysErrorMessage(GetLastError);
    Exit;
  end;
  try
    lStream := THandleStream.Create(lFile);
    try
      lHash := StreamSha256(lStream);
    finally
      lStream.Free;
    end;
    if not SameText(lHash, aSha256) then
    begin
      aError := Format('%s changed after extraction (SHA-256 %s, expected %s)', [aBaseName, lHash, aSha256]);
      Exit;
    end;
    Result := LoadLibraryEx(PChar(aPath), 0, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if Result = 0 then
      aError := SysErrorMessage(GetLastError);
  finally
    CloseHandle(lFile);
  end;
end;

end.
