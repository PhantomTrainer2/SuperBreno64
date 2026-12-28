<#
.SYNOPSIS
    Roda o projeto no Godot 4.8 com input simulado, mede e captura a tela.
.DESCRIPTION
    garden:  8 s no Jardim do Castelo; salva tools\last_frame.png
    tour:    Jardim -> Castelo -> quadro -> Bob-omb Battlefield
    restart: recarrega o core varias vezes
    controls: teclado, controle XInput e DualSense por eventos simulados (analogicos, gatilhos,
              rotulos, vibracao, foco e hot-plug); termina na margem do fosso
    menu:    tela inicial e lobby percorridos so com o controle, e um amigo chegando ao jogo
    solo:    cor do Mario, jogo novo, sair da fase, salvar e sair, os 4 saves e modo speedrun
    showcase: confere os modelos do Odyssey e fotografa Mario parado, em movimento e com um Goomba
              (-Only garden pula Bob-omb Battlefield)
    moves:   executa os golpes do Mario e confere a animacao de cada um (-Only world: arvore e agua)
    levels:  visita 6 fases, fotografa e mede cada uma (-Only 9,24 escolhe as fases;
             -Only 9:bhvChainChomp@6 fotografa um objeto a 6 m)
    doors:   Castelo por dentro: porta, ondulacao do quadro e selecao de estrela
    actions: dano, pisao, carregar, beirada, chute na parede e voo (-Only hurt,carry,ledge,wall,fly)
    hud:     contadores, dialogo, energia, pausas, selecao de estrela e fim de fase (-Only grounds,course)
    binds:   pausa, troca de binds no teclado e no controle, e o Konami code
    caps:    bones metal e invisivel: traje, volta ao de antes e nenhuma travada
    camera:  camera moderna: giro, altura, paredes, saltos e a volta a classica
    debug:   menu Debug da pausa: todos os destinos, e quem pode abri-lo
    poses:   animacoes que dependem do lugar, objetos, cenarios e travadas, em folhas de fotos
             (-Only ceiling,cannon,death,door,slope,bowser,dorrie,mips,piranha,objects,fight,scenery,zones,bubble,shaders)
    security: ataca uma sala aberta neste PC (sem codigo, host falso, mensagens adulteradas,
              inundacao); os ERROR do log sao os ataques sendo recusados
    roms:    escolher ROM no menu, patch, save por ROM e o jogo no motor das hackroms
    hack:    passeio por uma hackrom, com fotos de todas as fases dela (-Rom)
    -Rom roda qualquer cenario com uma hackrom, ou com a propria original no motor delas.
    -Package testa o jogo exportado, ja construido, em vez do projeto.
    A partida em grupo tem o proprio teste: run_mp_test.ps1.
    Abre em tela cheia e com V-Sync desligado. Nao use o PC durante o teste.
.EXAMPLE
    .\tools\run_godot_test.ps1
    .\tools\run_godot_test.ps1 -Scenario tour
#>
param(
    [ValidateSet('garden', 'tour', 'restart', 'controls', 'showcase', 'moves', 'levels', 'doors', 'actions', 'hud', 'menu',
        'solo', 'binds', 'caps', 'camera', 'debug', 'poses', 'security', 'modern', 'roms', 'hack')]
    [string]$Scenario = 'garden',
    [string]$Godot = 'D:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe',
    [int]$TimeoutSeconds = 240,
    [string]$Only = '',
    [string]$Rom = '',
    [string]$Package = '' # Pasta com SuperBreno64.exe e game_data
)

$ErrorActionPreference = 'Stop'
# O controle de quem esta usando o PC chegaria tambem ao teste
$env:SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT = '0xffff/0xffff'

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'godot_project'
if ($Package) { $Godot = Join-Path $Package 'SuperBreno64.exe' }
if (-not (Test-Path $Godot)) {
    throw "Godot nao encontrado em '$Godot'. Use -Godot para indicar o executavel."
}
if (-not $Package -and -not (Test-Path (Join-Path $project '.godot'))) {
    # A primeira abertura registra as classes e a extensao
    & $Godot --headless --path $project --import | Out-Null
}

$log = Join-Path ([IO.Path]::GetTempPath()) "sm64_godot_$Scenario.log"
$where = if ($Package) { "" } else { "--path `"$project`" " }
$arguments = "$where--log-file `"$log`" -- --test --scenario=$Scenario --only=$Only" + $(if ($Rom) { " `"--rom=$Rom`"" })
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
