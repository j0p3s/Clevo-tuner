# Self-update checks against the real GitHub release (downloads the current release asset into a temp folder).
# Nothing in the app folder is touched and the restarted "program" is a harmless stub.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$src = [IO.File]::ReadAllText((Join-Path $root 'src/app.ps1'))
$ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$null, [ref]$null)
$want = 'Wait-UiTask', 'Get-ResponsiveWeb', 'Invoke-Download', 'Get-AppRelease', 'Test-NewerRelease', 'Get-LauncherPids', 'Install-AppUpdate'
foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    if ($want -contains $f.Name) { . ([scriptblock]::Create($f.Extent.Text)) }
}
$UpdateRepo = 'j0p3s/Clevo-tuner'
function T([string]$k) { $k }
function Log([string]$m) { $script:LogLines += $m }
function Pump-Ui { }
function Show-Splash($t) { }
function Close-Splash { }
function Exit-App { $script:Exited = $true }
# never launch the real helper from the test; it is run by hand below
function Start-Process { $script:HelperArgs = $args }
$script:Exiting = $false; $script:LogLines = @(); $IsAdmin = $true; $TrayStart = $true
$win = [pscustomobject]@{ IsVisible = $false }

# 1. latest release parses, has a .cmd asset with a sha256 digest
$env:CT_EXE = ''
$rel = Get-AppRelease
if (-not $rel.Version -or -not $rel.Asset) { throw 'release or .cmd asset missing' }
if ([string]$rel.Asset.digest -notmatch '^sha256:') { throw 'release asset has no digest; the updater now refuses such a release' }
$AppVersion = '0.0.1'
if (-not (Test-NewerRelease $rel)) { throw 'older version must see an update' }
$AppVersion = $rel.Version.ToString()
if (Test-NewerRelease $rel) { throw 'same version must not see an update' }
$env:CT_EXE = '1'
if (-not (Get-AppRelease).Asset.name.EndsWith('.exe')) { throw 'exe edition must pick the .exe asset' }
$env:CT_EXE = ''

