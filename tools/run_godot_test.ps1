<#
.SYNOPSIS
    Roda o projeto no Godot 4.8 com input simulado, mede e captura a tela.
.DESCRIPTION
    garden:  8 s no Jardim do Castelo; salva tools\last_frame.png
    tour:    Jardim -> Castelo -> quadro -> Bob-omb Battlefield
    restart: recarrega o core varias vezes
    controls: teclado e botao do controle por eventos reais; termina na margem do fosso
    Abre em tela cheia e com V-Sync desligado. Nao use o PC durante o teste.
.EXAMPLE
    .\tools\run_godot_test.ps1
    .\tools\run_godot_test.ps1 -Scenario tour
#>
param(
    [ValidateSet('garden', 'tour', 'restart', 'controls')]
    [string]$Scenario = 'garden',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [int]$TimeoutSeconds = 240
)

$ErrorActionPreference = 'Stop'

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'godot_project'
if (-not (Test-Path $Godot)) {
    throw "Godot nao encontrado em '$Godot'. Use -Godot para indicar o executavel."
}
if (-not (Test-Path (Join-Path $project '.godot'))) {
    # A primeira abertura registra as classes e a extensao
    & $Godot --headless --path $project --import | Out-Null
}

$log = Join-Path ([IO.Path]::GetTempPath()) "sm64_godot_$Scenario.log"
$arguments = "--path `"$project`" --log-file `"$log`" -- --test --scenario=$Scenario"
$process = Start-Process $Godot $arguments -PassThru
$null = $process.Handle # Sem isto o ExitCode vem vazio
if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
    $process.Kill()
    Get-Content $log -Encoding UTF8
    throw "O teste passou de $TimeoutSeconds s."
}
Get-Content $log -Encoding UTF8
if ($process.ExitCode -ne 0) {
    throw "Teste '$Scenario' falhou (codigo $($process.ExitCode))."
}
