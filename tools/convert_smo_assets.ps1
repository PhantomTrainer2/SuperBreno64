<#
.SYNOPSIS
    Gera godot_project\assets\smo\*.glb a partir do RomFS local do Super Mario Odyssey.
.DESCRIPTION
    1. Extrai os .szs necessarios para build\smo_extracted
    2. Monta e converte os modelos no Blender (precisa do addon io_scene_bfres)
    3. Gera as texturas de detalhe do terreno e da agua (so na conversao completa)
    4. Importa os modelos no projeto do Godot, com as texturas comprimidas na VRAM
    Os arquivos gerados nao sao versionados.
.EXAMPLE
    .\tools\convert_smo_assets.ps1
    .\tools\convert_smo_assets.ps1 -Models goomba,coin
#>
param(
    # Nomes de tools\smo\characters.py e models.py; vazio = todos
    [string[]]$Models = @(),
    [string]$Blender = 'C:\Program Files\Blender Foundation\Blender 4.5\blender.exe',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$python = Join-Path $root '.venv\Scripts\python.exe'
foreach ($tool in $python, $Blender, $Godot) {
    if (-not (Test-Path $tool)) { throw "Nao encontrado: $tool" }
}

function Invoke-Tool([string]$Name, [string]$Exe, [string[]]$Arguments) {
    $log = Join-Path ([IO.Path]::GetTempPath()) "smo_$Name.log"
    $quoted = $Arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }
    $process = Start-Process $Exe $quoted -PassThru -Wait -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    if ($process.ExitCode -ne 0) {
        Get-Content $log, "$log.err" -Tail 30
        throw "$Name falhou (codigo $($process.ExitCode))."
    }
    Get-Content $log | Where-Object { $_ -match '\.glb: |^\S+: \d+ arquivos' }
}

# "nome arquivo arquivo..." por linha
$archives = @{}
& $python -I (Join-Path $PSScriptRoot 'smo\list_models.py') | ForEach-Object {
    $name, $files = $_ -split ' '
    $archives[$name] = $files
}
$everything = -not $Models
if ($everything) { $Models = $archives.Keys | Sort-Object }
$unknown = $Models | Where-Object { -not $archives.ContainsKey($_) }
if ($unknown) { throw "Modelos desconhecidos: $unknown" }

$names = $Models | ForEach-Object { $archives[$_] } | Sort-Object -Unique
if ($everything) {
    # As usadas por tools\smo\detail.py
    $names = @($names) + ('Peach', 'Sea', 'Waterfall', 'Cap', 'Snow', 'Lake' | ForEach-Object { "${_}WorldHomeStageTexture" }) + 'PeachWorldCastleTexture' + 'MoonWorldCaptureParadeStageTexture' |
        Sort-Object -Unique
}
Invoke-Tool 'extracao' $python (@('-I', (Join-Path $PSScriptRoot 'smo\extract_szs.py')) + $names)
Invoke-Tool 'conversao' $Blender (@('-b', '--python-exit-code', '1', '--python', (Join-Path $PSScriptRoot 'smo\convert.py'), '--') + $Models)
if ($everything) {
    Invoke-Tool 'detalhe' $Blender @('-b', '--python-exit-code', '1', '--python', (Join-Path $PSScriptRoot 'smo\detail.py'))
}

# A primeira importacao cria os .import; a segunda usa as texturas comprimidas na VRAM
$project = Join-Path $root 'godot_project'
Invoke-Tool 'importacao' $Godot @('--headless', '--path', $project, '--import')
& $python -I (Join-Path $PSScriptRoot 'smo\compress_textures.py') (Join-Path $project 'assets\smo')
Invoke-Tool 'compressao' $Godot @('--headless', '--path', $project, '--import')
Write-Host 'Modelos prontos em godot_project\assets\smo.'
