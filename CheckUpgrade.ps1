# Run each phase in a separate Windows PowerShell process in the same disposable job.
[CmdletBinding()]
param([switch] $Verify)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    $env:RUNNER_OS -ne 'Windows' -or $PSVersionTable.PSEdition -ne 'Desktop' -or
    -not [Environment]::Is64BitProcess) {
    throw 'This check requires 64-bit Windows PowerShell on a GitHub-hosted Windows runner.'
}

$deadline = [DateTime]::UtcNow.AddSeconds(120)
$work = Join-Path $env:RUNNER_TEMP "upgrade-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
$stamp = Join-Path $work 'handoff.txt'
$candidate = Join-Path $PSScriptRoot 'setup.msi'
$manifest = Join-Path $PSScriptRoot 'windows-installer.json'
$targetVersion = '0.9.0'
$baselineVersion = '0.8.0'
$baselineHash = '486c6366bfbf65a6cb14e3fa88d1d88f53517f625251fa6310a66e2a8e025021'
$baselineRegistration = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{73297D15-7D5A-82B1-B059-15AB68418AE5}'
$installDir = Join-Path $env:LOCALAPPDATA 'Programs\KOGG LINK'
$appPath = Join-Path $installDir 'KOGG LINK.exe'
$stateDir = Join-Path $env:LOCALAPPDATA 'KOGG LINK'
$prefs = Join-Path $stateDir 'compact-widget.json'
$canary = '{"Left":74,"Top":119,"Locked":true}'
$menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'KOGG LINK'
$desktop = [Environment]::GetFolderPath('DesktopDirectory')
$shortcuts = @{
    "$menu\KOGG LINK.lnk" = ''
    "$menu\KOGG LINK Edge Bar.lnk" = '--edge-bar'
    "$menu\KOGG LINK (Administrator).lnk" = '--run-as-admin'
    "$desktop\KOGG LINK.lnk" = ''
}

function Get-RemainingMilliseconds {
    $ms = [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds
    if ($ms -le 0) { throw 'The upgrade check exceeded 120 seconds.' }
    return $ms
}

function Invoke-TestMsi([string]$arguments) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path $env:SystemRoot 'System32\msiexec.exe'
    $info.Arguments = "$arguments /qn /norestart REBOOT=ReallySuppress MSIRESTARTMANAGERCONTROL=DisableShutdown MSIDISABLERMRESTART=1"
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $proc = [Diagnostics.Process]::Start($info)
    try {
        if (-not $proc.WaitForExit((Get-RemainingMilliseconds))) { throw 'Windows Installer timed out.' }
        if ($proc.ExitCode -ne 0) { throw "Windows Installer returned $($proc.ExitCode)." }
    } finally {
        $proc.Dispose()
    }
}

function Assert-Installed([string]$version) {
    if ((Get-Item -LiteralPath $appPath).VersionInfo.ProductVersion -ne $version) {
        throw "Expected KOGG LINK $version."
    }
    $shell = New-Object -ComObject WScript.Shell
    foreach ($path in $shortcuts.Keys) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing shortcut $([IO.Path]::GetFileName($path))." }
        $link = $shell.CreateShortcut($path)
        if ($link.TargetPath -ne $appPath -or $link.Arguments -cne $shortcuts[$path]) {
            throw "Incorrect shortcut $([IO.Path]::GetFileName($path))."
        }
    }
}

function Assert-Preferences {
    if (-not [IO.File]::Exists($prefs) -or [IO.File]::ReadAllText($prefs) -cne $canary) {
        throw 'Saved widget preferences changed.'
    }
}

