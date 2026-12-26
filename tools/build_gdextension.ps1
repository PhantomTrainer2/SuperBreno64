<#
.SYNOPSIS
    Compila o godot-cpp e o GDExtension SM64Runtime para o Godot 4.8.
.DESCRIPTION
    Roda o SCons do .venv no ambiente MINGW64 e copia libsm64_core.dll para o
    projeto Godot. Compile o core antes, com build_core.ps1.
    Feche o editor do Godot antes: ele mantem a DLL da extensao aberta.
.EXAMPLE
    .\tools\build_gdextension.ps1
    .\tools\build_gdextension.ps1 -Release
#>
param(
    [ValidateSet('template_debug', 'template_release')]
    [string]$Target = 'template_debug', # a que o editor do Godot carrega
    # O mesmo que -Target template_release: otimizada e sem simbolos, para o jogo exportado
    [switch]$Release,
    [string]$Msys2Root = 'C:\msys64',
    [int]$Jobs = [Environment]::ProcessorCount,
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
if ($Release) { $Target = 'template_release' }

$root = Split-Path -Parent $PSScriptRoot
$bash = Join-Path $Msys2Root 'usr\bin\bash.exe'
$scons = Join-Path $root '.venv\Scripts\scons.exe'
$core = Join-Path $root 'build\core\libsm64_core.dll'

if (-not (Test-Path $bash)) {
    throw "MSYS2 nao encontrado em '$Msys2Root'. Use -Msys2Root para indicar a pasta."
}
if (-not (Test-Path $scons)) {
    throw "SCons nao encontrado em '$scons'."
}

$saved = @{}
foreach ($name in 'MSYSTEM', 'SM64_ROOT', 'SM64_TARGET', 'SM64_JOBS', 'SM64_CLEAN') {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}
try {
    $env:MSYSTEM = 'MINGW64'
    $env:SM64_ROOT = $root
    $env:SM64_TARGET = $Target
    $env:SM64_JOBS = $Jobs
    $env:SM64_CLEAN = [int][bool]$Clean

    & $bash -l ($PSScriptRoot.Replace('\', '/') + '/build_gdextension.sh')
    if ($LASTEXITCODE -ne 0) {
        throw "O build falhou (codigo $LASTEXITCODE)."
    }
} finally {
    foreach ($name in $saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $saved[$name])
    }
}

if (Test-Path $core) {
    Copy-Item $core (Join-Path $root 'godot_project\bin')
} else {
    Write-Warning 'build\core\libsm64_core.dll nao existe. Rode tools\build_core.ps1 e depois este script.'
}
Write-Host "Pronto: $(Join-Path $root 'godot_project\bin')"
