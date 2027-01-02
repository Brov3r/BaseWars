[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Tag,
    [switch] $Create,
    [string] $WorkshopId,
    [switch] $DryRun,
    [string] $GameDir = (Join-Path $PSScriptRoot '..\..\..\..')
)

$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot '..\.github\scripts\workshop.py'
$arguments = @($scriptPath, $Tag, '--game-dir', (Resolve-Path -LiteralPath $GameDir).Path)
if ($Create) { $arguments += '--create' }
if ($WorkshopId) { $arguments += @('--workshop-id', $WorkshopId) }
if ($DryRun) { $arguments += '--dry-run' }

& python -B @arguments
if ($LASTEXITCODE -ne 0) { throw "Workshop preparation or publication failed (exit $LASTEXITCODE)." }