if (-not $Verify) {
    if ((Test-Path -LiteralPath $installDir) -or (Test-Path -LiteralPath $stateDir) -or
        (Get-Process -Name 'KOGG LINK' -ErrorAction SilentlyContinue)) {
        throw 'A clean runner is required.'
    }
    foreach ($path in $shortcuts.Keys) {
        if (Test-Path -LiteralPath $path) { throw 'Unexpected existing shortcut.' }
    }
    $null = New-Item -Path $work -ItemType Directory
    $previous = Join-Path $work 'baseline.msi'
    $baselineUrl = "https://github.com/ukeme02/kogg-link-downloads/releases/download/v$baselineVersion/KOGG-LINK-Setup-x64.msi"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing -Uri $baselineUrl -OutFile $previous -TimeoutSec 45
    if ((Get-FileHash -LiteralPath $previous -Algorithm SHA256).Hash -ne $baselineHash) {
        throw 'Baseline installer hash mismatch.'
    }
    Invoke-TestMsi ('/i "{0}" ADMINSHORTCUT=1 DESKTOPSHORTCUT=1' -f $previous)
    Assert-Installed $baselineVersion
    $null = [IO.Directory]::CreateDirectory($stateDir)
    [IO.File]::WriteAllText($prefs, $canary)
    Write-Host "PASS Installed $baselineVersion with both optional shortcuts and saved preferences."

    # Use the updater already installed on the runner. Only the signed feed is
    # supplied locally so a prerelease can be tested before production rollout.
    $assembly = [Reflection.Assembly]::LoadFrom($appPath)
    if ($assembly.Location -ne $appPath) { throw 'Expected the installed application.' }
    $type = $assembly.GetType('KoggLink.Desktop.ReleaseUpdate', $true)
    $static = [Reflection.BindingFlags]'NonPublic,Public,Static'
    $instance = [Reflection.BindingFlags]'NonPublic,Public,Instance'
    $release = $type.GetMethod('Parse', $static).Invoke($null, [object[]]@([IO.File]::ReadAllText($manifest)))
    if (-not $type.GetProperty('IsNewer', $instance).GetValue($release, $null) -or
        $type.GetProperty('Version', $instance).GetValue($release, $null).ToString() -ne $targetVersion) {
        throw "The installed updater did not recognize $targetVersion as a newer release."
    }
    $parameters = [object[]]@($null, [Threading.CancellationToken]::None)
    $download = $type.GetMethod('DownloadAsync', $instance).Invoke($release, $parameters)
    if (-not $download.Wait((Get-RemainingMilliseconds))) { throw 'Updater download timed out.' }
    $msi = $download.GetAwaiter().GetResult()
    if (-not [IO.Path]::IsPathRooted($msi) -or
        (Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash) {
        throw 'The updater did not download the verified release.'
    }
    Write-Host 'PASS Verified the signed manifest and the MSI downloaded by the updater.'
    [IO.File]::WriteAllLines($stamp, [string[]]@([DateTime]::UtcNow.Ticks, $deadline.Ticks))
    $null = $type.GetMethod('StartInstaller', $instance).Invoke($release, [object[]]@($msi))
    # The installer worker waits for this process to exit.
    exit 0
}

$times = [IO.File]::ReadAllLines($stamp)
$handoff = [DateTime]::new([long]$times[0], [DateTimeKind]::Utc)
$deadline = [DateTime]::new([long]$times[1], [DateTimeKind]::Utc)
if ($deadline -le $handoff -or ($deadline - $handoff).TotalSeconds -gt 120) { throw 'Invalid test state.' }
do {
    $null = Get-RemainingMilliseconds
    Start-Sleep -Milliseconds 350
    $launched = @(Get-Process -Name 'KOGG LINK' -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -eq $appPath -and $_.StartTime.ToUniversalTime() -ge $handoff
    })
} until ($launched.Count -gt 0)
if ($launched.Count -ne 1) { throw 'Expected one fresh instance of KOGG LINK.' }
$app = $launched[0]
Start-Sleep -Seconds 2
if ($app.HasExited -or $app.Path -ne $appPath -or $app.MainModule.FileVersionInfo.ProductVersion -ne $targetVersion) {
    throw 'The upgraded application did not stay running.'
}
Assert-Installed $targetVersion
Assert-Preferences
if (Test-Path -LiteralPath $baselineRegistration) {
    throw 'The baseline installer is still registered.'
}
Write-Host "PASS Upgraded to $targetVersion, relaunched, and preserved all four shortcuts and saved preferences."

# The dashboard hides to the tray on window close. Stop only this runner's
# freshly launched process, then allow its bundled runtime to exit on EOF.
$app.Kill()
if (-not $app.WaitForExit((Get-RemainingMilliseconds))) { throw 'Application shutdown timed out.' }
$runtime = Join-Path $installDir 'runtime\node.exe'
while (Get-Process -Name node -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $runtime }) {
    $null = Get-RemainingMilliseconds
    Start-Sleep -Milliseconds 250
}
Invoke-TestMsi ('/x "{0}"' -f $candidate)
foreach ($path in @($appPath, $runtime) + @($shortcuts.Keys)) {
    if (Test-Path -LiteralPath $path) { throw "Uninstall left $([IO.Path]::GetFileName($path)) behind." }
}
Assert-Preferences
Write-Host 'PASS Removed the application and shortcuts while keeping saved preferences.'
