<#
.SYNOPSIS
    Gera godot_project\assets\smo\*.glb a partir do RomFS local do Super Mario Odyssey.
.DESCRIPTION
    1. Extrai os .szs necessarios para build\smo_extracted
    2. Monta e converte os personagens no Blender (precisa do addon io_scene_bfres)
    3. Importa os modelos no projeto do Godot
    Os arquivos gerados nao sao versionados.
.EXAMPLE
    .\tools\convert_smo_assets.ps1
    .\tools\convert_smo_assets.ps1 -Characters goomba
#>
param(
    [ValidateSet('mario', 'goomba')]
    [string[]]$Characters = @('mario', 'goomba'),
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

$archives = @{
    mario  = 'Mario', 'MarioHead', 'MarioHeadTexture', 'MarioFace', 'MarioEye', 'MarioHandL', 'MarioHandR', 'MarioHandTexture',
             'PlayerAnimation', 'PlayerAnimationHead', 'PlayerAnimationFace', 'PlayerAnimationEye', 'PlayerAnimationHandL', 'PlayerAnimationHandR'
    goomba = , 'Kuribo'
}
$names = $Characters | ForEach-Object { $archives[$_] }
Invoke-Tool 'extracao' $python (@('-I', (Join-Path $PSScriptRoot 'smo\extract_szs.py')) + $names)
Invoke-Tool 'conversao' $Blender (@('-b', '--python-exit-code', '1', '--python', (Join-Path $PSScriptRoot 'smo\convert.py'), '--') + $Characters)
Invoke-Tool 'importacao' $Godot @('--headless', '--path', (Join-Path $root 'godot_project'), '--import')
Write-Host 'Modelos prontos em godot_project\assets\smo.'
