# Tests run without starting ClevoTune or touching real GPU/EC settings.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText((Join-Path $root 'src/app.ps1')), [ref]$tokens, [ref]$errors)
foreach ($name in 'Pump-Ui','Invoke-MVolt','Wait-UiTask','Get-ResponsiveWeb','Invoke-UiOperation','Get-OverlayWorkArea','Refresh-OverlayMonitors','Save-OverlayUi') {
    $node = $ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name}.GetNewClosure(), $true)
    . ([scriptblock]::Create($node.Extent.Text))
}
function Assert($condition, $message) { if (-not $condition) { throw $message } }
function T($s) { $s }
function Apply-OverlayStyle { }
function Update-Overlay { }
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$script:MVolt = Join-Path $root 'build/SlowTool.exe'
& $compiler /nologo /langversion:5 /target:exe "/out:$script:MVolt" (Join-Path $PSScriptRoot 'SlowTool.cs')
if ($LASTEXITCODE) { throw 'Fixture compilation failed' }
$script:Polls = 0
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(20)
$timer.Add_Tick({$script:Polls++})
$timer.Start()
try {
    $result = Invoke-MVolt @('slow') 5000
    Assert ($result.Code -eq 0 -and $result.Raw.EndsWith("completed`r`n")) 'Large stdout/stderr must drain without deadlock'
    Assert ($script:Polls -gt 3) 'Dispatcher polling must continue during slow CLI calls'
    $script:Polls = 0
    $result = Invoke-MVolt @('hang') 250
    Assert ($result.Code -eq -1) 'Timed-out CLI must fail'
    Assert ($script:Polls -gt 2) 'Dispatcher polling must continue until timeout'
    $script:Polls = 0
    $null = Wait-UiTask ([Threading.Tasks.Task]::Delay(200))
    Assert ($script:Polls -gt 2) 'Asynchronous network task wait must keep dispatcher running'
} finally { $timer.Stop() }
$info = New-Object Diagnostics.ProcessStartInfo($script:MVolt, 'http')
$info.UseShellExecute = $false; $info.CreateNoWindow = $true; $info.RedirectStandardOutput = $true
$server = [Diagnostics.Process]::Start($info)
try {
    $port = $server.StandardOutput.ReadLine()
    $script:Polls = 0; $timer.Start()
    $web = Get-ResponsiveWeb "http://127.0.0.1:$port/test" '' 5000
    Assert ($web.Content -eq 'download ok' -and $script:Polls -gt 3) 'Real HTTP response must keep dispatcher polling'
    $download = Join-Path $root 'build/download-test.txt'
    Get-ResponsiveWeb "http://127.0.0.1:$port/download" $download 5000
    Assert ([IO.File]::ReadAllText($download) -eq 'download ok') 'Asynchronous download must preserve bytes'
    $failed = $false
    try { $null = Get-ResponsiveWeb "http://127.0.0.1:$port/timeout" '' 50 } catch { $failed = $true }
    Assert $failed 'HTTP timeout must fail rather than report success'
} finally {
    $timer.Stop()
    try { if (-not $server.HasExited) { $server.Kill() } } catch { }
    $server.Dispose()
}
$script:ui = @{Tabs=[pscustomobject]@{IsEnabled=$true}}
$script:Nested = $false
Invoke-UiOperation { Invoke-UiOperation {$script:Nested = $true} }
Assert (-not $script:Nested -and $ui.Tabs.IsEnabled -and -not $script:OperationBusy) 'No overlapping operations; controls restored'
try { Invoke-UiOperation {throw 'expected failure'} } catch { }
Assert ($ui.Tabs.IsEnabled -and -not $script:OperationBusy) 'Operation failure must restore controls'
$script:Exiting = $true
$cancelled = $false
try { $null = Invoke-MVolt @('slow') } catch { $cancelled = $true }
Assert $cancelled 'Do not start subprocesses during shutdown'
$script:Exiting = $false

