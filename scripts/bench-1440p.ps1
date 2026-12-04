<#
.SYNOPSIS
Runs the 1440p memory, profile and frame-generation comparisons on NVIDIA.
#>
[CmdletBinding()]
param(
    [string]$BaselineDarner,
    [string]$CandidateDarner,
    [string]$Exe,
    [string]$Seed,
    [string]$Route,
    [string]$HangSeed,
    [string]$HangRoute,
    [string]$StreamlineDir,
    [string]$Out,
    [ValidateRange(1, 10)][int]$Repeat = 3,
    [ValidateRange(30, 3600)][int]$Seconds = 360,
    [ValidateRange(0, 600)][int]$Warmup = 45,
    [string[]]$Case,
    [switch]$IncludeHardwareRT,
    [switch]$PlanOnly
)

$ErrorActionPreference = 'Stop'
$cases = @(
    @{ Name = 'release-x';   Build = 'release';   SeriesS = $false; Quality = 'high';   Pool = 'auto'; Adaptive = '0'; FG = 'off'; RT = 'off' },
    @{ Name = 'candidate-x'; Build = 'candidate'; SeriesS = $false; Quality = 'high';   Pool = 'auto'; Adaptive = '0'; FG = 'off'; RT = 'off' },
    @{ Name = 'pool-off-x';  Build = 'candidate'; SeriesS = $false; Quality = 'high';   Pool = '0';    Adaptive = '0'; FG = 'off'; RT = 'off' },
    @{ Name = 'pool-auto-s'; Build = 'candidate'; SeriesS = $true;  Quality = 'high';   Pool = 'auto'; Adaptive = '0'; FG = 'off'; RT = 'off' },
    @{ Name = 'medium-s';    Build = 'candidate'; SeriesS = $true;  Quality = 'medium'; Pool = 'auto'; Adaptive = '0'; FG = 'off'; RT = 'off' },
    @{ Name = 'adaptive-s';  Build = 'candidate'; SeriesS = $true;  Quality = 'medium'; Pool = 'auto'; Adaptive = '1'; FG = 'off'; RT = 'off' },
    @{ Name = 'framegen-s';  Build = 'candidate'; SeriesS = $true;  Quality = 'medium'; Pool = 'auto'; Adaptive = '1'; FG = '2';   RT = 'off' },
    @{ Name = 'hang-fg-off'; Build = 'candidate'; SeriesS = $false; Quality = 'high';   Pool = '0';    Adaptive = '0'; FG = 'off'; RT = 'off'; Dred = 'light' },
    @{ Name = 'hang-fg-2x';  Build = 'candidate'; SeriesS = $false; Quality = 'high';   Pool = '0';    Adaptive = '0'; FG = '2';   RT = 'off'; Dred = 'light' },
    @{ Name = 'soak-s';      Build = 'candidate'; SeriesS = $true;  Quality = 'medium'; Pool = 'auto'; Adaptive = '1'; FG = '2';   RT = 'off'; Soak = $true }
)
if ($IncludeHardwareRT) {
    $cases += @{ Name = 'hardware-rt-s'; Build = 'candidate'; SeriesS = $true; Quality = 'medium'; Pool = 'auto'; Adaptive = '1'; FG = 'off'; RT = 'hardware' }
    $cases += @{ Name = 'release-rt-x-2x'; Build = 'release'; SeriesS = $false; Quality = 'high'; Pool = 'auto'; Adaptive = '0'; FG = '2'; RT = 'hardware' }
    $cases += @{ Name = 'candidate-rt-x-2x'; Build = 'candidate'; SeriesS = $false; Quality = 'high'; Pool = 'auto'; Adaptive = '0'; FG = '2'; RT = 'hardware' }
}
if ($Case) {
    $Case = @($Case -split ',' | ForEach-Object { $_.Trim() })
    $unknown = @($Case | Where-Object { $_ -notin $cases.Name })
    if ($unknown.Count) { throw ('Unknown cases: ' + ($unknown -join ', ')) }
    $cases = @($cases | Where-Object { $_.Name -in $Case })
}

$plan = @(
    foreach ($item in $cases) {
        [pscustomobject]@{
            name = $item.Name; build = $item.Build; series_s = $item.SeriesS; textures = $item.Quality
            pool = $item.Pool; adaptive = $item.Adaptive; framegen = $item.FG; ray_tracing = $item.RT
            dred = $item.Dred; repeats = $(if ($item.Soak) { 1 } else { $Repeat })
            warmup = $Warmup; seconds = $(if ($item.Soak) { 1800 } else { $Seconds })
        }
    }
)
if ($PlanOnly) { ConvertTo-Json -InputObject $plan; return }
if ($env:OS -ne 'Windows_NT') { throw 'The benchmark needs Windows and a D3D12 GPU. Use -PlanOnly to preview it.' }

