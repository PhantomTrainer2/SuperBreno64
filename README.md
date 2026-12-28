# SM64 Odyssey Remake

Super Mario 64 com a física, as fases e os scripts originais ([sm64ex](https://github.com/sm64pc/sm64ex)),
desenhado no Godot 4 com a aparência do Super Mario Odyssey. Solo ou online, para até 4 jogadores.

**Não há nada da Nintendo aqui.** O jogo é construído no computador de cada jogador, a partir das
próprias cópias dos dois jogos: a ROM americana de Super Mario 64 e o RomFS de Super Mario Odyssey.

## Jogar

1. Baixe o **SuperBreno64.zip** da [última versão](https://github.com/PhantomTrainer2/SuperBreno64/releases/latest) e extraia tudo.
2. Abra `SuperBreno64.exe` e siga o assistente. O passo a passo está em [LEIA-ME.txt](tools/package/LEIA-ME.txt).
3. As próximas versões chegam pelo botão **Atualizar**, no menu.

## Personagens

Mario, Luigi, Peach e Yoshi, cada um em 4 cores. Todos têm os movimentos do Mario, e mais: o Luigi
pula alto e cai devagar, a Peach flutua e o Yoshi bate as pernas no ar. Na movimentação moderna, o
boné do Luigi e a Tiara da Peach fazem o papel do Cappy, e a língua do Yoshi engole os inimigos,
que viram moedas.

## Saves

Cada ROM tem 4 saves, que podem ser clonados e apagados no menu. No co-op, o host escolhe um dos
seus ou começa um jogo novo que não fica guardado. O Modo Speedrun não mexe em nenhum.

## Hackroms

**Selecionar ROM**, no menu, carrega uma hackrom sua (ou um patch `.bps`/`.ips` sobre a sua ROM
original). O código da própria hackrom roda em [romcore](romcore/src), com os gráficos, a
movimentação moderna e o multiplayer deste projeto. Funcionam as feitas sobre a ROM original e as
compiladas do código-fonte (HackerSM64) que trazem a tabela de nomes, o padrão dessa ferramenta.

## Desenvolver

| Script | Para quê |
|---|---|
| `tools/sync_sm64ex.ps1` | Guarda ou restaura as alterações no sm64ex |
| `tools/build_romcore.sh` | Compila o motor das hackroms (no shell MINGW64) |
| `tools/build_gdextension.ps1` | Compila a extensão do Godot |
| `tools/convert_smo_assets.ps1` | Converte os modelos do Odyssey |
| `tools/run_godot_test.ps1`, `tools/run_mp_test.ps1` | Testes e medição de FPS |
| `tools/package_release.ps1 -Zip` | Monta e audita o pacote |
| `tools/publish_release.ps1 -Version 1.2.0 -Notes "..."` | Publica uma versão |

Projeto de fã, gratuito e sem ligação com a Nintendo.
