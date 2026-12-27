\# SM64 Odyssey Remake (1:1 Simulation + Modern PBR Renderer)



\## Objetivo

Criar um remake 1:1 de Super Mario 64 onde 100% da física, colisões, câmeras, objetos, estrelas e scripts de fase rodam nativamente no core descompilado do `sm64ex` (compilado em C como DLL headless), enquanto o Godot 4 (Forward+ / Vulkan) atua exclusivamente como camada de apresentação (modelos, animações, shaders PBR e iluminação inspirados em Super Mario Odyssey).



\## Regras Arquiteturais Rígidas

1\. \*\*NUNCA reescreva física ou lógica de gameplay em GDScript/C++.\*\* O `sm64ex` é a única fonte de verdade para estado do jogo (`gMarioState`, `gObjectPool`, `gCurrentArea`, `gCamera`, colisões e áudio). **Nas hackroms (decidido em 2026-12-27), a única fonte de verdade é o código da própria ROM**, rodado pelo `romcore/`; a ROM original continua no `sm64ex`. A movimentação e a câmera modernas podem ser ligadas às funções da ROM, sem substituir a física clássica do hack.

2\. \*\*Desacoplamento total:\*\* o `sm64ex` deve ser compilado como uma biblioteca compartilhada (`libsm64\_core.dll`) com uma API C estável (`extern "C"`), sem janela SDL/OpenGL própria.

3\. \*\*Sem hardcode de assets proprietários no repositório:\*\* scripts devem consumir arquivos locais de `vendor/sm64ex/baserom.us.z64` e `raw\_assets/smo\_romfs/ObjectData/`.

4\. \*\*Toolchain Windows:\*\* use MSYS2 MinGW64 (`gcc`/`g++`, `make`) para `sm64ex` e SCons com `platform=windows use\_mingw=yes` para `godot-cpp` e `gdextension`.

5\. \*\*Execução incremental:\*\* trabalhe estritamente um marco (Milestone) por vez. Só avance após o build compilar sem erros e passar no teste de verificação definido para o marco.



\## Mapa de Diretórios

\- `vendor/sm64ex/`: código-fonte do SM64 e `baserom.us.z64`.

\- `vendor/godot-cpp/`: bindings C++ do Godot 4.

\- `raw\_assets/smo\_romfs/`: RomFS extraído do Super Mario Odyssey.

\- `gdextension/`: código C++ que expõe o core do SM64 como nó `SM64Runtime` no Godot.

\- `tools/`: scripts Python / Blender CLI para extração e conversão de modelos/animações para `.glb`.

\- `godot\_project/`: projeto Godot 4 (Forward+).



\## Escala e Coordenadas

\- SM64 usa Y-up com aproximadamente 100 unidades = 1 metro (Mario tem \~160 unidades de altura).

\- Converter posições do SM64 para o Godot multiplicando por `0.01` e convertendo ângulos `s16` (`0..65535`) para radianos (`angle \* (2 \* PI / 65536.0)`), validando sinal de rotação Y/Z na cena de teste.



\## Marcos do Projeto

\- \*\*Milestone 1 (Core Headless):\*\* compilar `sm64ex` padrão para validar ambiente, depois criar target de build `libsm64\_core.dll` com API C (`sm64\_core\_init`, `sm64\_core\_step`, `sm64\_core\_set\_input`, leitura de `MarioSnapshot`, lista de objetos ativos e extração da malha estática do nível atual).

\- \*\*Milestone 2 (Ponte Godot 4):\*\* compilar GDExtension `SM64Runtime`, renderizar a geometria estática do Castelo/Bob-omb Battlefield com colisão 1:1 jogável (usando um boneco placeholder sincronizado com `MarioSnapshot` e câmera do SM64) + áudio original do SM64.

\- \*\*Milestone 3 (Pipeline Odyssey - Vertical Slice):\*\* converter `Mario` (modelo + texturas PBR + \~20 animações principais) e 1 inimigo (`Kuribo`/Goomba) para `.glb`, mapear `marioState->action` para `AnimationTree` no Godot e configurar iluminação/ambiente estilo Odyssey no Jardim do Castelo.

\- \*\*Milestone 4 (Expansão):\*\* tabela completa de animações do Mario, mapeamento em lote de objetos de `gObjectPool` para modelos do Odyssey e upgrade PBR das demais fases.




## Regras de Gráficos e Performance

**Alvo:** no mínimo 60 FPS estáveis em 1080p na máquina de desenvolvimento (RTX 2060 6 GB, i7 de 8 núcleos). "Estável" se mede pelo 1% low, não pela média. Em placas mais fortes (ex.: RTX 4060 8 GB), 1080p/1440p a 120+ FPS.

- **Malha da fase:** zero reconstrução da `ArrayMesh` estática por frame. Reconstruir apenas quando outra área for carregada (`levelNum`, `areaIndex` ou `generation` mudar).
- **Batching:** malha da fase agrupada por material (uma surface por material). Objetos repetidos sempre por `MultiMeshInstance3D` / pooling, nunca um nó por objeto.
- **Tempo:** simulação fixa em 30 Hz. Mario, câmera e objetos ativos são interpolados no `_process` entre os dois últimos ticks (60-120+ FPS). O input é lido por tick.
- **Iluminação padrão:** tonemapping **AgX**, `DirectionalLight3D` com sombras PSSM (2048 px, 4 splits), `SSAO` médio e `Glow` sutil.
- **Desligados por padrão:** `SDFGI`, `SSIL`, `SSR` e `Volumetric Fog`.
- **Medição:** toda mudança visual relevante passa por `tools/run_godot_test.ps1`, que mede com V-Sync desligado e falha se o 1% low ficar abaixo de 60 FPS.
