<#
.SYNOPSIS
Compares a PresentMon 2.x display CSV with the Darner report for the same window.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Csv,
    [Parameter(Mandatory)][string]$Run,
    [string]$ProcessName = 'darner.exe',
    [string]$ProcessIdFilter,
    [string]$SwapChainAddress
)

$ErrorActionPreference = 'Stop'
$summary = Get-Content -Raw -LiteralPath (Join-Path $Run 'summary.json') | ConvertFrom-Json
$rows = @(Import-Csv -LiteralPath $Csv | Where-Object {
    $_.Application -ieq $ProcessName -and
    (-not $ProcessIdFilter -or $_.ProcessID -eq $ProcessIdFilter) -and
    (-not $SwapChainAddress -or $_.SwapChainAddress -eq $SwapChainAddress)
})
if (-not $rows.Count) { throw 'No rows match the selected process and swap chain.' }
if ($rows[0].PSObject.Properties.Name -notcontains 'DisplayedTime') {
    throw 'The CSV needs the PresentMon 2.x DisplayedTime column with display tracking enabled.'
}
$chains = @($rows | Group-Object -Property ProcessID, SwapChainAddress)
if ($chains.Count -ne 1) { throw 'Select one process and swap chain with -ProcessIdFilter and -SwapChainAddress.' }

$shown = 0
$durationMs = 0.0
$frameTypes = @{}
foreach ($row in $rows) {
    $time = 0.0
    if (-not [double]::TryParse($row.DisplayedTime, [Globalization.NumberStyles]::Float,
        [Globalization.CultureInfo]::InvariantCulture, [ref]$time) -or $time -le 0) { continue }
    $shown++
    $durationMs += $time
    $type = if ($row.FrameType) { $row.FrameType } else { 'Unclassified' }
    $frameTypes[$type]++
}
if ($shown -eq 0) { throw 'The selected swap chain has no displayed events.' }

$fg = $summary.framegen
$observed = if ($fg.presents_on -gt 0 -and $fg.frames_shown -gt 0) { $fg.frames_shown + $fg.presents_off }
[pscustomobject]@{
    run = $summary.label
    presentmon_displayed_events = $shown
    presentmon_frame_types = $frameTypes
    presentmon_displayed_fps = [math]::Round(1000 * $shown / $durationMs, 2)
    darner_rendered_fps_median = $summary.median.fps
    streamline_shown_including_fg_off = $observed
    streamline_generated = $fg.generated_frames
    displayed_event_delta = $(if ($null -ne $observed) { $shown - $observed })
}