# 2. full install into a temp folder: versioned name is renamed, old file removed, stub restarted
$dir = Join-Path $env:TEMP ('ct-upd-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $dir | Out-Null
$CacheDir = $dir; $LogPath = Join-Path $dir 'log.txt'
try {
    $AppVersion = '0.0.1'
    $Self = Join-Path $dir 'ClevoTune.v0.0.1.cmd'; $SelfDir = $dir
    Set-Content -LiteralPath $Self -Value 'old' -Encoding ASCII
    $script:Exited = $false
    Install-AppUpdate $rel
    if (-not $script:Exited) { throw 'Exit-App was not called' }
    $final = Join-Path $dir ('ClevoTune.v' + $rel.Tag.TrimStart('v') + '.cmd')
    if (-not (Test-Path -LiteralPath ($final + '.download'))) { throw 'download missing' }
    $helper = Get-ChildItem $dir -Filter 'update-*.ps1' | Select-Object -First 1
    if (-not $helper) { throw 'helper script missing' }
    # Swap the restart for a marker so the real app is not launched, then let the helper finish.
    $h = [IO.File]::ReadAllText($helper.FullName).Replace('try { Start-Process @p }', 'try { Set-Content -LiteralPath (Join-Path (Split-Path -Parent $run) "started.txt") -Value ($run + "|" + $startArgs) }')
    [IO.File]::WriteAllText($helper.FullName, $h)
    $h = $h.Replace("foreach (`$id in @($PID", "foreach (`$id in @(0")
    [IO.File]::WriteAllText($helper.FullName, $h)
    & powershell -NoProfile -ExecutionPolicy Bypass -File $helper.FullName
    if (-not (Test-Path -LiteralPath $final)) { throw 'new version not in place' }
    if (Test-Path -LiteralPath $Self) { throw 'old version not removed' }
    $started = (Get-Content -LiteralPath (Join-Path $dir 'started.txt') -Raw).Trim()
    if ($started -ne ($final + '|/tray')) { throw "unexpected restart: $started" }
    if ((Get-FileHash -LiteralPath $final -Algorithm SHA256).Hash -ne ([string]$rel.Asset.digest).Substring(7).ToUpperInvariant() -and [string]$rel.Asset.digest) { throw 'hash differs' }
    if (Test-Path -LiteralPath $helper.FullName) { throw 'helper did not delete itself' }

    # 3. a damaged download is rejected and cleaned up
    $Self = Join-Path $dir 'ClevoTune.v0.0.1.cmd'
    Set-Content -LiteralPath $Self -Value 'old' -Encoding ASCII
    $bad = @{ Tag = $rel.Tag; Version = $rel.Version; Url = ''; Asset = [pscustomobject]@{ size = $rel.Asset.size; digest = 'sha256:' + ('0' * 64); browser_download_url = $rel.Asset.browser_download_url } }
    $failed = $false
    try { Install-AppUpdate $bad } catch { $failed = $_.Exception.Message -like 'checksum mismatch*' }
    if (-not $failed) { throw 'checksum mismatch not detected' }
    if (Get-ChildItem $dir -Filter '*.download') { throw 'damaged download left behind' }
    # 4. a release without a checksum is refused, and so is a download address outside the project's releases
    $nod = @{ Tag = $rel.Tag; Version = $rel.Version; Url = ''; Asset = [pscustomobject]@{ size = $rel.Asset.size; digest = ''; browser_download_url = $rel.Asset.browser_download_url } }
    $failed = $false
    try { Install-AppUpdate $nod } catch { $failed = $_.Exception.Message -like 'the release has no checksum*' }
    if (-not $failed) { throw 'release without checksum was not refused' }
    $evil = @{ Tag = $rel.Tag; Version = $rel.Version; Url = ''; Asset = [pscustomobject]@{ size = $rel.Asset.size; digest = $rel.Asset.digest; browser_download_url = 'https://github.com/someone-else/Clevo-tuner/releases/download/v9.9.9/ClevoTune.cmd' } }
    $failed = $false
    try { Install-AppUpdate $evil } catch { $failed = $_.Exception.Message -like 'the download address*' }
    if (-not $failed) { throw 'foreign download address was not refused' }
    if (Get-ChildItem $dir -Filter '*.download') { throw 'download left behind' }

    # 5. a file changed after the download is not installed by the helper; the previous version stays
    $Self = Join-Path $dir 'ClevoTune.v0.0.1.cmd'
    Set-Content -LiteralPath $Self -Value 'old' -Encoding ASCII
    Get-ChildItem $dir -Filter 'update-*.ps1' | Remove-Item -Force
    Remove-Item -LiteralPath (Join-Path $dir ('ClevoTune.v' + $rel.Tag.TrimStart('v') + '.cmd')) -Force -ErrorAction SilentlyContinue
    $script:Exited = $false
    Install-AppUpdate $rel
    $final = Join-Path $dir ('ClevoTune.v' + $rel.Tag.TrimStart('v') + '.cmd')
    Add-Content -LiteralPath ($final + '.download') -Value 'tampered' -Encoding ASCII
    $helper = Get-ChildItem $dir -Filter 'update-*.ps1' | Select-Object -First 1
    $h = [IO.File]::ReadAllText($helper.FullName).Replace('try { Start-Process @p }', 'try { Set-Content -LiteralPath (Join-Path (Split-Path -Parent $run) "started2.txt") -Value $run }')
    $h = $h.Replace("foreach (`$id in @($PID", "foreach (`$id in @(0")
    [IO.File]::WriteAllText($helper.FullName, $h)
    & powershell -NoProfile -ExecutionPolicy Bypass -File $helper.FullName
    if (Test-Path -LiteralPath $final) { throw 'tampered download was installed' }
    if (-not (Test-Path -LiteralPath $Self)) { throw 'previous version was lost' }
    if (Test-Path -LiteralPath ($final + '.download')) { throw 'tampered download left behind' }
} finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
Write-Output "Updater checks passed (release $($rel.Tag): asset selection, version compare, download + checksum, file swap, restart args, damaged download rejected, missing checksum and foreign URL refused, tampered file not installed)."