$binaries = @{ release = $BaselineDarner; candidate = $CandidateDarner }
foreach ($build in ($plan.build | Sort-Object -Unique)) {
    if (-not $binaries[$build] -or -not (Test-Path -LiteralPath $binaries[$build] -PathType Leaf)) {
        throw "Supply the $build diagnostics executable."
    }
    $binaries[$build] = (Get-Item -LiteralPath $binaries[$build]).FullName
}
if (-not $Exe -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) { throw 'Supply -Exe with the title executable.' }
if (-not $Seed -or -not (Test-Path -LiteralPath $Seed -PathType Container)) { throw 'Supply -Seed with a backed-up save folder.' }
if (-not $Route) { throw 'Supply a repeatable input route with -Route.' }
if ($HangSeed -and -not (Test-Path -LiteralPath $HangSeed -PathType Container)) { throw 'The hang save folder does not exist.' }
$Exe = (Get-Item -LiteralPath $Exe).FullName
$Seed = (Get-Item -LiteralPath $Seed).FullName
if ($HangSeed) { $HangSeed = (Get-Item -LiteralPath $HangSeed).FullName }
if (Test-Path -LiteralPath $Route -PathType Leaf) { $Route = (Get-Item -LiteralPath $Route).FullName }
if ($HangRoute -and (Test-Path -LiteralPath $HangRoute -PathType Leaf)) { $HangRoute = (Get-Item -LiteralPath $HangRoute).FullName }

if (-not $Out) { throw 'Supply a new -Out folder outside the repository.' }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$repo = (Split-Path -Parent $PSScriptRoot).TrimEnd('\', '/')
if ($Out.TrimEnd('\', '/') -eq $repo -or $Out.StartsWith($repo + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The benchmark output must be outside the repository.'
}
if (Test-Path -LiteralPath $Out) { throw "Choose a new output directory. $Out already exists." }

$envNames = 'DARNER_HOME', 'DARNER_CACHE_DIR', 'DARNER_STREAMLINE_DIR'
$savedEnvironment = @{}
foreach ($name in $envNames) { $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
if (-not $StreamlineDir) { $StreamlineDir = $savedEnvironment['DARNER_STREAMLINE_DIR'] }
if (-not $StreamlineDir) {
    $oldHome = $savedEnvironment['DARNER_HOME']
    if (-not $oldHome) { $oldHome = Join-Path $env:LOCALAPPDATA 'darner' }
    $StreamlineDir = Join-Path $oldHome 'nvidia-sdk\Streamline\bin\x64'
}
if (-not (Test-Path -LiteralPath (Join-Path $StreamlineDir 'sl.interposer.dll') -PathType Leaf)) {
    throw 'Supply -StreamlineDir with the installed NVIDIA SDK folder containing sl.interposer.dll.'
}
$StreamlineDir = (Get-Item -LiteralPath $StreamlineDir).FullName
New-Item -ItemType Directory -Path $Out | Out-Null
ConvertTo-Json -InputObject $plan | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $Out 'matrix.json')
$bench = Join-Path $PSScriptRoot 'bench.ps1'

function Invoke-Case($item, [string]$label, [int]$measureSeconds) {
    $env:DARNER_HOME = Join-Path $Out ($item.build + '-home')
    $env:DARNER_CACHE_DIR = Join-Path $Out ($item.build + '-cache')
    $env:DARNER_STREAMLINE_DIR = $StreamlineDir
    New-Item -ItemType Directory -Force -Path $env:DARNER_HOME, $env:DARNER_CACHE_DIR | Out-Null
    $switches = @{
        DARNER_ADVISOR = '0'; DARNER_UPDATE_CHECK = '0'; DARNER_AUTO_SWITCHES = '0'
        DARNER_TEXTURE_QUALITY = $item.textures; DARNER_POOL_SMALL = $item.pool
        DARNER_TEX_PARK_ADAPTIVE = $item.adaptive; DARNER_D3D12_DRED = $(if ($item.dred) { $item.dred } else { '0' })
    }
    $parameters = @{
        DarnerBinary = $binaries[$item.build]; Exe = $Exe; Label = $label
        Seed = $(if ($item.dred -and $HangSeed) { $HangSeed } else { $Seed })
        Route = $(if ($item.dred -and $HangRoute) { $HangRoute } else { $Route })
        Out = Join-Path $Out $label; Dlss = 'quality'; SeriesS = $item.series_s
        RayTracing = $item.ray_tracing; FrameGen = $item.framegen; FrameGenType = 'dlss'
        Seconds = $measureSeconds; Warmup = $item.warmup; CaptureEvery = 0; Switches = $switches
    }
    & $bench @parameters
    if (-not (Test-Path -LiteralPath (Join-Path $parameters.Out 'summary.json'))) {
        Write-Warning "$label produced no summary. See its logs in the output folder."
    }
}

try {
    foreach ($item in $plan | Where-Object { -not $_.dred }) {
        Invoke-Case $item ('warm-' + $item.name) 60
    }
    $measured = @($plan | Where-Object { $_.name -ne 'soak-s' })
    for ($round = 1; $round -le $Repeat; $round++) {
        if ($round % 2 -eq 0) { [array]::Reverse($measured) }
        foreach ($item in $measured) {
            Invoke-Case $item ('{0}-{1}' -f $item.name, $round) $item.seconds
        }
        if ($round % 2 -eq 0) { [array]::Reverse($measured) }
    }
    foreach ($item in $plan | Where-Object { $_.name -eq 'soak-s' }) {
        Invoke-Case $item $item.name $item.seconds
    }
    $summaries = @(Get-ChildItem -LiteralPath $Out -Directory | Where-Object { $_.Name -notlike 'warm-*' } |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'summary.json') } |
        Select-Object -ExpandProperty FullName)
    if ($summaries.Count) { & $bench -Compare $summaries }
} finally {
    foreach ($name in $envNames) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process') }
}
