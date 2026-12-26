<#
.SYNOPSIS
    Monta dist\SuperBreno64: o jogo exportado e o que o assistente usa na primeira execucao.
.DESCRIPTION
    Nao leva nada da Nintendo; tools\audit_package.py confere no fim.
    Compile antes a extensao: .\tools\build_gdextension.ps1 -Release
.EXAMPLE
    .\tools\package_release.ps1 -Zip
#>
param(
    # Cria tambem dist\SuperBreno64.zip
    [switch]$Zip,
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [string]$BfresAddon = (Join-Path $env:APPDATA 'Blender Foundation\Blender\4.5\extensions\user_default\io_scene_bfres'),
    [string]$BlenderLicense = 'C:\Program Files\Blender Foundation\Blender 4.5\license\spdx\GPL-3.0-or-later.txt'
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'godot_project'
$dist = Join-Path $root 'dist\SuperBreno64'
$setup = Join-Path $dist 'setup'
$staging = Join-Path $root 'build\package'
$tar = "$env:SystemRoot\System32\tar.exe"

foreach ($file in $Godot, $BfresAddon, $BlenderLicense, (Join-Path $project 'bin\sm64_runtime.windows.template_release.x86_64.dll')) {
    if (-not (Test-Path $file)) { throw "Nao encontrado: $file" }
}
if (Test-Path (Join-Path $dist 'game_data')) {
    throw "Ha um jogo construido em $dist\game_data, com arquivos da Nintendo. Apague ou mova essa pasta antes."
}
foreach ($folder in $dist, $staging) {
    if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
    New-Item -ItemType Directory $folder | Out-Null
}
New-Item -ItemType Directory $setup | Out-Null

function Invoke-Checked([string]$Name, [scriptblock]$Command) {
    $ErrorActionPreference = 'Continue'
    $output = & $Command 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { $output | Select-Object -Last 30; throw "$Name falhou (codigo $LASTEXITCODE)." }
}

# O jogo
Invoke-Checked 'A exportacao' { & $Godot --headless --path $project --export-release Windows (Join-Path $dist 'SuperBreno64.exe') 2>&1 | ForEach-Object { "$_" } }
foreach ($name in 'SuperBreno64.exe', 'SuperBreno64.pck', 'sm64_runtime.windows.template_release.x86_64.dll') {
    if (-not (Test-Path (Join-Path $dist $name))) { throw "A exportacao nao gerou $name." }
}

# O codigo do sm64ex, como no repositorio dele, com as nossas alteracoes: nada extraido da ROM
$source = Join-Path $staging 'sm64ex'
New-Item -ItemType Directory $source | Out-Null
$vendor = Join-Path $root 'vendor\sm64ex'
$commit = (Select-String -Path (Join-Path $PSScriptRoot 'patches\VERSIONS.txt') -Pattern '^sm64ex (\S+)').Matches[0].Groups[1].Value
Invoke-Checked 'O git archive' { git -C $vendor -c core.autocrlf=false archive -o "$staging\source.tar" $commit }
Invoke-Checked 'A extracao' { & $tar -xf "$staging\source.tar" -C $source }
foreach ($unused in 'tools\ido5.3_compiler', 'doxygen', 'lib\discord') {
    Remove-Item (Join-Path $source $unused) -Recurse -Force
}
# Fora de um repositorio, senao o git ignora a pasta por estar dentro deste
Invoke-Checked 'A alteracao do codigo' {
    $env:GIT_CEILING_DIRECTORIES = $staging
    Push-Location $source
    try { git -c core.autocrlf=false apply --ignore-whitespace (Join-Path $PSScriptRoot 'patches\sm64ex_headless.patch') } finally { Pop-Location }
}
Copy-Item (Join-Path $PSScriptRoot 'patches\headless') (Join-Path $source 'src\pc\headless') -Recurse
New-Item -ItemType Directory (Join-Path $staging 'include') | Out-Null
Copy-Item (Join-Path $root 'gdextension\include\sm64_bridge.h') (Join-Path $staging 'include')
Invoke-Checked 'O sm64ex.zip' { & $tar -a -cf (Join-Path $setup 'sm64ex.zip') -C $staging sm64ex include }

# O leitor de BFRES (GPL 3), so com o que o Windows usa
$addon = Join-Path $staging 'io_scene_bfres'
Copy-Item $BfresAddon $addon -Recurse
Get-ChildItem $addon -Recurse -Directory -Filter '__pycache__' | Remove-Item -Recurse -Force
Copy-Item $BlenderLicense (Join-Path $addon 'LICENSE')
$manifest = [IO.File]::ReadAllText((Join-Path $addon 'blender_manifest.toml')) -replace '(?s)\r?\n# BEGIN GENERATED CONTENT.*$', ''
$manifest = $manifest -replace '(?m)^platforms = .*$', 'platforms = ["windows-x64"]' -replace '(?m)^\s*"\./wheels/.*(macosx|manylinux).*\r?\n', ''
[IO.File]::WriteAllText((Join-Path $addon 'blender_manifest.toml'), $manifest)
Invoke-Checked 'O io_scene_bfres.zip' { & $tar -a -cf (Join-Path $setup 'io_scene_bfres.zip') -C $addon (Get-ChildItem $addon -Name) } # Com "./" o Blender nao instala

# O assistente e a conversao
Copy-Item (Join-Path $PSScriptRoot 'setup\*') $setup
foreach ($script in Get-ChildItem $setup -Filter '*.sh') { # O bash nao aceita CRLF
    [IO.File]::WriteAllText($script.FullName, [IO.File]::ReadAllText($script.FullName).Replace("`r`n", "`n"))
}
New-Item -ItemType Directory (Join-Path $setup 'smo') | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'smo\*.py') (Join-Path $setup 'smo') -Exclude 'compress_textures.py'
Copy-Item (Join-Path $PSScriptRoot 'package\*') $dist
Remove-Item $staging -Recurse -Force

& (Join-Path $root '.venv\Scripts\python.exe') -I (Join-Path $PSScriptRoot 'audit_package.py') $dist --rom (Join-Path $vendor 'baserom.us.z64')
if ($LASTEXITCODE -ne 0) { throw 'A auditoria encontrou arquivos que nao podem ser distribuidos.' }
if ($Zip) {
    $archive = "$dist.zip"
    if (Test-Path $archive) { Remove-Item $archive }
    Invoke-Checked 'O .zip' { & $tar -a -cf $archive -C (Split-Path $dist) 'SuperBreno64' }
    Write-Host ("{0}: {1:n1} MB" -f $archive, ((Get-Item $archive).Length / 1e6))
}
Write-Host "Pacote pronto: $dist"
