unit RdcmX.Log;

{
  Optional debug log to a file: %LOCALAPPDATA%\RDCManagerX\debug.log. On with the command-line switch /debuglog
  or the setting debugLog (Help > Debuglog, can be switched and cleared at runtime). Holds events and disconnect
  codes, never passwords.

  The app's own layer over mvrCommon: TLogger (mvr.Core.Log) writes the file (thread-safe, rotates at 5 MB to
  debug.1.log) and mvr.Win.StackTrace records exception call stacks as module+offset, which
  Tools\map-lookup.py resolves against the .map file of the same Release build.
}

interface

uses
  System.SysUtils,
  mvr.Core.Log;

type
  TRdcLog = class abstract
  private
    class var FLogger: TLogger;
    class function GetEnabled: Boolean; static;
    class function GetFileName: string; static;
  public
    class constructor Create;
    class destructor Destroy;
    // aEnabled: the setting debugLog; /debuglog on the command line turns it on as well.
    class procedure Initialize(aEnabled: Boolean);
    // Switch at runtime (Help > Debuglog).
    class procedure SetEnabled(aValue: Boolean); static;
    // Empties the file; returns False when that failed (for example locked by another program).
    class function Clear: Boolean; static;
    class function FileExists: Boolean; static;
    class procedure Write(const aMessage: string);
    // Unexpected exception: class, message, address as module+offset (look it up in the .map file next to the
    // Release exe) and the call stack captured when it was raised. Call it inside the except block.
    class procedure WriteException(E: Exception; const aContext: string);
    class property Enabled: Boolean read GetEnabled;
    class property FileName: string read GetFileName;
  end;

implementation

uses
  System.IOUtils,
  mvr.Win.StackTrace;

const
  cMaxLogBytes = 5 * 1024 * 1024;

{ TRdcLog }

class constructor TRdcLog.Create;
begin
  FLogger := TLogger.Create(TPath.Combine(TPath.Combine(GetEnvironmentVariable('LOCALAPPDATA'), 'RDCManagerX'), 'debug.log'));
  FLogger.Enabled := False;
  FLogger.MaxSizeBytes := cMaxLogBytes;
end;

class destructor TRdcLog.Destroy;
begin
  FreeAndNil(FLogger);
end;

class function TRdcLog.GetEnabled: Boolean;
begin
  Result := FLogger.Enabled;
end;

class function TRdcLog.GetFileName: string;
begin
  Result := FLogger.FileName;
end;

class procedure TRdcLog.Initialize(aEnabled: Boolean);
begin
  SetEnabled(aEnabled or FindCmdLineSwitch('debuglog', True));
end;

class procedure TRdcLog.SetEnabled(aValue: Boolean);
begin
  if aValue = FLogger.Enabled then
    Exit;
  if not aValue then
  begin
    Write('--- Debuglog uit');
    FLogger.Enabled := False;
    Exit;
  end;
  FLogger.Enabled := True;
  Write('--- Start ' + ParamStr(0));
  // Only once the log is on: capturing a stack for every exception costs a little, and nobody reads it otherwise.
  // It stays installed after switching off again (see mvr.Win.StackTrace).
  TStackTrace.Install;
end;

class function TRdcLog.FileExists: Boolean;
begin
  Result := System.SysUtils.FileExists(FLogger.FileName);
end;

class function TRdcLog.Clear: Boolean;
begin
  Result := FLogger.Clear;
  if Result then
    Write('--- Debuglog geleegd ' + ParamStr(0));
end;

class procedure TRdcLog.Write(const aMessage: string);
begin
  FLogger.Info(aMessage);
end;

class procedure TRdcLog.WriteException(E: Exception; const aContext: string);
begin
  if not FLogger.Enabled or (E = nil) then
    Exit;
  try
    FLogger.Error(TStackTrace.ExceptionText(aContext, E));
  except
    // logging must never make the app fail
  end;
end;

end.