# Use real WPF controls without showing a window or starting the application.
$window = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $root 'src/main.xaml')))
$script:ovl = New-Object Windows.Window
$script:Cfg = [pscustomobject]@{overlay=[pscustomobject]@{monitor='disconnected';pos=4;enabled=$false;font=14;opacity=55;cpu=$true;gpu=$true;clk=$true;fan=$true;mem=$false}}
foreach ($name in 'CmbOvlMonitor','CmbOvlPos','ChkOverlay','SlOvlFont','SlOvlOp','OvlCpu','OvlGpu','OvlClk','OvlFan','OvlMem') { $script:ui[$name] = $window.FindName($name) }
Refresh-OverlayMonitors
Assert ($ui.CmbOvlMonitor.SelectedIndex -eq 0 -and $Cfg.overlay.monitor -eq 'disconnected') 'Missing display falls back without discarding saved selection'
$bounds = Get-OverlayWorkArea
Assert ($bounds.Left -eq [Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Left) 'Missing display uses primary work area'
$script:Loading = $false
$ui.CmbOvlPos.SelectedIndex = 6
Save-OverlayUi
Assert ($Cfg.overlay.pos -eq 6 -and $Cfg.overlay.monitor -eq 'disconnected') 'Position persists without overwriting disconnected display'
$ui.CmbOvlMonitor.SelectedIndex = 1; $script:MonitorSelectionChanged = $true
Save-OverlayUi
Assert ($Cfg.overlay.monitor -eq [Windows.Forms.Screen]::AllScreens[0].DeviceName) 'Explicit monitor selection persists'
$window.Close(); $ovl.Close()

[Reflection.Assembly]::LoadFrom((Join-Path $root 'build/core-validation.dll')) | Out-Null
Assert ([ClevoTune.FanSafety]::UseAutomatic(1,$false,[double]::NaN,60)) 'Missing CPU temperature returns CPU fan to EC'
Assert ([ClevoTune.FanSafety]::UseAutomatic(2,$false,60,[double]::NaN)) 'Missing GPU temperature returns GPU fan to EC'
Assert (-not [ClevoTune.FanSafety]::UseAutomatic(2,$false,60,65)) 'Valid temperatures permit manual fan control'
Assert (-not [ClevoTune.FanSafety]::UseAutomatic(2,$true,95,[double]::NaN)) 'Detected overheat takes precedence over missing sensor and forces full cooling'
Assert ([ClevoTune.FanSafety]::UseAutomatic(2,$false,60,[double]::PositiveInfinity)) 'Invalid temperatures are not usable thermal feedback'
# Fan control against a fake EC: failed releases stay visible and are retried, hot floor, stall alarm, monotonic timers.
Add-Type -ReferencedAssemblies (Join-Path $root 'build/core-validation.dll') -TypeDefinition @"
using System; using System.Collections.Generic;
public class FakeEc : ClevoTune.ClevoEc {
    public int Temp = 60, Rpm = 3000, Duty = 0, AutoCalls = 0, LastRaw = -1;
    public bool FailAuto, FailDuty;
    public FakeEc() : base() { }
    public override int[] FanInfo(int idx) { return new int[] { Temp, Temp, Duty }; }
    public override int FanRpm(int idx) { return Rpm; }
    public override int ReadReg(int addr) { return 0; }
    public override void SetAuto(int idx) { AutoCalls++; if (FailAuto) throw new Exception("fake EC auto failure"); }
    public override void SetDuty(int idx, int raw) { if (FailDuty) throw new Exception("fake EC duty failure"); LastRaw = raw; }
}
"@
$F = [ClevoTune.FanSafety]
Assert ($F::ApplyHotFloor(0, 85, $false) -eq 40) 'Hot floor raises 0 % at 85 C'
Assert ($F::ApplyHotFloor(0, 85, $true) -eq 0) 'Hot floor leaves the failsafe decision alone'
Assert ($F::ApplyHotFloor(0, 70, $false) -eq 0) 'No floor below the hot threshold'
Assert ($F::ApplyHotFloor(60, 85, $false) -eq 60) 'Hot floor never lowers a higher duty'
Assert ($F::ApplyHotFloor(0, [double]::NaN, $false) -eq 0) 'No floor without a temperature'
$t0 = $F::NowMs(); Start-Sleep -Milliseconds 30
Assert (($F::NowMs() - $t0) -ge 20) 'NowMs advances monotonically'

$ch = New-Object ClevoTune.FanChannel
$ch.DutyPct = 50; $ch.Rpm = 0
Assert (-not $F::UpdateStall($ch, 1000)) 'Stall timer starts silently'
Assert (-not $F::UpdateStall($ch, 6000)) 'No stall alarm before 10 s'
Assert ($F::UpdateStall($ch, 11500)) 'Stall alarm after 10 s at 0 RPM'
Assert (-not $F::UpdateStall($ch, 12500)) 'Stall alarm fires once'
$ch.Rpm = 900
Assert (-not $F::UpdateStall($ch, 13500) -and -not $ch.Stalled) 'Rotation clears the stall'
$ch.Rpm = 0; $ch.DutyPct = 10
Assert (-not $F::UpdateStall($ch, 40000) -and -not $F::UpdateStall($ch, 60000)) 'Low duty at 0 RPM is not a stall'

$hw = New-Object ClevoTune.Hw($null, $null, 3700)
$ec = New-Object FakeEc
$hw.Ec = $ec
$f = $hw.Fans[0]; $f.Present = $true; $f.Mode = 2; $f.Fixed = 50
$ec.Temp = 60
$hw.Tick(1); $hw.Tick(1)
Assert ($f.Manual -and $ec.LastRaw -eq 127) 'Fixed 50 % is written to the EC'
# the EC starts failing: three errors, and the release fails too -> the fan must stay marked as forced
$ec.FailDuty = $true; $ec.FailAuto = $true
foreach ($v in 51, 52, 53) { $f.Fixed = $v; $hw.Tick(1) }
Assert $f.Manual 'A failed release must not mark the fan as returned to the EC'
$before = $ec.AutoCalls
$hw.Tick(1); $hw.Tick(1)
Assert ($ec.AutoCalls -gt $before) 'Release is retried on every tick during the hold'
Assert $f.Manual 'Still marked as forced while the release keeps failing'
$ec.FailAuto = $false
$hw.Tick(1)
Assert (-not $f.Manual) 'Fan is handed back once the EC answers again'
# hot floor through the control loop
$ec.FailDuty = $false; $ec.Temp = 85; $f.EcHoldUntilMs = 0; $f.Mode = 2; $f.Fixed = 0
$hw.Tick(1); $hw.Tick(1)
Assert ($ec.LastRaw -ge 102) 'Fixed 0 % on a 85 C machine is raised to the hot floor (40 %)'
$hw.Dispose()
Write-Output 'Runtime checks passed: responsive waits/timeouts, operation serialization, overlay monitor persistence/fallback, thermal failover policy, and fan control against a fake EC (failed release retried, hot floor, stall alarm).'
