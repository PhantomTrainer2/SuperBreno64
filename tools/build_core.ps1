<#
.SYNOPSIS
    Compila libsm64_core.dll (sm64ex headless) e test_bridge.exe.
.DESCRIPTION
    Chama o bash do MSYS2 diretamente no ambiente MINGW64, sem depender do PATH
    do Windows. Os resultados vao para build\core na raiz do projeto.
.EXAMPLE
    .\tools\build_core.ps1 -Test
#>
param(
    [string]$Msys2Root = 'C:\msys64',
    [int]$Jobs = [Environment]::ProcessorCount,
    # Apaga antes os objetos do build headless (o build padrao nao e tocado)
    [switch]$Clean,
    # Roda test_bridge.exe no final
    [switch]$Test
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$bash = Join-Path $Msys2Root 'usr\bin\bash.exe'
$outDir = Join-Path $root 'build\core'

if (-not (Test-Path $bash)) {
    throw "MSYS2 nao encontrado em '$Msys2Root'. Use -Msys2Root para indicar a pasta."
}
if (-not (Test-Path (Join-Path $root 'vendor\sm64ex\baserom.us.z64'))) {
    throw 'Falta vendor\sm64ex\baserom.us.z64.'
}

$saved = @{}
foreach ($name in 'MSYSTEM', 'OS', 'SM64_ROOT', 'SM64_JOBS', 'SM64_CLEAN') {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}
try {
    $env:MSYSTEM = 'MINGW64'
    $env:OS = 'Windows_NT' # O Makefile detecta o Windows por esta variavel
    $env:SM64_ROOT = $root
    $env:SM64_JOBS = $Jobs
    $env:SM64_CLEAN = [int][bool]$Clean

    # -l carrega o perfil do MSYS2, que poe /mingw64/bin na frente do PATH
    & $bash -l ($PSScriptRoot.Replace('\', '/') + '/build_core.sh')
    if ($LASTEXITCODE -ne 0) {
        throw "O build falhou (codigo $LASTEXITCODE)."
    }
} finally {
    foreach ($name in $saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $saved[$name])
    }
}

Write-Host "Pronto: $outDir"

if ($Test) {
    & (Join-Path $outDir 'test_bridge.exe')
    if ($LASTEXITCODE -ne 0) {
        throw "test_bridge falhou (codigo $LASTEXITCODE)."
    }
}
