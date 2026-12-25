<#
.SYNOPSIS
    Guarda ou restaura as alteracoes feitas em vendor\sm64ex (que nao e versionado).
.DESCRIPTION
    Sem parametros, copia as alteracoes de vendor\sm64ex para tools\patches.
    Rode antes de commitar mudancas no core.
    Com -Restore, aplica tools\patches em um clone limpo do sm64ex.
.EXAMPLE
    .\tools\sync_sm64ex.ps1
    .\tools\sync_sm64ex.ps1 -Restore
#>
param(
    [switch]$Restore,
    [string]$Sm64exDir
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not $Sm64exDir) { $Sm64exDir = Join-Path $root 'vendor\sm64ex' }
$patches = Join-Path $PSScriptRoot 'patches'
$patch = Join-Path $patches 'sm64ex_headless.patch'
$savedHeadless = Join-Path $patches 'headless'
$headless = Join-Path $Sm64exDir 'src\pc\headless'

function Invoke-Git {
    & git -C $Sm64exDir @args
    if ($LASTEXITCODE -ne 0) { throw "git $args falhou (codigo $LASTEXITCODE)." }
}

if ($Restore) {
    if (Test-Path $headless) {
        throw "'$headless' ja existe. Apague a pasta se quiser mesmo restaurar por cima."
    }
    Invoke-Git apply --ignore-whitespace $patch
    Copy-Item -Recurse $savedHeadless $headless
    Write-Host "Alteracoes aplicadas em $Sm64exDir"
} else {
    New-Item -ItemType Directory -Force $savedHeadless | Out-Null
    Invoke-Git -c core.safecrlf=false diff --output=$patch HEAD
    Get-ChildItem $savedHeadless -File | Remove-Item
    Copy-Item (Join-Path $headless '*') $savedHeadless
    Write-Host "Alteracoes guardadas em $patches"
}
