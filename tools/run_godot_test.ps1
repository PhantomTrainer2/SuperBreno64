<#
.SYNOPSIS
    Roda o projeto no Godot 4.8 com input simulado, mede e captura a tela.
.DESCRIPTION
    garden:  8 s no Jardim do Castelo; salva tools\last_frame.png
    tour:    Jardim -> Castelo -> quadro -> Bob-omb Battlefield
    restart: recarrega o core varias vezes
    controls: teclado e botao do controle por eventos reais; termina na margem do fosso
    showcase: confere os modelos do Odyssey e fotografa Mario parado, em movimento e com um Goomba
              (-Only garden pula Bob-omb Battlefield)
    moves:   executa os golpes do Mario e confere a animacao de cada um (-Only world: arvore e agua)
    levels:  visita 6 fases, fotografa e mede cada uma (-Only 9,24 escolhe as fases;
             -Only 9:bhvChainChomp@6 fotografa um objeto a 6 m)
    doors:   Castelo por dentro: porta, ondulacao do quadro e selecao de estrela
    actions: dano, pisao, carregar, beirada, chute na parede e voo (-Only hurt,carry,ledge,wall,fly)
    hud:     contadores, dialogo, energia, pausas, selecao de estrela e fim de fase (-Only grounds,course)
    Abre em tela cheia e com V-Sync desligado. Nao use o PC durante o teste.
.EXAMPLE
    .\tools\run_godot_test.ps1
    .\tools\run_godot_test.ps1 -Scenario tour
#>
param(
    [ValidateSet('garden', 'tour', 'restart', 'controls', 'showcase', 'moves', 'levels', 'doors', 'actions', 'hud')]
    [string]$Scenario = 'garden',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [int]$TimeoutSeconds = 240,
    [string]$Only = ''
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
$arguments = "--path `"$project`" --log-file `"$log`" -- --test --scenario=$Scenario --only=$Only"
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
