#ifndef SM64_BRIDGE_H
#define SM64_BRIDGE_H

/*
 * API C estavel do core headless do SM64 (libsm64_core.dll).
 *
 * Convencoes:
 *  - Posicoes em unidades do SM64 (Y-up, ~100 unidades = 1 metro).
 *  - Angulos em s16 do SM64 (0x10000 = 360 graus).
 *  - Todas as funcoes devem ser chamadas pela mesma thread.
 *  - O core guarda estado global: so ha uma instancia por DLL carregada, e
 *    sm64_bridge_init() so pode ser chamada uma vez. Para reiniciar do zero,
 *    chame sm64_bridge_shutdown() e recarregue a DLL.
 */

#include <stdint.h>

#if defined(_WIN32) && defined(SM64_BRIDGE_BUILD)
# define SM64_BRIDGE_API __declspec(dllexport)
#elif defined(_WIN32) && defined(SM64_BRIDGE_IMPORT)
# define SM64_BRIDGE_API __declspec(dllimport)
#else
# define SM64_BRIDGE_API
#endif

#define SM64_BRIDGE_API_VERSION 14

#ifdef __cplusplus
extern "C" {
#endif

/* ---- Codigos de retorno ------------------------------------------------ */

enum {
    SM64_BRIDGE_OK                  = 0,
    SM64_BRIDGE_ERR_NOT_INITIALIZED = -1,
    SM64_BRIDGE_ERR_ALREADY_USED    = -2, /* init repetido: recarregue a DLL */
    SM64_BRIDGE_ERR_INVALID_ARG     = -3,
    SM64_BRIDGE_ERR_FATAL           = -4, /* erro fatal do jogo; ver sm64_bridge_get_last_error() */
    SM64_BRIDGE_ERR_EXIT_REQUESTED  = -5, /* o jogador salvou e saiu, ou zerou o jogo */
    SM64_BRIDGE_ERR_NOT_AVAILABLE   = -6  /* dado ainda nao existe (ex.: Mario na tela de titulo) */
};

/* ---- Configuracao e ciclo de vida -------------------------------------- */

typedef struct SM64BridgeConfig {
    /* != 0: boot direto no Jardim do Castelo, sem a cutscene de introducao.
     * 0: boot original (logo, titulo, selecao de arquivo). */
    int32_t skip_intro;
    /* Pasta do save, criada se nao existir. NULL ou "": "sm64_core_save" na
     * pasta atual. Passada a fopen(), portanto na codepage ANSI do Windows. */
    const char *save_dir;
    /* Proporcao usada pelo grafo de cena no culling lateral de objetos.
     * <= 0: 16/9. */
    float aspect_ratio;
} SM64BridgeConfig;

SM64_BRIDGE_API int32_t sm64_bridge_get_api_version(void);

/* cfg pode ser NULL (boot original e demais valores padrao). */
SM64_BRIDGE_API int32_t sm64_bridge_init(const SM64BridgeConfig *cfg);
SM64_BRIDGE_API void sm64_bridge_shutdown(void);

/* Avanca exatamente 1 tick de 30 Hz. Depois de ERR_FATAL ou ERR_EXIT_REQUESTED
 * a simulacao para e toda chamada seguinte devolve o mesmo codigo. */
SM64_BRIDGE_API int32_t sm64_bridge_step_frame(void);

/* Ultima mensagem de erro, ou "" se nao houve. Nunca devolve NULL. */
SM64_BRIDGE_API const char *sm64_bridge_get_last_error(void);

/* ---- Input ------------------------------------------------------------- */

enum {
    SM64_BUTTON_A       = 0x8000,
    SM64_BUTTON_B       = 0x4000,
    SM64_BUTTON_Z       = 0x2000,
    SM64_BUTTON_START   = 0x1000,
    SM64_BUTTON_D_UP    = 0x0800,
    SM64_BUTTON_D_DOWN  = 0x0400,
    SM64_BUTTON_D_LEFT  = 0x0200,
    SM64_BUTTON_D_RIGHT = 0x0100,
    SM64_BUTTON_L       = 0x0020,
    SM64_BUTTON_R       = 0x0010,
    SM64_BUTTON_C_UP    = 0x0008,
    SM64_BUTTON_C_DOWN  = 0x0004,
    SM64_BUTTON_C_LEFT  = 0x0002,
    SM64_BUTTON_C_RIGHT = 0x0001
};

/* Botoes que o N64 nao tem */
enum {
    SM64_EXTRA_THROW_UP   = 1 << 0, /* movimento moderno: joga o Cappy para cima */
    SM64_EXTRA_THROW_DOWN = 1 << 1, /* e rente ao chao */
    SM64_EXTRA_PUNCH      = 1 << 2  /* o soco do SM64, tambem no movimento moderno */
};

typedef struct SM64Input {
    /* Valores crus do analogico do N64, limitados a [-80, 80]. O jogo aplica a
     * propria zona morta (8). +X = direita, +Y = para frente. */
    int8_t stick_x;
    int8_t stick_y;
    uint16_t buttons; /* SM64_BUTTON_* */
    uint16_t extra;   /* SM64_EXTRA_* */
} SM64Input;

/* O input vale para todos os passos seguintes, ate ser trocado. */
SM64_BRIDGE_API int32_t sm64_bridge_set_input(const SM64Input *input);

/* ---- Mario ------------------------------------------------------------- */

typedef struct SM64MarioSnapshot {
    float pos[3];
    float vel[3];
    float forward_vel;
    int16_t face_angle[3];  /* pitch, yaw, roll */
    int16_t health;         /* 0x880 = cheio; o byte alto e o numero de fatias */
    uint32_t action;        /* ACT_* */
    uint32_t prev_action;
    uint32_t action_arg;
    uint16_t action_state;
    uint16_t action_timer;
    uint32_t flags;         /* MARIO_* (bone, metal, invisivel...) */
    int16_t anim_id;
    int16_t anim_frame;
    int16_t coins;
    int16_t stars;
    int16_t lives;
    int16_t invinc_timer;
    float gfx_pos[3];       /* posicao e angulo do modelo; use estes para desenhar */
    int16_t gfx_angle[3];
    int16_t has_floor;      /* 0 = nenhum piso abaixo do modelo */
    float floor_height;     /* piso sob gfx_pos, onde o jogo projeta a sombra */
    float floor_normal[3];
    float up[3];            /* para onde aponta a cabeca do modelo: (0, 1, 0), ou a normal
                             * da ladeira quando o jogo o deita nela */
    int32_t visible;        /* 0 = o jogo o tirou de cena (dentro do canhao, por exemplo) */
    int32_t ability;        /* SM64_ABILITY_* em uso neste tick */
} SM64MarioSnapshot;

/* ERR_NOT_AVAILABLE (e *out zerado) quando nao ha Mario na cena. */
SM64_BRIDGE_API int32_t sm64_bridge_get_mario_state(SM64MarioSnapshot *out);

/* ---- Movimento --------------------------------------------------------- */

enum {
    SM64_MOVEMENT_CLASSIC = 0, /* o do SM64, sem nenhuma mudanca */
    SM64_MOVEMENT_MODERN  = 1  /* no estilo do Odyssey: Cappy, rolamento, pulos novos e capturas */
};

/* Vale ate ser trocado. O padrao e o classico. */
SM64_BRIDGE_API int32_t sm64_bridge_set_movement(int32_t mode);

/* ---- Personagens ------------------------------------------------------- */

/* Todos fazem tudo o que o Mario faz, nos dois movimentos. No moderno, Luigi e Peach jogam o
 * proprio chapeu; o Yoshi, em vez disso, estica a lingua e engole os inimigos, que viram
 * moedas. SM64CapSnapshot mostra entao a ponta dela, FLYING ou RETURNING. */
enum {
    SM64_CHARACTER_MARIO = 0,
    SM64_CHARACTER_LUIGI = 1, /* pula mais alto e cai devagar */
    SM64_CHARACTER_PEACH = 2, /* flutua enquanto o A estiver apertado */
    SM64_CHARACTER_YOSHI = 3  /* bate as pernas e sobe um pouco mais */
};

enum { SM64_ABILITY_NONE = 0, SM64_ABILITY_FLOAT = 1, SM64_ABILITY_FLUTTER = 2 };

/* Vale ate ser trocado. O padrao e o Mario. */
SM64_BRIDGE_API int32_t sm64_bridge_set_character(int32_t character);

/* Quem tem a propria voz: com 1, o core nao toca as falas do Mario, e take_voice diz quais
 * seriam. As da Peach nas cenas do jogo continuam. O padrao e 0. */
SM64_BRIDGE_API int32_t sm64_bridge_set_own_voice(int32_t own);
/* A proxima fala desde a ultima chamada, ou 0: um SOUND_MARIO_* de audio_defines.h, com todos
 * os bits, ou um destes, no mesmo formato e so do Yoshi. */
#define SM64_VOICE_TONGUE  0x24F08081u
#define SM64_VOICE_SWALLOW 0x24F18081u
#define SM64_VOICE_FLUTTER 0x24F28081u
SM64_BRIDGE_API uint32_t sm64_bridge_take_voice(void);

/* Acoes que o SM64 nao tem, em SM64MarioSnapshot.action */
#define SM64_ACT_CAP_THROW         0x0000044C
#define SM64_ACT_ROLLING           0x0080844D
#define SM64_ACT_GROUND_SPIN       0x0000044E
#define SM64_ACT_CAP_REEL          0x0000144F /* puxado pelo Cappy ate o que ele pegou */
#define SM64_ACT_CAPTURED          0x0000045B
#define SM64_ACT_CAP_THROW_AIR     0x01000890
#define SM64_ACT_CAP_BOUNCE        0x01000891 /* o pulo em cima do Cappy */
#define SM64_ACT_GROUND_POUND_JUMP 0x01000892
#define SM64_ACT_SPIN_JUMP         0x01000893
#define SM64_ACT_WALL_SLIDE        0x00000895
#define SM64_ACT_ROLL_AIR          0x01808896
#define SM64_ACT_CAPTURED_AIR      0x000008B9

enum {
    SM64_CAP_WORN      = 0, /* na cabeca do Mario */
    SM64_CAP_FLYING    = 1,
    SM64_CAP_WAITING   = 2, /* girando parado no ar */
    SM64_CAP_RETURNING = 3,
    SM64_CAP_ON_ENEMY  = 4  /* na cabeca do inimigo capturado */
};

enum { SM64_THROW_FORWARD = 0, SM64_THROW_UP = 1, SM64_THROW_DOWN = 2, SM64_THROW_SPIN = 3 };

typedef struct SM64CapSnapshot {
    int32_t state;      /* SM64_CAP_* */
    int32_t throw_kind; /* SM64_THROW_* */
    float pos[3];
    int16_t yaw;
    int16_t reserved;
} SM64CapSnapshot;

SM64_BRIDGE_API int32_t sm64_bridge_get_cap_state(SM64CapSnapshot *out);

/* ---- Camera ------------------------------------------------------------ */

typedef struct SM64CameraSnapshot {
    float pos[3];
    float focus[3];
    float fov;          /* vertical, em graus, ja com o efeito de tremor */
    int16_t roll;
    int16_t yaw;
    uint8_t mode;       /* CAMERA_MODE_* */
    uint8_t cutscene;   /* 0 = nenhuma */
    uint16_t flags;     /* SM64CameraFlags */
} SM64CameraSnapshot;

enum SM64CameraFlags {
    SM64_CAMERA_FREE = 1 << 0,        /* a camera moderna, sob o comando do jogador */
    SM64_CAMERA_FIRST_PERSON = 1 << 1 /* o analogico vira a cabeca do Mario */
};

SM64_BRIDGE_API int32_t sm64_bridge_get_camera_state(SM64CameraSnapshot *out);

enum {
    SM64_CAMERA_CLASSIC = 0, /* a do SM64, sem nenhuma mudanca */
    SM64_CAMERA_MODERN  = 1  /* gira livre em volta do Mario; as cenas do jogo, a primeira
                              * pessoa e os canhoes continuam com a camera original */
};

typedef struct SM64CameraControl {
    int32_t mode;       /* SM64_CAMERA_* */
    int16_t yaw;        /* quanto olhar para a direita neste tick */
    int16_t pitch;      /* quanto olhar para cima neste tick */
    int32_t recenter;   /* != 0: voltar para tras do Mario */
} SM64CameraControl;

/* Vale para todos os passos seguintes, ate ser trocado. O padrao e a classica. */
SM64_BRIDGE_API int32_t sm64_bridge_set_camera(const SM64CameraControl *control);

/* De onde o programa olha a fase, quando nao e pela camera do jogo: os objetos aparecem
 * para qualquer lado, na sala em que pos estiver. So muda o que e desenhado. Chame antes
 * de cada passo; NULL volta para a camera do jogo. */
SM64_BRIDGE_API int32_t sm64_bridge_set_view(const float pos[3]);

/* ---- Objetos ----------------------------------------------------------- */

#define SM64_FAR_OBJECT_ID 240

typedef struct SM64ObjectSnapshot {
    uint32_t id;             /* slot em gObjectPool; reaproveitado quando o objeto some.
                              * De SM64_FAR_OBJECT_ID em diante, o que o jogo so vai criar
                              * quando o Mario chegar perto: serve para desenhar, e mais nada */
    uint32_t behavior_hash;  /* FNV-1a 32 do nome do behavior; estavel. 0 = desconhecido */
    float pos[3];
    int16_t rot[3];          /* pitch, yaw, roll */
    int16_t active_flags;
    float scale[3];
    int16_t anim_id;         /* -1 = sem animacao */
    int16_t anim_frame;
    int32_t model_id;        /* MODEL_*; -1 = sem modelo */
    int32_t action;
    uint32_t beh_params;
    int32_t visible;
} SM64ObjectSnapshot;

/* Devolve o total de objetos ativos (pode ser maior que max_count) ou um erro
 * negativo. Grava no maximo max_count itens; out_buf pode ser NULL. */
SM64_BRIDGE_API int32_t sm64_bridge_get_objects(SM64ObjectSnapshot *out_buf, int32_t max_count);

/* Nome do behavior (ex.: "bhvMario"), ou NULL se o hash nao existir. */
SM64_BRIDGE_API const char *sm64_bridge_get_behavior_name(uint32_t behavior_hash);

/* A aparencia de um objeto do jogo, para outro jogador ou um disfarce usarem */
typedef struct SM64Look {
    int32_t kind;           /* indice na lista fixa do core; -1 = nenhuma */
    float scale;
    float height;           /* acima dos pes de quem a usa */
    int16_t pitch;
    int16_t anim_id;        /* -1 = sem animacao */
} SM64Look;

#define SM64_MAX_PUPPETS 9
#define SM64_PUPPET_SELF 0

/* Um objeto que so aparece: ninguem o toca, e ele fica onde o programa mandar. */
typedef struct SM64Puppet {
    int32_t id;             /* SM64_PUPPET_SELF: acompanha o Mario deste jogo, que some */
    SM64Look look;
    float pos[3];
    int16_t yaw;
    int16_t reserved;
} SM64Puppet;

/* A lista inteira dos que devem aparecer; vale ate ser trocada. Aparencias cujo modelo
 * a fase nao tem sao ignoradas. */
SM64_BRIDGE_API int32_t sm64_bridge_set_puppets(const SM64Puppet *puppets, int32_t count);

/* A aparencia do objeto mais perto do Mario. ERR_NOT_AVAILABLE se nenhum da lista
 * estiver a menos de max_distance. */
SM64_BRIDGE_API int32_t sm64_bridge_find_look(float max_distance, SM64Look *out);

/* A do inimigo que o Mario controla. ERR_NOT_AVAILABLE sem captura. */
SM64_BRIDGE_API int32_t sm64_bridge_get_capture(SM64Look *out);

enum {
    SM64_WATER_NORMAL = 0,
    SM64_WATER_GAS    = 1, /* gas toxico */
    SM64_WATER_MIST   = 2, /* so visual: nevoa rasteira */
    SM64_WATER_LAVA   = 3  /* so visual: a lava dentro do vulcao; quem queima e a colisao */
};

/* Agua, gas e nevoa da area atual. A altura pode mudar durante o jogo. */
typedef struct SM64WaterBox {
    float min_x, min_z;
    float max_x, max_z;
    float height;
    int32_t id;
    int32_t kind;       /* SM64_WATER_* */
    int32_t visible;    /* a nevoa de Jolly Roger Bay some com a primeira estrela */
} SM64WaterBox;

/* Mesmo contrato de sm64_bridge_get_objects(). */
SM64_BRIDGE_API int32_t sm64_bridge_get_water_boxes(SM64WaterBox *out_buf, int32_t max_count);

/* ---- Interface --------------------------------------------------------- */

enum {
    SM64_MENU_NONE = 0,
    SM64_MENU_PAUSE_COURSE = 1,  /* selection: 1 continuar, 2 sair da fase, 3 camera */
    SM64_MENU_PAUSE_CASTLE = 2,  /* selection: indice da fase mostrada; 15 = estrelas secretas */
    SM64_MENU_COURSE_COMPLETE = 3, /* contagem de moedas; ainda sem opcoes */
    SM64_MENU_SAVE = 4,          /* selection: 1 a 4 */
    SM64_MENU_STAR_SELECT = 5    /* selection: indice da estrela, a partir de 0 */
};

/* O core nao desenha menus nem dialogos, mas o jogo continua esperando que o
 * jogador responda a eles. */
typedef struct SM64UiState {
    int32_t dialog_id;      /* -1 = nenhum dialogo aberto */
    int32_t dialog_choice;  /* 0 = sem pergunta nesta pagina; 1 ou 2 = opcao marcada */
    int32_t dialog_has_more; /* ha outra pagina */
    int32_t menu;           /* SM64_MENU_* */
    int32_t selection;
    int32_t option_count;   /* 0 = o menu so pode ser fechado */
    int32_t camera_option;  /* 1 ou 2, na linha da camera do menu de pausa */
    int32_t course;         /* 1 a 25; 0 = nenhuma (castelo) */
    int32_t act;            /* 1 a 6; 7 = 100 moedas */
    int32_t star_count;     /* estrelas visiveis na selecao de estrela */
    int32_t red_coins;
    int32_t hud_flags;      /* HUD_DISPLAY_FLAG_*; 0 = o jogo escondeu o HUD */
    int32_t health;         /* fatias, 0 a 8 */
    int32_t coins;
    int32_t stars;
    int32_t lives;
    int32_t keys;
    int32_t timer;          /* em ticks de 30 Hz; so vale com a flag 0x40 */
} SM64UiState;

SM64_BRIDGE_API int32_t sm64_bridge_get_ui_state(SM64UiState *out);

/* Marca uma opcao na pausa da fase (SM64UiState.selection e camera_option). Quem confirma
 * continua sendo o botao A. */
SM64_BRIDGE_API int32_t sm64_bridge_set_pause_option(int32_t selection, int32_t camera_option);

enum {
    SM64_TEXT_DIALOG_PAGE = 0, /* pagina atual do dialogo aberto; index ignorado */
    SM64_TEXT_COURSE = 1,      /* nome da fase 1 a 26 */
    SM64_TEXT_ACT = 2,         /* (fase - 1) * 6 + ato - 1 */
    SM64_TEXT_MENU = 3         /* SM64_MENU_TEXT_* */
};

enum {
    SM64_MENU_TEXT_CONTINUE = 0,
    SM64_MENU_TEXT_EXIT_COURSE,
    SM64_MENU_TEXT_CAMERA_ANGLE,
    SM64_MENU_TEXT_LAKITU_MARIO,
    SM64_MENU_TEXT_LAKITU_STOP,
    SM64_MENU_TEXT_SAVE_AND_CONTINUE,
    SM64_MENU_TEXT_SAVE_AND_QUIT,
    SM64_MENU_TEXT_SAVE_EXIT_GAME,
    SM64_MENU_TEXT_CONTINUE_WITHOUT_SAVING,
    SM64_MENU_TEXT_PAUSE,
    SM64_MENU_TEXT_COURSE,
    SM64_MENU_TEXT_MY_SCORE,
    SM64_MENU_TEXT_COUNT
};

/* Texto do proprio jogo, em UTF-8 e terminado em zero. Devolve o tamanho, ou
 * ERR_NOT_AVAILABLE se nao houver. */
SM64_BRIDGE_API int32_t sm64_bridge_get_text(int32_t kind, int32_t index, char *out, int32_t size);

/* Progresso salvo da fase 1 a 15: bits 0-5 = estrelas dos atos, 6 = 100 moedas. */
SM64_BRIDGE_API int32_t sm64_bridge_get_course_progress(int32_t course, int32_t *star_flags,
                                                        int32_t *coin_score);

/* ---- Partida em grupo -------------------------------------------------- */

#define SM64_PROGRESS_COURSES 25
#define SM64_PROGRESS_SCORES 15

/* O que o arquivo de save guarda e pode ser somado ao de outro jogador. */
typedef struct SM64Progress {
    uint32_t flags;         /* SAVE_FLAG_*, sem as do chapeu perdido; bits 24-30 = estrelas do castelo */
    uint8_t course_stars[SM64_PROGRESS_COURSES]; /* bits 0-6 = estrelas; bit 7 = canhao da fase anterior */
    uint8_t coin_scores[SM64_PROGRESS_SCORES];
} SM64Progress;

SM64_BRIDGE_API int32_t sm64_bridge_get_progress(SM64Progress *out);

/* Soma ao save atual o que faltar nele: nada e perdido, e repetir a chamada nao
 * muda nada. Atualiza o contador do Mario e grava o save. Devolve 1 se havia
 * novidade, 0 se nao, ou um erro. */
SM64_BRIDGE_API int32_t sm64_bridge_merge_progress(const SM64Progress *in);

/* Onde o jogador esta e por onde entrou, para outro poder chegar la. */
typedef struct SM64Location {
    int32_t level_num;
    int32_t area_index;
    int32_t act;            /* 1 a 6; 0 = fase sem atos */
    int32_t entry_area;     /* entrada que o jogo usou por ultimo */
    int32_t entry_node;
    int32_t side;           /* 0 a 7: de que lado de pos chegar, se couber */
} SM64Location;

SM64_BRIDGE_API int32_t sm64_bridge_get_location(SM64Location *out);

/* Vai para o lugar onde outro jogador esta, sem passar pela selecao de estrela, e
 * solta o Mario no chao ao lado de pos. Mesmas condicoes de sm64_bridge_warp(). */
SM64_BRIDGE_API int32_t sm64_bridge_join(const SM64Location *location, const float pos[3]);

/* Da um passo para um dos lados (0 a 7), se couber: quem comeca junto nasce no mesmo ponto. */
SM64_BRIDGE_API int32_t sm64_bridge_step_aside(int32_t side);

/* ---- Partidas entre jogadores ------------------------------------------ */

#define SM64_MAX_RIVALS 8

/* Entrada das fases com estrelas, a mesma dos quadros */
#define SM64_ENTRY_AREA 1
#define SM64_ENTRY_NODE 0x0A
/* As do castelo e do jardim, que nao sao fases: as portas entre os dois */
#define SM64_ENTRY_NODE_CASTLE 0x01
#define SM64_ENTRY_NODE_GROUNDS 0x00

/* Valores especiais de SM64Rules.star */
#define SM64_STAR_ANY (-1)
#define SM64_STAR_NONE (-2)

/* Dano que mata sempre, mesmo com o Mario protegido */
#define SM64_FATAL_DAMAGE 8

enum SM64RuleFlags {
    SM64_RULE_FIGHT = 1 << 0,    /* os ataques acertam os outros jogadores */
    SM64_RULE_TOUCH = 1 << 1,    /* encostar em outro jogador e um golpe fatal */
    SM64_RULE_SAFE = 1 << 2,     /* nada machuca o Mario */
    SM64_RULE_SPECTATE = 1 << 3, /* o Mario sai de cena */
    SM64_RULE_SKIP_SAVE = 1 << 4, /* depois de uma estrela, continua sem salvar e sem perguntar */
    SM64_RULE_HUNT = 1 << 5,     /* o golpe em outro jogador e fatal; em um objeto, custa
                                  * uma fatia de energia a quem bateu, que nada devolve */
    SM64_RULE_CAP_BOUNCE = 1 << 6, /* o Cappy acerta os outros jogadores, que pulam */
    SM64_RULE_NO_COINS = 1 << 7, /* a fase fica sem moedas */
    SM64_RULE_CLOSED = 1 << 8    /* nada leva a outra fase: portas trancadas, quadros inativos */
};

typedef struct SM64Rules {
    int32_t level_num;      /* fase de que ninguem sai: estrela, morte e pausa voltam ao
                             * comeco dela, com o ato abaixo; 0 = jogo normal */
    int32_t act;            /* 1 a 6 */
    int32_t star;           /* a unica estrela que aparece na fase, de 0 a 6 (6 = 100 moedas) */
    uint32_t flags;         /* SM64RuleFlags */
} SM64Rules;

typedef struct SM64Rival {
    int32_t id;
    float pos[3];
} SM64Rival;

typedef struct SM64Hit {
    int32_t id;             /* quem foi atingido */
    int32_t damage;         /* fatias de energia */
} SM64Hit;

SM64_BRIDGE_API int32_t sm64_bridge_set_rules(const SM64Rules *rules);

/* Os outros jogadores que estao na mesma area. Chame antes de cada tick. */
SM64_BRIDGE_API int32_t sm64_bridge_set_rivals(const SM64Rival *rivals, int32_t count);

/* Golpes que o Mario deste jogo acertou desde a ultima chamada. Devolve quantos. */
SM64_BRIDGE_API int32_t sm64_bridge_take_hits(SM64Hit *out_buf, int32_t max_count);

/* Um golpe de outro jogador, vindo de from. Dano, empurrao e protecao depois do golpe
 * sao os do jogo. Devolve 1 se machucou, 0 se o Mario estava protegido. */
SM64_BRIDGE_API int32_t sm64_bridge_receive_hit(const float from[3], int32_t damage);

/* Os jogadores que o Cappy acertou desde a ultima chamada, com SM64_RULE_CAP_BOUNCE. */
SM64_BRIDGE_API int32_t sm64_bridge_take_cap_hits(int32_t *out_ids, int32_t max_count);

/* O Cappy de outro jogador acertou este: um pulo, sem dano. Devolve 1 se pulou. */
SM64_BRIDGE_API int32_t sm64_bridge_receive_cap(void);

/* ---- Trapacas do menu Debug --------------------------------------------- */

enum { SM64_CAP_WING = 1, SM64_CAP_METAL = 2, SM64_CAP_VANISH = 3 };

/* Coloca um dos chapeus no Mario, como o que sai de um bloco, assim que ele puder. */
SM64_BRIDGE_API int32_t sm64_bridge_give_cap(int32_t cap);

/* Segurar A no ar faz o Mario subir. */
SM64_BRIDGE_API int32_t sm64_bridge_set_moon_jump(int32_t enabled);

/* ---- Testes ------------------------------------------------------------ */

/* Vai para uma fase pelo mesmo mecanismo dos warps do jogo. So tem efeito
 * durante o jogo normal, sem menus nem transicoes. */
SM64_BRIDGE_API int32_t sm64_bridge_warp(int32_t level_num, int32_t area_index, int32_t node);

/* Solta o Mario neste ponto da area atual, no proximo tick. Ignorado se nao
 * houver chao embaixo. */
SM64_BRIDGE_API int32_t sm64_bridge_place_mario(const float pos[3]);

/* ---- Malha da fase ----------------------------------------------------- */

/* Triangulo de colisao: exatamente a superficie estatica que a fisica usa.
 * Plataformas moveis sao objetos e nao aparecem aqui. */
typedef struct SM64CollisionTriangle {
    float pos[3][3];
    float normal[3];
    int16_t surface_type;   /* SURFACE_* */
    int16_t force;
    int8_t flags;
    int8_t room;
    int16_t reserved;
} SM64CollisionTriangle;

enum {
    SM64_MATERIAL_TEXTURED      = 1 << 0,
    SM64_MATERIAL_LIT           = 1 << 1, /* iluminado; senao, a cor do vertice ja e a final */
    SM64_MATERIAL_CULL_BACK     = 1 << 2,
    SM64_MATERIAL_FOG           = 1 << 3,
    SM64_MATERIAL_TEXTURE_GEN   = 1 << 4, /* environment map: os UVs vem zerados */
    SM64_MATERIAL_TEXTURE_ALPHA = 1 << 5  /* o alfa vem da textura */
};

typedef struct SM64MeshMaterial {
    uint64_t id;            /* hash do conteudo do material; estavel entre execucoes */
    uint64_t texture_id;    /* hash dos bytes da textura; 0 = sem textura */
    const void *texture_data;  /* texels crus do N64 (big-endian), validos ate descarregar a DLL */
    uint32_t texture_size_bytes;
    uint16_t texture_width;
    uint16_t texture_height;
    uint8_t texture_format; /* G_IM_FMT_*: 0 RGBA, 1 YUV, 2 CI, 3 IA, 4 I */
    uint8_t texture_siz;    /* G_IM_SIZ_*: 0 4b, 1 8b, 2 16b, 3 32b */
    uint8_t wrap_s;         /* bit 0 = mirror, bit 1 = clamp; 0 = repeat */
    uint8_t wrap_t;
    uint32_t flags;         /* SM64_MATERIAL_* */
    uint32_t combine[2];    /* G_SETCOMBINE cru */
    uint8_t layer;          /* LAYER_*: 0-3 opaco, 4 alpha test, 5-7 translucido */
    uint8_t painting;       /* 0 = nao e um quadro */
    uint8_t reserved[2];
    uint8_t ambient[4];     /* so vale com SM64_MATERIAL_LIT */
    uint8_t env_color[4];
    float scroll;           /* quanto uv[0] anda por tick */
} SM64MeshMaterial;

typedef struct SM64MeshVertex {
    float pos[3];
    float normal[3];    /* sempre unitaria; sem LIT, e a normal da face */
    float uv[2];        /* normalizado; (0,0) = canto superior esquerdo */
    uint8_t color[4];   /* RGBA; com LIT, o RGB e a cor da luz difusa */
} SM64MeshVertex;

typedef struct SM64VisualTriangle {
    SM64MeshVertex v[3];
    int32_t material;   /* indice em SM64LevelMesh.materials */
    int32_t room;       /* 0 = sempre visivel; N = so na sala N; a partir de SM64_FIRST_PART,
                         * so quando SM64LevelInfo.visible_parts tem o bit dessa parte */
} SM64VisualTriangle;

/* Pedacos do cenario que algumas hackroms mostram e escondem conforme o lugar do Mario */
#define SM64_FIRST_PART 1000
#define SM64_MAX_PARTS 64

typedef struct SM64LevelMesh {
    int32_t level_num;      /* LEVEL_* */
    int32_t area_index;
    uint32_t generation;    /* muda sempre que outra area e carregada */
    int32_t collision_count;
    int32_t visual_count;
    int32_t material_count;
    const SM64CollisionTriangle *collision;
    const SM64VisualTriangle *visual;
    const SM64MeshMaterial *materials;
} SM64LevelMesh;

enum {
    SM64_BACKGROUND_NONE   = 0, /* normalmente um interior */
    SM64_BACKGROUND_COLOR  = 1, /* background = cor RGBA5551 */
    SM64_BACKGROUND_SKYBOX = 2  /* background = BACKGROUND_* (0 oceano, 1 fogo, 4 neve...) */
};

typedef struct SM64LevelInfo {
    int32_t level_num;
    int32_t area_index;     /* -1 = nenhuma area carregada */
    uint32_t generation;
    uint32_t global_timer;
    int32_t visible_room;   /* sala que o jogo desenha agora; 0 = area sem salas */
    int32_t background_type;
    int32_t background;
    uint64_t visible_parts; /* bit N = a parte SM64_FIRST_PART + N aparece agora */
} SM64LevelInfo;

/* Barata: chame todo frame e so busque a malha quando generation mudar. */
SM64_BRIDGE_API int32_t sm64_bridge_get_level_info(SM64LevelInfo *out);

/* Os ponteiros valem ate o proximo sm64_bridge_step_frame() ou
 * sm64_bridge_get_draw_mesh(). A malha visual e
 * so a geometria estatica da area, incluindo os quadros e as superficies que
 * correm (cachoeiras, lava, areia movedica). Agua, ceu e objetos ficam de fora. */
SM64_BRIDGE_API int32_t sm64_bridge_get_level_mesh(SM64LevelMesh *out);

/* Quadros da area, que ondulam. SM64MeshMaterial.painting e o indice nesta
 * lista mais 1. A lista so existe depois de sm64_bridge_get_level_mesh(). */
typedef struct SM64PaintingState {
    float pos[3];           /* canto inferior esquerdo */
    float pitch, yaw;       /* em graus */
    float size;             /* lado, em unidades do SM64 */
    float ripple_magnitude; /* 0 = parado */
    float ripple_rate;      /* ondas por tick */
    float ripple_timer;     /* ticks */
    float ripple_dispersion; /* unidades por tick: velocidade da onda */
    float ripple_origin[2]; /* no plano do quadro, a partir de pos */
} SM64PaintingState;

/* Mesmo contrato de sm64_bridge_get_objects(). */
SM64_BRIDGE_API int32_t sm64_bridge_get_paintings(SM64PaintingState *out_buf, int32_t max_count);

/* ---- Partes dos objetos ------------------------------------------------ */

enum {
    SM64_DRAW_BILLBOARD = 1, /* virada para a camera pelo jogo */
    SM64_DRAW_HELD      = 2  /* o objeto esta nas maos de outro */
};

/* Uma parte (osso) de um objeto, como o jogo a desenhou no ultimo tick. So ha
 * partes de objetos a vista da camera do jogo. O Mario fica de fora. */
typedef struct SM64ObjectDraw {
    uint32_t object_id;     /* SM64ObjectSnapshot.id */
    int32_t mesh_id;        /* para sm64_bridge_get_draw_mesh(); vale ate generation mudar */
    uint32_t flags;         /* SM64_DRAW_* */
    uint8_t env_color[4];   /* o alfa e a opacidade do objeto */
    float matrix[4][3];     /* mundo = x*m[0] + y*m[1] + z*m[2] + m[3] */
} SM64ObjectDraw;

typedef struct SM64ObjectShadow {
    uint32_t object_id;
    float pos[3];           /* no piso */
    float normal[3];
    float height;           /* do objeto acima do piso */
    float size;             /* diametro */
    int32_t opacity;        /* 0 a 255; 0 = sem piso */
    int32_t is_square;
} SM64ObjectShadow;

/* Mesmo contrato de sm64_bridge_get_objects(). */
SM64_BRIDGE_API int32_t sm64_bridge_get_object_draws(SM64ObjectDraw *out_buf, int32_t max_count);
SM64_BRIDGE_API int32_t sm64_bridge_get_object_shadows(SM64ObjectShadow *out_buf, int32_t max_count);

/* Geometria de uma parte, em coordenadas locais e sem colisao. Os ponteiros valem
 * ate a proxima chamada a esta funcao ou a sm64_bridge_get_level_mesh(). */
SM64_BRIDGE_API int32_t sm64_bridge_get_draw_mesh(int32_t mesh_id, SM64LevelMesh *out);

/* Registra as partes de todos os modelos carregados pela fase, tambem as que o jogo ainda
 * nao desenhou. Retorna quantos mesh_id existem, de 0 em diante. */
SM64_BRIDGE_API int32_t sm64_bridge_add_model_meshes(void);

/* ---- Audio ------------------------------------------------------------- */

#define SM64_BRIDGE_AUDIO_SAMPLE_RATE 32000
#define SM64_BRIDGE_AUDIO_CHANNELS 2

/* Quadros estereo (s16 intercalado) prontos para leitura. Cada passo gera, em
 * media, 1066,67 quadros. Sem consumidor, os mais antigos sao descartados. */
SM64_BRIDGE_API int32_t sm64_bridge_get_audio_available(void);
SM64_BRIDGE_API int32_t sm64_bridge_read_audio(int16_t *out, int32_t max_frames);

/* Toca um efeito do jogo, sem posicao na fase. sound: um dos SOUND_* de
 * audio_defines.h, com todos os bits. */
SM64_BRIDGE_API int32_t sm64_bridge_play_sound(uint32_t sound);

#ifdef __cplusplus
}
#endif

#endif /* SM64_BRIDGE_H */
