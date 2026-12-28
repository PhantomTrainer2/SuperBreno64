/*
 * Teste da libsm64_core.dll: carrega a DLL em tempo de execucao, como o Godot
 * fara, e valida a simulacao. Sai com 0 se tudo passar.
 *
 *   test_bridge.exe              boot direto no Jardim do Castelo, 180 frames
 *   test_bridge.exe --warps      visita varias fases
 *   test_bridge.exe --join       encontro com outro jogador e progresso em grupo
 *   test_bridge.exe --rules      ataques entre jogadores, fase travada e estrela da vez
 *   test_bridge.exe --moves      movimento moderno e Cappy
 *   test_bridge.exe --looks N    os disfarces do Prop Hunt na fase N
 *   test_bridge.exe --control    intervalos e limites dele
 *   test_bridge.exe --captures   capturas, disfarces e caca
 *   test_bridge.exe --bosses     o Cappy contra os chefes
 *   test_bridge.exe --original   boot original: logo, titulo e selecao de arquivo
 *
 * Com a variavel SM64_TEST_ROM, testa a libsm64_rom.dll rodando essa ROM. SM64_TEST_SAVE da
 * outro nome a pasta do save, para rodar varios ao mesmo tempo.
 */

#include <math.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

#include "sm64_bridge.h"

#define TEST_FRAMES 180
#define RACE_GUN_SHOT 0x314D4081u /* SOUND_GENERAL_RACE_GUN_SHOT */
#define ORIGINAL_BOOT_MAX_FRAMES 3000
#define LEVEL_CASTLE_GROUNDS 16
#define ACT_FLAG_AIR 0x00000800u
#define ACT_WALL_KICK_AIR 0x03000886u
#define ACT_DIVE 0x0188088Au
#define ACT_LAVA_BOOST 0x010208B7u
#define MAX_OBJECTS 960

#define API_FUNCTIONS(X)       \
    X(get_api_version)         \
    X(init)                    \
    X(shutdown)                \
    X(step_frame)              \
    X(get_last_error)          \
    X(set_input)               \
    X(get_mario_state)         \
    X(get_camera_state)        \
    X(get_objects)             \
    X(get_behavior_name)       \
    X(get_level_info)          \
    X(get_level_mesh)          \
    X(get_water_boxes)         \
    X(get_draw_mesh)           \
    X(get_object_draws)        \
    X(get_object_shadows)      \
    X(get_paintings)           \
    X(get_ui_state)            \
    X(get_text)                \
    X(get_course_progress)     \
    X(get_progress)            \
    X(merge_progress)          \
    X(get_location)            \
    X(join)                    \
    X(warp)                    \
    X(place_mario)             \
    X(set_rules)               \
    X(set_rivals)              \
    X(take_hits)               \
    X(receive_hit)             \
    X(take_cap_hits)           \
    X(receive_cap)             \
    X(set_movement)            \
    X(set_character)           \
    X(set_own_voice)           \
    X(take_voice)              \
    X(get_cap_state)           \
    X(get_capture)             \
    X(find_look)               \
    X(set_puppets)             \
    X(set_view)                \
    X(get_audio_available)     \
    X(read_audio)              \
    X(play_sound)

static struct {
#define DECLARE(name) __typeof__(&sm64_bridge_##name) name;
    API_FUNCTIONS(DECLARE)
#undef DECLARE
} api;

static int failures = 0;

static bool check(bool ok, const char *what) {
    printf("  [%s] %s\n", ok ? " OK " : "FALHOU", what);
    if (!ok) {
        failures++;
    }
    return ok;
}

static bool finite3(const float *v) {
    return isfinite(v[0]) && isfinite(v[1]) && isfinite(v[2]);
}

static bool unit3(const float *v) {
    return fabsf(sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]) - 1.0f) < 0.01f;
}

static float distance3(const float *a, const float *b) {
    const float d[3] = { a[0] - b[0], a[1] - b[1], a[2] - b[2] };
    return sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
}

static double now_ms(void) {
    LARGE_INTEGER freq, count;
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&count);
    return 1000.0 * (double) count.QuadPart / (double) freq.QuadPart;
}

/* A DLL e a pasta de save ficam ao lado do executavel. */
static bool path_beside_exe(char *out, size_t size, const char *name) {
    char exe[MAX_PATH];
    const DWORD len = GetModuleFileNameA(NULL, exe, sizeof(exe));
    if (len == 0 || len >= sizeof(exe)) {
        return false;
    }
    char *slash = strrchr(exe, '\\');
    if (slash == NULL) {
        return false;
    }
    slash[1] = '\0';
    return snprintf(out, size, "%s%s", exe, name) < (int) size;
}

static bool load_api(void) {
    char path[MAX_PATH];
    if (!path_beside_exe(path, sizeof(path), getenv("SM64_TEST_ROM") != NULL ? "libsm64_rom.dll" : "libsm64_core.dll")) {
        return false;
    }
    HMODULE dll = LoadLibraryA(path);
    if (dll == NULL) {
        printf("LoadLibrary(%s) falhou: erro %lu\n", path, GetLastError());
        return false;
    }
#define LOAD(name)                                                            \
    {                                                                         \
        FARPROC proc = GetProcAddress(dll, "sm64_bridge_" #name);             \
        if (proc == NULL) {                                                   \
            printf("sm64_bridge_" #name " nao foi exportada\n");              \
            return false;                                                     \
        }                                                                     \
        memcpy(&api.name, &proc, sizeof(proc));                               \
    }
    API_FUNCTIONS(LOAD)
#undef LOAD
    printf("DLL carregada em %p, API v%d\n", (void *) dll, api.get_api_version());
    return true;
}

static void validate_mesh(void) {
    SM64LevelMesh mesh;
    printf("\nMalha da fase\n");
    if (!check(api.get_level_mesh(&mesh) == SM64_BRIDGE_OK, "get_level_mesh")) {
        return;
    }
    printf("  colisao: %d triangulos | visual: %d triangulos | %d materiais\n",
           mesh.collision_count, mesh.visual_count, mesh.material_count);
    check(mesh.collision_count > 100 && mesh.visual_count > 100 && mesh.material_count > 1,
          "contagens plausiveis");

    bool ok = true;
    for (int i = 0; i < mesh.collision_count; i++) {
        const SM64CollisionTriangle *t = &mesh.collision[i];
        ok = ok && finite3(t->pos[0]) && finite3(t->pos[1]) && finite3(t->pos[2]) && unit3(t->normal);
    }
    check(ok, "colisao: posicoes finitas e normais unitarias");

    bool vertices = true, materials = true;
    int textured = 0, lit = 0, colored = 0;
    float min_uv = 0.0f, max_uv = 0.0f;
    float min[3] = { 1e9f, 1e9f, 1e9f }, max[3] = { -1e9f, -1e9f, -1e9f };
    for (int i = 0; i < mesh.visual_count; i++) {
        const SM64VisualTriangle *t = &mesh.visual[i];
        if (t->material < 0 || t->material >= mesh.material_count) {
            materials = false;
            continue;
        }
        const uint32_t flags = mesh.materials[t->material].flags;
        textured += (flags & SM64_MATERIAL_TEXTURED) != 0;
        lit += (flags & SM64_MATERIAL_LIT) != 0;
        bool tinted = false;
        for (int j = 0; j < 3; j++) {
            const SM64MeshVertex *v = &t->v[j];
            vertices = vertices && finite3(v->pos) && unit3(v->normal) && isfinite(v->uv[0])
                       && isfinite(v->uv[1]);
            min_uv = fminf(min_uv, fminf(v->uv[0], v->uv[1]));
            max_uv = fmaxf(max_uv, fmaxf(v->uv[0], v->uv[1]));
            tinted = tinted || v->color[0] != 255 || v->color[1] != 255 || v->color[2] != 255;
            for (int k = 0; k < 3; k++) {
                min[k] = fminf(min[k], v->pos[k]);
                max[k] = fmaxf(max[k], v->pos[k]);
            }
        }
        colored += tinted;
    }
    check(vertices, "visual: posicoes e UVs finitos, normais unitarias");
    check(materials, "visual: indices de material validos");
    printf("  com textura: %d | iluminados: %d | com vertex color: %d | UV de %.2f a %.2f\n",
           textured, lit, colored, min_uv, max_uv);
    printf("  limites: (%.0f, %.0f, %.0f) a (%.0f, %.0f, %.0f)\n", min[0], min[1], min[2], max[0],
           max[1], max[2]);

    bool textures = true;
    uint64_t signature = 0;
    for (int i = 0; i < mesh.material_count; i++) {
        const SM64MeshMaterial *m = &mesh.materials[i];
        signature = signature * 31 + m->id;
        for (int j = 0; j < i; j++) {
            textures = textures && mesh.materials[j].id != m->id;
        }
        if (m->flags & SM64_MATERIAL_TEXTURED) {
            const uint32_t bits = (uint32_t) m->texture_width * m->texture_height * (4u << m->texture_siz);
            textures = textures && m->texture_id != 0 && m->texture_data != NULL
                       && bits / 8 == m->texture_size_bytes;
        }
    }
    check(textures, "materiais: IDs unicos e tamanho da textura coerente com o formato");
    printf("  assinatura dos materiais: %016llx (deve se repetir entre execucoes)\n",
           (unsigned long long) signature);
}

static void validate_objects(void) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    int named = 0, marios = 0;
    bool finite = true;

    printf("\nObjetos ativos: %d\n", count);
    if (!check(count > 0 && count <= MAX_OBJECTS, "quantidade valida")) {
        return;
    }
    for (int i = 0; i < count; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        named += name != NULL;
        marios += name != NULL && strcmp(name, "bhvMario") == 0;
        finite = finite && finite3(objects[i].pos) && finite3(objects[i].scale);
        if (i < 6) {
            printf("  #%-3u %-28s model=%-4d pos=(%.0f, %.0f, %.0f)\n", objects[i].id,
                   name ? name : "?", objects[i].model_id, objects[i].pos[0], objects[i].pos[1],
                   objects[i].pos[2]);
        }
    }
    check(named == count, "todos com behavior reconhecido");
    check(marios == 1, "exatamente um bhvMario");
    check(finite, "posicoes e escalas finitas");

    static SM64ObjectDraw draws[4096];
    static SM64ObjectShadow shadows[MAX_OBJECTS];
    const int draw_count = api.get_object_draws(draws, 4096);
    const int shadow_count = api.get_object_shadows(shadows, MAX_OBJECTS);
    int triangles = 0;
    bool meshes = true, matrices = true, nearby = true;
    for (int i = 0; i < draw_count && i < 4096; i++) {
        SM64LevelMesh mesh;
        meshes = meshes && api.get_draw_mesh(draws[i].mesh_id, &mesh) == SM64_BRIDGE_OK;
        triangles += mesh.visual_count;
        for (int j = 0; meshes && j < mesh.visual_count; j++) {
            meshes = finite3(mesh.visual[j].v[0].pos) && unit3(mesh.visual[j].v[0].normal)
                     && mesh.visual[j].material < mesh.material_count;
        }
        for (int j = 0; j < 4; j++) {
            matrices = matrices && finite3(draws[i].matrix[j]);
        }
        for (int j = 0; j < count; j++) {
            if (objects[j].id == draws[i].object_id) {
                nearby = nearby && distance3(objects[j].pos, draws[i].matrix[3]) < 2000.0f;
            }
        }
    }
    printf("  partes desenhadas: %d, com %d triangulos | sombras: %d\n", draw_count, triangles,
           shadow_count);
    check(draw_count > 0 && triangles > 0 && meshes, "geometria das partes valida");
    check(matrices && nearby, "matrizes finitas e perto dos objetos");
}

static void validate_scene_info(void) {
    SM64LevelInfo info;
    SM64WaterBox boxes[16];
    SM64UiState ui;
    char text[2048];

    printf("\nCena\n");
    api.get_level_info(&info);
    const int water = api.get_water_boxes(boxes, 16);
    for (int i = 0; i < water && i < 16; i++) {
        printf("  agua %d: x %.0f a %.0f, z %.0f a %.0f, altura %.0f\n", boxes[i].id, boxes[i].min_x,
               boxes[i].max_x, boxes[i].min_z, boxes[i].max_z, boxes[i].height);
    }
    check(water > 0, "o fosso do castelo tem agua");
    check(info.background_type == SM64_BACKGROUND_SKYBOX && info.visible_room == 0,
          "area externa: tem ceu e nao tem salas");
    check(api.get_ui_state(&ui) == SM64_BRIDGE_OK && ui.menu == SM64_MENU_NONE, "nenhum menu aberto");
    check(ui.dialog_id >= 0
              || api.get_text(SM64_TEXT_DIALOG_PAGE, 0, text, sizeof(text))
                     == SM64_BRIDGE_ERR_NOT_AVAILABLE,
          "sem dialogo, sem texto");
    check(ui.health == 8 && ui.lives == 4 && ui.hud_flags != 0, "HUD: vida cheia e 4 vidas");
    check(api.get_text(SM64_TEXT_COURSE, 1, text, sizeof(text)) > 0 && strstr(text, "BOB-OMB") != NULL,
          "nome da fase 1");
    check(api.get_text(SM64_TEXT_ACT, 0, text, sizeof(text)) > 0 && strstr(text, "BIG BOB-OMB") != NULL,
          "nome da estrela 1");
    check(api.get_text(SM64_TEXT_MENU, SM64_MENU_TEXT_CONTINUE, text, sizeof(text)) > 0
              && strcmp(text, "CONTINUE") == 0,
          "texto do menu de pausa");
}

static int fail_step(int frame, int result) {
    printf("step_frame devolveu %d no frame %d: %s\n", result, frame, api.get_last_error());
    return 1;
}

/* Volume medio (RMS) dos proximos frames, com o Mario parado. */
static double measure_audio(int frames) {
    static int16_t audio[4096 * SM64_BRIDGE_AUDIO_CHANNELS];
    const SM64Input idle = { 0 };
    double sum = 0.0;
    int count = 0;

    for (int frame = 0; frame < frames; frame++) {
        api.set_input(&idle);
        api.step_frame();
        const int got = api.read_audio(audio, 4096) * SM64_BRIDGE_AUDIO_CHANNELS;
        for (int i = 0; i < got; i++) {
            sum += (double) audio[i] * audio[i];
        }
        count += got;
    }
    return count > 0 ? sqrt(sum / count) : 0.0;
}

static int test_direct_boot(void) {
    SM64MarioSnapshot mario, first;
    SM64CameraSnapshot camera;
    SM64LevelInfo info;
    static int16_t audio[4096 * SM64_BRIDGE_AUDIO_CHANNELS];
    int first_frame = -1, air_frames = 0, audio_frames = 0, audio_peak = 0;
    bool shadow_ok = true;
    float max_height = -1e9f;
    double total_ms = 0.0, worst_ms = 0.0;

    printf("\nframe  fase/area  posicao do Mario             acao        anim   vel.frente\n");
    for (int frame = 1; frame <= TEST_FRAMES; frame++) {
        /* Para frente o tempo todo; A pressionado por 10 frames a cada 45 */
        SM64Input input = { 0, 80, (uint16_t) (frame % 45 < 10 ? SM64_BUTTON_A : 0), 0 };
        api.set_input(&input);

        const double start = now_ms();
        const int result = api.step_frame();
        const double elapsed = now_ms() - start;
        total_ms += elapsed;
        worst_ms = fmax(worst_ms, elapsed);
        if (result != SM64_BRIDGE_OK) {
            return fail_step(frame, result);
        }

        const int got = api.read_audio(audio, 4096);
        audio_frames += got;
        for (int i = 0; i < got * SM64_BRIDGE_AUDIO_CHANNELS; i++) {
            audio_peak = abs(audio[i]) > audio_peak ? abs(audio[i]) : audio_peak;
        }

        api.get_level_info(&info);
        if (api.get_mario_state(&mario) != SM64_BRIDGE_OK) {
            continue;
        }
        if (first_frame < 0) {
            first_frame = frame;
            first = mario;
        }
        air_frames += (mario.action & ACT_FLAG_AIR) != 0;
        shadow_ok = shadow_ok && mario.has_floor && mario.floor_height <= mario.gfx_pos[1] + 78.0f
                    && mario.floor_normal[1] > 0.0f;
        max_height = fmaxf(max_height, mario.pos[1]);
        if (frame == first_frame || frame % 15 == 0) {
            printf("%5d  %4d/%-4d  (%8.1f, %7.1f, %8.1f)  0x%08X  %3d/%-3d  %6.2f\n", frame,
                   info.level_num, info.area_index, mario.pos[0], mario.pos[1], mario.pos[2],
                   mario.action, mario.anim_id, mario.anim_frame, mario.forward_vel);
        }
    }

    printf("\nMario e simulacao\n");
    if (!check(first_frame > 0, "Mario apareceu na cena")) {
        return 1;
    }
    check(info.level_num == LEVEL_CASTLE_GROUNDS && info.area_index == 1,
          "levelNum = 16 (Jardim do Castelo), area 1");
    check(finite3(mario.pos) && finite3(mario.vel), "posicao e velocidade finitas");
    check(mario.action != 0, "acao valida");
    check(mario.health == 0x880, "vida cheia (0x880)");
    check(distance3(first.pos, mario.pos) > 500.0f, "andou mais de 500 unidades");
    check(shadow_ok, "piso para a sombra em todos os frames");
    check(air_frames > 10 && max_height > first.pos[1] + 100.0f, "pulou");
    printf("  distancia: %.0f | frames no ar: %d | altura maxima: %.0f\n",
           distance3(first.pos, mario.pos), air_frames, max_height);

    printf("\nCamera\n");
    check(api.get_camera_state(&camera) == SM64_BRIDGE_OK, "get_camera_state");
    printf("  pos=(%.1f, %.1f, %.1f) foco=(%.1f, %.1f, %.1f) fov=%.1f modo=%d\n", camera.pos[0],
           camera.pos[1], camera.pos[2], camera.focus[0], camera.focus[1], camera.focus[2], camera.fov,
           camera.mode);
    check(finite3(camera.pos) && finite3(camera.focus), "posicao e foco finitos");
    check(camera.fov > 10.0f && camera.fov < 120.0f, "FOV plausivel");
    check(distance3(camera.pos, mario.pos) < 5000.0f, "camera perto do Mario");

    validate_objects();
    validate_mesh();
    validate_scene_info();

    printf("\nAudio\n");
    printf("  %d quadros (%.2f s a %d Hz), pico %d\n", audio_frames,
           (double) audio_frames / SM64_BRIDGE_AUDIO_SAMPLE_RATE, SM64_BRIDGE_AUDIO_SAMPLE_RATE,
           audio_peak);
    const int expected = TEST_FRAMES * SM64_BRIDGE_AUDIO_SAMPLE_RATE / 30;
    /* O relogio do console nao da um numero exato de amostras por quadro */
    check(getenv("SM64_TEST_ROM") != NULL ? abs(audio_frames - expected) < expected / 500 : audio_frames == expected,
          "6 s de PCM em 180 frames");
    check(audio_peak > 0, "nao esta mudo");
    measure_audio(60); /* O Mario ainda corria, e os passos contam */
    const double before = measure_audio(15);
    check(api.play_sound(RACE_GUN_SHOT) == SM64_BRIDGE_OK, "play_sound");
    const double after = measure_audio(15);
    printf("  volume medio: %.0f antes do tiro de largada, %.0f depois\n", before, after);
    check(after > before * 1.5, "o tiro de largada soa");
    check(api.play_sound(0xF0000000u) == SM64_BRIDGE_ERR_INVALID_ARG, "som de um banco que nao existe e recusado");

    printf("\nDesempenho\n");
    printf("  media %.3f ms, pior %.3f ms por frame (limite: 33,3 ms)\n", total_ms / TEST_FRAMES,
           worst_ms);
    check(total_ms / TEST_FRAMES < 1000.0 / 30.0, "mais rapido que o tempo real");
    return 0;
}

/* Percorre fases pelo warp e confere a malha, as partes e as superficies animadas. */
static int test_warps(void) {
    static const struct { int level, area, node; const char *name; } levels[] = {
        { 6, 1, 0x00, "Castelo" },
        { 6, 2, 0x00, "Castelo, andar de cima" },
        { 6, 3, 0x00, "Castelo, porao" },
        { 9, 1, 0x0A, "Bob-omb Battlefield" },
        { 24, 1, 0x0A, "Whomp's Fortress" },
        { 12, 1, 0x0A, "Jolly Roger Bay" },
        { 5, 1, 0x0A, "Cool Cool Mountain" },
        { 4, 1, 0x0A, "Big Boo's Haunt" },
        { 7, 1, 0x0A, "Hazy Maze Cave" },
        { 22, 1, 0x0A, "Lethal Lava Land" },
        { 8, 1, 0x0A, "Shifting Sand Land" },
        { 23, 1, 0x0A, "Dire Dire Docks" },
        { 10, 1, 0x0A, "Snowman's Land" },
        { 11, 1, 0x0A, "Wet-Dry World" },
        { 36, 1, 0x0A, "Tall Tall Mountain" },
        { 13, 1, 0x0A, "Tiny-Huge Island" },
        { 14, 1, 0x0A, "Tick Tock Clock" },
        { 15, 1, 0x0A, "Rainbow Ride" },
        { 17, 1, 0x0A, "Bowser in the Dark World" },
        { 19, 1, 0x0A, "Bowser in the Fire Sea" },
        { 21, 1, 0x0A, "Bowser in the Sky" },
        { 27, 1, 0x0A, "Princess's Secret Slide" },
        { 20, 1, 0x0A, "Secret Aquarium" },
        { 28, 1, 0x0A, "Cavern of the Metal Cap" },
        { 29, 1, 0x0A, "Tower of the Wing Cap" },
        { 18, 1, 0x0A, "Vanish Cap" },
        { 31, 1, 0x0A, "Wing Mario" },
        { 30, 1, 0x0A, "Bowser 1" },
        { 26, 1, 0x01, "Patio do castelo" },
        { 16, 1, 0x00, "Jardim" },
    };
    const SM64Input idle = { 0, 0, 0, 0 };
    for (int i = 0; i < 60; i++) {
        api.set_input(&idle);
        if (api.step_frame() != SM64_BRIDGE_OK) {
            return fail_step(i, -1);
        }
    }
    for (int i = 0; i < (int) (sizeof(levels) / sizeof(levels[0])); i++) {
        SM64LevelInfo info;
        SM64MarioSnapshot mario;
        SM64UiState ui;
        printf("\n%s\n", levels[i].name);
        check(api.warp(levels[i].level, levels[i].area, levels[i].node) == SM64_BRIDGE_OK, "warp aceito");
        bool arrived = false, selected = false;
        int frame = 0, after = 0;
        for (; frame < 900 && after < 90; frame++) {
            api.get_ui_state(&ui);
            const bool menu = ui.menu == SM64_MENU_STAR_SELECT || ui.dialog_id >= 0;
            selected = selected || ui.menu == SM64_MENU_STAR_SELECT;
            const SM64Input input = { 0, 0, menu && frame % 20 < 3 ? SM64_BUTTON_A : 0, 0 };
            api.set_input(&input);
            const int result = api.step_frame();
            if (result != SM64_BRIDGE_OK) {
                return fail_step(frame, result);
            }
            api.get_level_info(&info);
            arrived = info.level_num == levels[i].level && info.area_index == levels[i].area
                      && api.get_mario_state(&mario) == SM64_BRIDGE_OK;
            after += arrived;
        }
        if (!check(arrived, "chegou")) {
            printf("  parou na fase %d\n", info.level_num);
            return 1;
        }
        SM64LevelMesh mesh;
        check(api.get_level_mesh(&mesh) == SM64_BRIDGE_OK && mesh.visual_count > 0, "malha");
        int scrolling = 0, painted = 0;
        for (int j = 0; j < mesh.material_count; j++) {
            scrolling += mesh.materials[j].scroll != 0.0f;
            painted += mesh.materials[j].painting != 0;
        }
        printf("  %d triangulos, %d materiais, %d correndo, %d de quadros, %d quadros%s\n",
               mesh.visual_count, mesh.material_count, scrolling, painted, api.get_paintings(NULL, 0),
               selected ? ", com selecao de estrela" : "");
        validate_objects();
    }
    return 0;
}

static int test_join(void) {
    /* Entradas validas, com a posicao de um jogador imaginario */
    static const struct { SM64Location location; float pos[3]; const char *name; } places[] = {
        { { 24, 1, 3, 1, 0x0A, 0 }, { 2600, 256, 4600 }, "Whomp's Fortress, ato 3" },
        { { 24, 1, 3, 1, 0x0A, 0 }, { 2300, 256, 4300 }, "Whomp's Fortress, outro canto" },
        { { 24, 1, 5, 1, 0x0A, 0 }, { -20000, 256, 4700 }, NULL },
        { { 11, 2, 1, 1, 0x0A, 0 }, { 0, 0, 0 }, "Wet-Dry World, area 2 (passagem sem porta)" },
        { { 6, 1, 0, 1, 0x00, 0 }, { -1100, 0, -1600 }, "Castelo" },
        { { 6, 2, 0, 2, 0x00, 0 }, { -1000, 512, 3200 }, "Castelo, andar de cima" },
        { { 16, 1, 0, 1, 0x0A, 0 }, { 0, 806, 0 }, "Jardim, na ponte" },
    };
    const SM64Input idle = { 0, 0, 0, 0 };
    SM64Location here;
    SM64MarioSnapshot mario;
    SM64UiState ui;
    int result;

    api.set_input(&idle);
    for (int i = 0; i < 60; i++) {
        if ((result = api.step_frame()) != SM64_BRIDGE_OK) {
            return fail_step(i, result);
        }
    }
    check(api.get_location(&here) == SM64_BRIDGE_OK && here.level_num == LEVEL_CASTLE_GROUNDS && here.act == 0,
          "local atual");

    printf("\nProgresso\n");
    SM64Progress before, shared = { 0 }, after;
    api.get_progress(&before);
    api.get_mario_state(&mario);
    const int stars = mario.stars;
    shared.flags = 1u << 4;         /* chave do porao */
    shared.course_stars[14] = 0x03; /* Rainbow Ride */
    shared.coin_scores[14] = 77;
    const bool new_stars = (before.course_stars[14] & 3) == 0;
    api.merge_progress(&shared);
    check(api.merge_progress(&shared) == 0, "somar de novo nao muda nada");
    api.step_frame();
    api.get_progress(&after);
    api.get_ui_state(&ui);
    check((after.course_stars[14] & 3) == 3 && after.coin_scores[14] >= 77 && (after.flags & (3u << 4 | 1u << 6)),
          "estrelas, moedas e chave somadas");
    check(!new_stars || ui.stars == stars + 2, "contador de estrelas acompanhou");
    shared.flags = 1u << 6 | 1u << 16;
    api.merge_progress(&shared);
    api.get_progress(&after);
    check((after.flags & (1u << 4)) == 0 && (after.flags & (1u << 16)) == 0,
          "chave gasta pela porta; chapeu perdido e de cada um");

    for (int i = 0; i < (int) (sizeof(places) / sizeof(places[0])); i++) {
        const SM64Location *goal = &places[i].location;
        const bool above_void = places[i].name == NULL;
        printf("\n%s\n", above_void ? "Ponto sem chao" : places[i].name);
        if (!check(api.join(goal, places[i].pos) == SM64_BRIDGE_OK, "aceito")) {
            return 1;
        }
        bool selecting = false;
        for (int frame = 0; frame < 150; frame++) {
            const SM64Input input = { 0, 0, ui.dialog_id >= 0 && frame % 20 < 3 ? SM64_BUTTON_A : 0, 0 };
            api.set_input(&input);
            if ((result = api.step_frame()) != SM64_BRIDGE_OK) {
                return fail_step(frame, result);
            }
            api.get_ui_state(&ui);
            selecting = selecting || (ui.menu == SM64_MENU_STAR_SELECT && frame > 90);
        }
        api.get_location(&here);
        const bool alive = api.get_mario_state(&mario) == SM64_BRIDGE_OK;
        const float dx = mario.pos[0] - places[i].pos[0], dz = mario.pos[2] - places[i].pos[2];
        printf("  fase %d, area %d, ato %d; Mario em (%.0f, %.0f, %.0f), acao 0x%08X\n", here.level_num,
               here.area_index, here.act, mario.pos[0], mario.pos[1], mario.pos[2], mario.action);
        check(alive && here.level_num == goal->level_num && here.area_index == goal->area_index, "mesma fase e area");
        /* Na mesma fase nao ha recarga, e o ato continua o de antes */
        check((here.act == goal->act || above_void) && !selecting, "mesmo ato, sem escolher estrela");
        check(above_void || sqrtf(dx * dx + dz * dz) < 400.0f, "ao lado do outro jogador");
    }
    return 0;
}

#define ACT_DISAPPEARED 0x00001300u
#define LEVEL_BOB 9
#define LEVEL_WF 24

static SM64MarioSnapshot mario_now;

/* Avanca com o mesmo input. Devolve falso se o core parar. */
static bool advance(int frames, uint16_t buttons) {
    const SM64Input input = { 0, 0, buttons, 0 };
    api.set_input(&input);
    for (int i = 0; i < frames; i++) {
        const int result = api.step_frame();
        if (result != SM64_BRIDGE_OK) {
            failures++;
            fail_step(i, result);
            return false;
        }
    }
    api.get_mario_state(&mario_now);
    return true;
}

/* Fecha as placas que aparecem sozinhas */
static bool wait_playing(int frames) {
    SM64UiState ui;
    for (int i = 0; i < frames; i++) {
        api.get_ui_state(&ui);
        if (!advance(1, ui.dialog_id >= 0 && i % 20 < 3 ? SM64_BUTTON_A : 0)) {
            return false;
        }
    }
    return true;
}

/* Um rival parado a distance unidades na frente do Mario */
static SM64Rival rival_ahead(float distance, float height) {
    const float yaw = mario_now.face_angle[1] * 3.14159265f / 32768.0f;
    const SM64Rival rival = { 7, { mario_now.pos[0] + distance * sinf(yaw), mario_now.pos[1] + height,
                                   mario_now.pos[2] + distance * cosf(yaw) } };
    api.set_rivals(&rival, 1);
    return rival;
}

/* Aperta os botoes por alguns ticks e soma os golpes acertados */
static int fight(uint16_t buttons, int frames, int *hits) {
    SM64Hit hit[SM64_MAX_RIVALS];
    int damage = 0;
    for (int i = 0; i < frames; i++) {
        advance(1, i < 2 ? buttons : 0);
        for (int j = api.take_hits(hit, SM64_MAX_RIVALS); j > 0; j--) {
            damage = hit[j - 1].id == 7 ? hit[j - 1].damage : -100;
            (*hits)++;
        }
    }
    return damage;
}

static void test_fights(void) {
    SM64Rules rules = { .star = SM64_STAR_ANY, .flags = SM64_RULE_FIGHT };
    SM64LevelInfo info;
    int hits = 0;

    printf("\nAtaques\n");
    check(api.set_rules(&rules) == SM64_BRIDGE_OK, "regras aceitas");
    rival_ahead(90.0f, 0.0f);
    check(fight(0, 30, &hits) == 0 && hits == 0, "encostar parado nao machuca");
    check(fight(SM64_BUTTON_B, 30, &hits) == 1 && hits == 1, "soco: 1 fatia, uma vez so");
    hits = 0;
    rival_ahead(-90.0f, 0.0f);
    check(fight(SM64_BUTTON_B, 30, &hits) == 0 && hits == 0, "soco nao acerta quem esta atras");
    advance(40, 0);
    rival_ahead(0.0f, 0.0f);
    hits = 0;
    check(fight(SM64_BUTTON_A, 40, &hits) == 1 && hits >= 1, "pulo na cabeca: 1 fatia");
    api.set_rivals(NULL, 0);
    advance(60, 0);
    rival_ahead(0.0f, 0.0f);
    advance(8, SM64_BUTTON_A);
    hits = 0;
    check(fight(SM64_BUTTON_Z, 40, &hits) == 3 && hits == 1, "bundada: 3 fatias");
    api.set_rivals(NULL, 0);
    advance(60, 0);

    printf("\nSer atingido\n");
    const int health = mario_now.health >> 8;
    const SM64Rival from = rival_ahead(80.0f, 0.0f);
    api.set_rivals(NULL, 0);
    const float start[3] = { mario_now.pos[0], mario_now.pos[1], mario_now.pos[2] };
    check(api.receive_hit(from.pos, 2) == 1, "golpe recebido");
    check(api.receive_hit(from.pos, 2) == 0, "protegido logo depois");
    advance(30, 0);
    check((mario_now.health >> 8) == health - 2, "perdeu 2 fatias");
    check(distance3(mario_now.pos, from.pos) > distance3(start, from.pos) + 50.0f, "empurrado para longe do golpe");
    advance(90, 0);
    rules.flags |= SM64_RULE_SAFE;
    api.set_rules(&rules);
    check(api.receive_hit(from.pos, 2) == 0, "nada acerta quem esta protegido");

    printf("\nMorrer ate acabarem as vidas\n");
    rules.flags = SM64_RULE_FIGHT;
    api.set_rules(&rules);
    int deaths = 0;
    for (int i = 0; i < 7; i++) {
        deaths += api.receive_hit(from.pos, SM64_FATAL_DAMAGE);
        if (!wait_playing(400)) {
            return;
        }
        api.get_level_info(&info);
        printf("  fase %d, %d vidas, energia 0x%X, acao 0x%08X\n", info.level_num, mario_now.lives,
               mario_now.health, mario_now.action);
        check(mario_now.health >= 0x100, "de volta ao jogo");
    }
    check(deaths == 7, "todas as mortes contaram");
}

/* Visita uma fase com uma so estrela valendo, e diz quantas outras aparecem */
static bool check_stage(int level, int act, int star, bool first) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const SM64Rules rules = { level, act, star, 0 };
    SM64Location here;
    SM64UiState ui;
    bool selecting = false;
    int others = 0;

    api.set_rules(&rules);
    if (first) {
        api.warp(level, SM64_ENTRY_AREA, SM64_ENTRY_NODE);
    } else {
        /* A morte traz de volta ao comeco da fase */
        api.receive_hit(mario_now.pos, SM64_FATAL_DAMAGE);
    }
    for (int i = 0; i < 260; i++) {
        api.get_ui_state(&ui);
        if (!advance(1, ui.dialog_id >= 0 && i % 20 < 3 ? SM64_BUTTON_A : 0)) {
            return false;
        }
        selecting = selecting || (ui.menu == SM64_MENU_STAR_SELECT && i > 60);
    }
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        if (name != NULL && (strcmp(name, "bhvStar") == 0 || strcmp(name, "bhvStarSpawnCoordinates") == 0)) {
            others += (int) (objects[i].beh_params >> 24) != star;
        }
    }
    api.get_location(&here);
    const bool ok = here.level_num == level && here.act == act && !selecting && others == 0
                    && mario_now.health >= 0x100 && mario_now.lives >= 4;
    if (!ok) {
        printf("  fase %d (pedida %d), ato %d (pedido %d), %d estrelas erradas, energia 0x%X, selecao %d\n",
               here.level_num, level, here.act, act, others, mario_now.health, selecting);
    }
    return ok;
}

/* Bundada no botao das moedas azuis */
static void press_blue_switch(void) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        if (name != NULL && strcmp(name, "bhvBlueCoinSwitch") == 0) {
            const float pos[3] = { objects[i].pos[0], objects[i].pos[1] + 400.0f, objects[i].pos[2] };
            api.place_mario(pos);
            advance(2, 0);
            advance(40, SM64_BUTTON_Z);
            return;
        }
    }
}

/* Leva o Mario de moeda em moeda */
static int collect_coins(int goal) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    static float visited[MAX_OBJECTS][3];
    int visits = 0;
    press_blue_switch();
    for (int turn = 0; turn < 600 && mario_now.coins < goal; turn++) {
        const int count = api.get_objects(objects, MAX_OBJECTS);
        const float *target = NULL;
        float lift = 0.0f;
        for (int pass = 0; pass < 2 && target == NULL; pass++) {
            for (int i = 0; i < count && i < MAX_OBJECTS && target == NULL; i++) {
                const char *name = api.get_behavior_name(objects[i].behavior_hash);
                const bool coin = name != NULL && objects[i].model_id >= 0 && objects[i].visible
                                  && (strcmp(name, "bhvYellowCoin") == 0 || strcmp(name, "bhvOneCoin") == 0
                                      || strcmp(name, "bhvRedCoin") == 0
                                      || strcmp(name, "bhvHiddenBlueCoin") == 0
                                      || strcmp(name, "bhvCoinFormationSpawn") == 0);
                const bool group = name != NULL && strcmp(name, "bhvCoinFormation") == 0;
                int seen = 0;
                for (int j = 0; j < visits; j++) {
                    seen += distance3(visited[j], objects[i].pos) < 5.0f;
                }
                if (seen < 4 && (pass == 0 ? coin : group)) {
                    target = objects[i].pos;
                    lift = pass == 0 ? 0.0f : 300.0f;
                }
            }
        }
        if (target == NULL || visits == MAX_OBJECTS) {
            break;
        }
        memcpy(visited[visits++], target, sizeof(visited[0]));
        const float pos[3] = { target[0], target[1] + lift, target[2] };
        api.place_mario(pos);
        advance(3, 0);
    }
    return mario_now.coins;
}

static bool find_star(int star, float pos[3]) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        if (name != NULL && strncmp(name, "bhvS", 4) == 0 && strstr(name, "Star") != NULL
            && (int) (objects[i].beh_params >> 24) == star
            && (strcmp(name, "bhvStar") == 0 || strcmp(name, "bhvSpawnedStarNoLevelExit") == 0)) {
            memcpy(pos, objects[i].pos, 3 * sizeof(float));
            return true;
        }
    }
    return false;
}

static int test_rules(void) {
    static const int courses[] = { 9, 24, 12, 5, 4, 7, 22, 8, 23, 10, 11, 36, 13, 14, 15 };
    SM64UiState ui;
    SM64Location here;
    SM64Progress progress;
    float star[3];

    if (!wait_playing(60)) {
        return 1;
    }
    const SM64Rules bad = { .level_num = LEVEL_BOB, .act = 0, .star = 0 };
    check(api.set_rules(&bad) == SM64_BRIDGE_ERR_INVALID_ARG, "fase travada sem ato e recusada");
    test_fights();

    printf("\nEstrela da vez nas 15 fases\n");
    for (int i = 0; i < 15; i++) {
        char what[64];
        bool ok = true;
        for (int stage = 0; stage < 7; stage++) {
            ok = check_stage(courses[i], stage < 6 ? stage + 1 : 6, stage, stage == 0) && ok;
        }
        snprintf(what, sizeof(what), "fase %d: 7 etapas, sempre de volta ao comeco", courses[i]);
        check(ok, what);
    }

    printf("\nPegar a estrela\n");
    check(check_stage(LEVEL_BOB, 6, 5, true), "Bob-omb Battlefield, estrela 6");
    api.get_progress(&progress);
    check(find_star(5, star), "a estrela esta la");
    api.place_mario(star);
    advance(20, 0);
    api.get_progress(&progress);
    check(progress.course_stars[0] & (1 << 5), "guardada no save");
    const SM64Rules last = { LEVEL_BOB, 6, 6, 0 };
    api.set_rules(&last);
    wait_playing(300);
    api.get_location(&here);
    api.get_ui_state(&ui);
    check(here.level_num == LEVEL_BOB && here.act == 6 && mario_now.coins == 0 && ui.menu == SM64_MENU_NONE,
          "de volta ao comeco da mesma fase, sem moedas");
    check(!find_star(5, star), "a estrela anterior sumiu");

    printf("\nCem moedas\n");
    check(check_stage(LEVEL_WF, 6, 6, true), "Whomp's Fortress, etapa final");
    collect_coins(100);
    check(mario_now.coins >= 100, "juntou 100 moedas");
    wait_playing(150);
    if (check(find_star(6, star), "a estrela apareceu")) {
        api.place_mario(star);
        advance(30, 0);
        api.get_progress(&progress);
        check(progress.course_stars[1] & (1 << 6), "guardada no save");
    }
    check(check_stage(LEVEL_WF, 3, 2, false), "outra etapa");
    collect_coins(100);
    wait_playing(30);
    const float height = mario_now.pos[1];
    check(mario_now.coins >= 100 && !find_star(6, star), "fora da vez, ela nao aparece");
    advance(6, SM64_BUTTON_A);
    check(mario_now.pos[1] > height, "e o jogo nao para");
    check(check_stage(LEVEL_BOB, 1, 0, true), "troca de fase");

    printf("\nSair pela pausa\n");
    wait_playing(60);
    advance(2, SM64_BUTTON_START);
    advance(20, 0);
    const SM64Input down = { 0, -80, 0, 0 };
    api.set_input(&down);
    for (int i = 0; i < 3; i++) {
        api.step_frame();
    }
    advance(5, 0);
    api.get_ui_state(&ui);
    printf("  menu %d, opcao %d de %d\n", ui.menu, ui.selection, ui.option_count);
    check(ui.selection == 2, "Sair da fase marcado");
    advance(2, SM64_BUTTON_A);
    wait_playing(200);
    api.get_location(&here);
    check(here.level_num == LEVEL_BOB && mario_now.coins == 0, "recomeca a mesma fase");

    printf("\nEsconde-esconde\n");
    SM64Rules hide = { LEVEL_BOB, 1, SM64_STAR_NONE, SM64_RULE_TOUCH };
    SM64Hit hit;
    api.set_rules(&hide);
    rival_ahead(200.0f, 0.0f);
    advance(2, 0);
    check(api.take_hits(&hit, 1) == 0, "longe nao pega");
    rival_ahead(90.0f, 0.0f);
    advance(2, 0);
    check(api.take_hits(&hit, 1) == 1 && hit.damage == SM64_FATAL_DAMAGE, "encostar pega");
    api.set_rivals(NULL, 0);
    hide.flags = 0;
    api.set_rules(&hide);
    check(api.receive_hit(mario_now.pos, SM64_FATAL_DAMAGE) == 1, "pego");
    hide.flags = SM64_RULE_SPECTATE;
    api.set_rules(&hide);
    advance(50, 0);
    check((mario_now.health >> 8) == 0, "morre");
    advance(60, 0);
    check(mario_now.action == ACT_DISAPPEARED && mario_now.health >= 0x100, "e sai de cena");
    advance(300, SM64_BUTTON_B);
    api.get_location(&here);
    check(here.level_num == LEVEL_BOB && mario_now.action == ACT_DISAPPEARED, "continua assistindo");
    hide.flags = 0;
    hide.level_num = 0;
    hide.star = SM64_STAR_ANY;
    api.set_rules(&hide);
    return 0;
}

/* ---- Movimento moderno, Cappy, capturas e disfarces ---- */

static SM64Input pad;
static SM64CapSnapshot cap_now;
static float highest;
static float fastest;

/* Avanca com o controle em `pad`; `until` interrompe quando o Mario entra nessa acao */
static int hold(int frames, uint32_t until) {
    highest = -1e9f;
    fastest = 0.0f;
    for (int i = 0; i < frames; i++) {
        api.set_input(&pad);
        const int result = api.step_frame();
        if (result != SM64_BRIDGE_OK) {
            if (failures++ < 3) {
                fail_step(i, result);
                printf("  o Mario estava em %.0f %.0f %.0f, acao %08X\n", mario_now.pos[0], mario_now.pos[1], mario_now.pos[2], mario_now.action);
            }
            return -1;
        }
        api.get_mario_state(&mario_now);
        api.get_cap_state(&cap_now);
        highest = fmaxf(highest, mario_now.pos[1]);
        fastest = fmaxf(fastest, fabsf(mario_now.forward_vel));
        if (until != 0 && mario_now.action == until) {
            return i + 1;
        }
    }
    return until != 0 ? -1 : frames;
}

static void press(uint16_t buttons, uint16_t extra) {
    pad.buttons |= buttons;
    pad.extra |= extra;
    hold(1, 0);
    pad.buttons &= (uint16_t) ~buttons;
    pad.extra &= (uint16_t) ~extra;
}

/* Aperta e espera a acao. Varias hackroms leem o controle um quadro depois do jogo original */
static bool press_into(uint16_t buttons, uint32_t action) {
    press(buttons, 0);
    if (mario_now.action != action && getenv("SM64_TEST_ROM") != NULL) {
        hold(1, action);
    }
    return mario_now.action == action;
}

static void rest(int frames) {
    memset(&pad, 0, sizeof(pad));
    hold(frames, 0);
}

static float spot[3];

/* De volta ao mesmo lugar, parado e com o chapeu na cabeca */
static void restart(void) {
    rest(5);
    api.place_mario(spot);
    rest(60);
}

static bool find_object(const char *wanted, SM64ObjectSnapshot *out, int skip) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        if (name != NULL && strcmp(name, wanted) == 0 && skip-- == 0) {
            *out = objects[i];
            return true;
        }
    }
    return false;
}

static bool object_by_id(uint32_t id, SM64ObjectSnapshot *out) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        if (objects[i].id == id) {
            *out = objects[i];
            return true;
        }
    }
    return false;
}

static void face_object(const SM64ObjectSnapshot *object) {
    /* O analogico e relativo a camera; basta procurar a direcao que aproxima */
    float best = 1e9f;
    int8_t x = 0, y = 0;
    SM64CameraSnapshot camera;
    api.get_camera_state(&camera);
    const float forward = atan2f(camera.focus[0] - camera.pos[0], camera.focus[2] - camera.pos[2]);
    const float target = atan2f(object->pos[0] - mario_now.pos[0], object->pos[2] - mario_now.pos[2]);
    const float angle = target - forward;
    (void) best;
    x = (int8_t) (-sinf(angle) * 78.0f);
    y = (int8_t) (cosf(angle) * 78.0f);
    pad.stick_x = x;
    pad.stick_y = y;
}

/* O Cappy espera de um lado do objeto e o Mario vai para o outro: na volta, passa por ele.
 * Com behind, o Mario fica nas costas do objeto. Retorna a acao do Mario ao agarrar. */
static uint32_t call_through(uint32_t id, float distance, float height, bool behind) {
    SM64ObjectSnapshot object;
    if (!object_by_id(id, &object)) {
        return 0;
    }
    const float yaw = object.rot[1] * 3.14159265f / 32768.0f + (behind ? 0.0f : 3.14159265f);
    const float dx = sinf(yaw), dz = cosf(yaw);
    /* De costas para o objeto, para a ida nao encostar nele */
    const float from[3] = { object.pos[0] + dx * distance, object.pos[1] + height, object.pos[2] + dz * distance };
    const float to[3] = { object.pos[0] - dx * distance, object.pos[1] + height, object.pos[2] - dz * distance };
    SM64ObjectSnapshot away = { 0 };
    away.pos[0] = object.pos[0] + dx * 9000.0f;
    away.pos[2] = object.pos[2] + dz * 9000.0f;
    memset(&pad, 0, sizeof(pad));
    hold(1, 0);
    api.place_mario(from);
    hold(1, 0);
    face_object(&away);
    pad.buttons = SM64_BUTTON_B;
    hold(1, 0);
    pad.stick_x = pad.stick_y = 0;
    for (int i = 0; i < 30 && cap_now.state != SM64_CAP_WAITING; i++) {
        hold(1, 0);
    }
    if (cap_now.state != SM64_CAP_WAITING) {
        return 0;
    }
    api.place_mario(to);
    pad.buttons = 0;
    for (int i = 0; i < 40; i++) {
        hold(1, 0);
        switch (mario_now.action) {
            case SM64_ACT_CAPTURED:
            case SM64_ACT_CAPTURED_AIR:
            case 0x00000383: /* ACT_PICKING_UP */
            case 0x00000390: /* ACT_PICKING_UP_BOWSER */
                return mario_now.action;
        }
    }
    return 0;
}

static uint32_t call_through_any(const char *name, float distance, float height, bool behind) {
    SM64ObjectSnapshot object;
    uint32_t action = 0;
    for (int i = 0; i < 8 && action == 0 && find_object(name, &object, 0); i++) {
        action = call_through(object.id, distance, height, behind);
    }
    printf("  %s na volta: acao 0x%08X\n", name, action);
    return action;
}

static void go_to(int level) {
    const SM64Rules rules = { level, 2, SM64_STAR_ANY, 0 }; /* sem a tela de escolher a estrela */
    api.set_rules(&rules);
    api.warp(level, SM64_ENTRY_AREA, level == 6 ? SM64_ENTRY_NODE_CASTLE : level == LEVEL_CASTLE_GROUNDS ? SM64_ENTRY_NODE_GROUNDS
             : SM64_ENTRY_NODE);
    rest(30);
    wait_playing(170);
}

enum { CLIMB_JUMPING, CLIMB_THROWING, CLIMB_BETWEEN };
static float leap; /* quanto o primeiro chute afastou da parede, com o analogico contra ela */

/* Pula e chuta sem parar sempre a mesma parede, na fortaleza, com ou sem o Cappy para virar
 * no ar, ou uma de cada vez, em um poco da montanha. Quanto se subiu desde o primeiro chute. */
static float climb_wall(int how, int *kicks) {
    const bool between = how == CLIMB_BETWEEN;
    const float plain[3] = { 2650.0f, 300.0f, 4500.0f }, well[3] = { 4400.0f, -4000.0f, -1250.0f };
    const float *start = between ? well : plain;
    const float walls[2][3] = { { start[0], 0.0f, -90000.0f }, { start[0], 0.0f, 90000.0f } };
    SM64ObjectSnapshot target = { 0 };
    int side = 0;
    memset(&pad, 0, sizeof(pad));
    go_to(between ? 36 : 24);
    api.place_mario(start);
    hold(between ? 1 : 60, 0);
    float top = -1e9f, first = 0.0f;
    int series = 0;
    float kicked[3] = { 0 };
    leap = 0.0f;
    uint32_t before = 0;
    *kicks = 0;
    for (int i = 0; i < 400; i++) {
        memcpy(target.pos, walls[side], sizeof(target.pos));
        face_object(&target);
        const bool ground = !(mario_now.action & ACT_FLAG_AIR);
        series = ground ? 0 : series;
        pad.buttons = 0;
        if (between && i == 0) {
            pad.buttons = SM64_BUTTON_B; /* vira de frente para a parede */
        } else if (i > 12 && (ground || mario_now.action == SM64_ACT_WALL_SLIDE) && i % 2 == 0) {
            pad.buttons = SM64_BUTTON_A;
        } else if (how == CLIMB_THROWING && mario_now.action == ACT_WALL_KICK_AIR && mario_now.vel[1] < 20.0f && i % 2 == 0) {
            pad.buttons = SM64_BUTTON_B;
        } else if (!ground && mario_now.vel[1] > 0.0f && how != CLIMB_THROWING) {
            pad.buttons = SM64_BUTTON_A;
        }
        hold(1, 0);
        if (mario_now.action == ACT_WALL_KICK_AIR && before != ACT_WALL_KICK_AIR) {
            if (++series == 1) {
                first = mario_now.pos[1];
                memcpy(kicked, mario_now.pos, sizeof(kicked));
            }
            side = between && !side;
            *kicks = series > *kicks ? series : *kicks;
            top = fmaxf(top, mario_now.pos[1] - first);
        }
        if (series == 1 && mario_now.action == ACT_WALL_KICK_AIR) {
            leap = fmaxf(leap, fabsf(mario_now.pos[2] - kicked[2]));
        }
        before = mario_now.action;
    }
    return top;
}

/* Pula, joga o Cappy e mergulha nele depois de tantos ticks */
static bool dive_at_cap(int jump_ticks, int wait_ticks, bool holding, float speed) {
    restart();
    pad.stick_y = (int8_t) speed;
    hold(speed > 0.0f ? 12 : 1, 0);
    pad.buttons = SM64_BUTTON_A;
    hold(jump_ticks, 0);
    pad.buttons = SM64_BUTTON_B;
    hold(1, 0);
    pad.buttons = holding ? SM64_BUTTON_B : 0;
    hold(wait_ticks, 0);
    pad.buttons = 0;
    press(SM64_BUTTON_Z, 0);
    hold(2, 0);
    press(SM64_BUTTON_B, 0);
    if (mario_now.action != ACT_DIVE) {
        printf("  sem mergulho: 0x%08X\n", mario_now.action);
        return false;
    }
    return hold(40, SM64_ACT_CAP_BOUNCE) > 0;
}

static void test_control(void) {
    printf("\nRitmo e limites\n");
    api.set_movement(SM64_MOVEMENT_MODERN);
    restart();
    pad.buttons = SM64_BUTTON_Z;
    pad.stick_y = 80;
    hold(6, 0);
    int pushes = 0;
    float before = 0.0f;
    for (int i = 0; i < 60; i++) {
        pad.buttons = (uint16_t) (SM64_BUTTON_Z | (i % 2 == 0 ? SM64_BUTTON_B : 0));
        hold(1, 0);
        pushes += mario_now.forward_vel > before + 3.0f;
        before = mario_now.forward_vel;
    }
    printf("  apertando sem parar por 2 s: %d impulsos\n", pushes);
    check(pushes >= 3 && pushes <= 4, "o rolamento tem um intervalo entre impulsos");

    int hits = 0, tries = 0;
    for (int jump = 6; jump <= 14; jump += 4) {
        for (int wait = 6; wait <= 24 - jump; wait += 4) { /* ainda no ar */
            for (int kind = 0; kind < 4; kind++) {
                tries++;
                const bool hit = dive_at_cap(jump, wait, kind & 1, kind & 2 ? 80.0f : 0.0f);
                hits += hit;
                if (!hit) {
                    printf("  errou: pulo %d, espera %d, tipo %d, acao 0x%08X, chapeu %d a %.0f\n", jump, wait, kind,
                           mario_now.action, cap_now.state, distance3(cap_now.pos, mario_now.pos));
                }
            }
        }
    }
    printf("  mergulhos que acertam o Cappy: %d de %d\n", hits, tries);
    check(hits == tries, "pular, arremessar e mergulhar: Mario quica no Cappy");

    int kicks;
    const float plain = climb_wall(CLIMB_JUMPING, &kicks);
    printf("  so pulando: %d chutes seguidos, ate %.0f acima do primeiro\n", kicks, plain);
    printf("  com o analogico contra a parede, o chute afasta %.0f\n", leap);
    check(leap > 180.0f, "o chute joga o Mario para longe da parede");
    const float thrown = climb_wall(CLIMB_THROWING, &kicks);
    printf("  virando com o Cappy: %d chutes seguidos, ate %.0f acima do primeiro\n", kicks, thrown);
    check(kicks >= 2 && plain <= 1.0f && thrown <= 1.0f, "a mesma parede nao se escala");
    climb_wall(CLIMB_BETWEEN, &kicks);
    printf("  entre duas paredes: %d chutes seguidos\n", kicks);
    check(kicks >= 6, "duas paredes, uma de cada vez, nao tem esse limite");
}

static void test_moves(void) {
    api.set_movement(SM64_MOVEMENT_MODERN);
    printf("\nPulos\n");
    restart();
    const float ground = mario_now.pos[1];
    press(SM64_BUTTON_A, 0);
    hold(40, 0);
    const float tap = highest - ground;
    restart();
    pad.buttons = SM64_BUTTON_A;
    hold(40, 0);
    const float held = highest - ground;
    printf("  pulo curto %.0f, segurando %.0f\n", tap, held);
    check(tap > 60.0f && held > tap + 80.0f, "segurar o A faz pular mais alto");
    restart();
    pad.stick_y = 80;
    hold(40, 0);
    printf("  corrida: %.1f por tick\n", fastest);
    check(fastest > 27.0f && fastest < 29.0f, "velocidade da corrida do Odyssey");
    restart();
    pad.buttons = SM64_BUTTON_Z;
    hold(10, 0);
    press(SM64_BUTTON_A, 0);
    pad.buttons = 0;
    hold(60, 0);
    printf("  agachado + A: %.0f\n", highest - ground);
    check(highest - ground > 400.0f, "cambalhota para tras");
    restart();
    pad.stick_y = 80;
    hold(15, 0);
    pad.buttons = SM64_BUTTON_Z;
    hold(2, 0);
    check(press_into(SM64_BUTTON_A, 0x03000888), "pulo longo");
    pad.buttons = 0;
    hold(5, 0);
    check(fastest > 35.0f, "pulo longo e rapido");
    restart();
    pad.buttons = SM64_BUTTON_A;
    hold(12, 0);
    pad.buttons = 0;
    press(SM64_BUTTON_Z, 0);
    check(hold(40, 0x0080023C) > 0, "bundada chega ao chao");
    check(press_into(SM64_BUTTON_A, SM64_ACT_GROUND_POUND_JUMP), "A depois da bundada: pulo alto");
    hold(50, 0);
    printf("  pulo depois da bundada: %.0f\n", highest - ground);
    check(highest - ground > 480.0f, "mais alto que os outros");
    check(mario_now.health == 0x880, "cair de alto nao machuca");
    restart();
    pad.buttons = SM64_BUTTON_A;
    hold(12, 0);
    pad.buttons = 0;
    press(SM64_BUTTON_Z, 0);
    hold(3, 0);
    check(press_into(SM64_BUTTON_B, ACT_DIVE), "arremesso durante a bundada: mergulho");
    check(hold(60, 0x00880456) > 0, "mergulho termina deslizando");
    hold(60, 0);
    restart();
    pad.buttons = SM64_BUTTON_Z;
    pad.stick_y = 80;
    hold(6, 0);
    check(press_into(SM64_BUTTON_B, SM64_ACT_ROLLING), "agachado + arremesso: rolamento");
    hold(15, 0);
    press(SM64_BUTTON_B, 0);
    hold(3, 0);
    printf("  rolando a %.0f\n", fastest);
    check(fastest > 50.0f, "apertar de novo acelera");
    restart();
    bool spun = false;
    for (int i = 0; i < 30 && !spun; i++) {
        pad.stick_x = (int8_t) (78.0f * sinf(i * 0.7f));
        pad.stick_y = (int8_t) (78.0f * cosf(i * 0.7f));
        hold(1, 0);
        spun = mario_now.action == SM64_ACT_GROUND_SPIN;
    }
    check(spun, "girar o analogico: giro no chao");
    check(press_into(SM64_BUTTON_A, SM64_ACT_SPIN_JUMP), "A durante o giro: pulo girando");
    pad.stick_x = pad.stick_y = 0;
    hold(70, 0);

    printf("\nCappy\n");
    restart();
    check(press_into(SM64_BUTTON_B, SM64_ACT_CAP_THROW), "arremesso no chao");
    hold(6, 0);
    check(cap_now.state == SM64_CAP_FLYING, "saiu da cabeca");
    float reach = 0.0f;
    bool waited = false, home = false;
    for (int i = 0; i < 60 && !home; i++) {
        hold(1, 0);
        reach = fmaxf(reach, cap_now.state != SM64_CAP_WORN ? distance3(cap_now.pos, mario_now.pos) : 0.0f);
        waited |= cap_now.state == SM64_CAP_WAITING;
        home = cap_now.state == SM64_CAP_WORN;
    }
    printf("  foi ate %.0f\n", reach);
    check(reach > 420.0f && reach < 620.0f && waited && home, "vai, espera e volta");
    restart();
    pad.buttons = SM64_BUTTON_B;
    hold(45, 0);
    check(cap_now.state == SM64_CAP_WAITING, "segurar o botao faz esperar");
    pad.stick_x = 0;
    SM64ObjectSnapshot target = { 0 };
    memcpy(target.pos, cap_now.pos, sizeof(target.pos));
    pad.buttons = SM64_BUTTON_B;
    bool bounced = false;
    for (int i = 0; i < 40 && !bounced; i++) {
        face_object(&target);
        hold(1, 0);
        bounced = mario_now.action == SM64_ACT_CAP_BOUNCE;
    }
    check(bounced, "encostar no Cappy: pulo no chapeu");
    hold(12, 0);
    printf("  altura do pulo no chapeu: %.0f\n", highest - ground);
    restart();
    pad.buttons = SM64_BUTTON_A;
    hold(14, 0);
    pad.buttons = 0;
    press(0, SM64_EXTRA_THROW_UP);
    check(mario_now.action == SM64_ACT_CAP_THROW_AIR, "arremesso no ar");
    hold(6, 0);
    check(cap_now.pos[1] > mario_now.pos[1] + 150.0f, "para cima");
    restart();
    press(0, SM64_EXTRA_THROW_DOWN);
    hold(18, 0);
    check(cap_now.state != SM64_CAP_WORN && cap_now.pos[1] < mario_now.pos[1] + 90.0f, "rente ao chao");
    restart();
    press(0, SM64_EXTRA_PUNCH);
    check(mario_now.action == 0x00800380, "o soco continua existindo");

    printf("\nPulo no chapeu dos outros\n");
    const SM64Rules bounce = { .star = SM64_STAR_ANY, .flags = SM64_RULE_CAP_BOUNCE };
    const SM64Rules plain = { .star = SM64_STAR_ANY };
    int32_t ids[4];
    restart();
    rival_ahead(300.0f, 0.0f);
    press(SM64_BUTTON_B, 0);
    hold(20, 0);
    check(api.take_cap_hits(ids, 4) == 0, "sem a regra, atravessa");
    api.set_rules(&bounce);
    restart();
    rival_ahead(300.0f, 0.0f);
    press(SM64_BUTTON_B, 0);
    hold(20, 0);
    check(api.take_cap_hits(ids, 4) == 1 && ids[0] == 7, "no co-op, acerta uma vez");
    api.set_rivals(NULL, 0);
    api.set_rules(&plain);
    for (int mode = 0; mode < 2; mode++) {
        api.set_movement(mode);
        restart();
        const int health = mario_now.health;
        check(api.receive_cap() == 1, mode ? "atingido no moderno" : "atingido no classico");
        hold(12, 0);
        check(highest > ground + 120.0f && mario_now.health == health, "pula sem dano");
        hold(60, 0);
        check(!(mario_now.action & ACT_FLAG_AIR), "e volta ao chao");
    }
}

static bool capture(const char *name, int skip, float distance, float height) {
    SM64ObjectSnapshot enemy;
    if (!check(find_object(name, &enemy, skip), name)) {
        return false;
    }
    for (int side = 0; side < 8; side++) {
        const float angle = side * 0.785f;
        const float pos[3] = { enemy.pos[0] + distance * sinf(angle), enemy.pos[1] + height,
                               enemy.pos[2] + distance * cosf(angle) };
        rest(1);
        api.place_mario(pos);
        rest(6);
        if (!object_by_id(enemy.id, &enemy)) {
            continue;
        }
        face_object(&enemy);
        press(SM64_BUTTON_B, 0);
        pad.stick_x = pad.stick_y = 0;
        for (int i = 0; i < 40; i++) {
            hold(1, 0);
            if (mario_now.action == SM64_ACT_CAPTURED || mario_now.action == SM64_ACT_CAPTURED_AIR) {
                printf("  %s capturado do lado %d\n", name, side);
                hold(10, 0);
                return true;
            }
        }
    }
    printf("  acao final 0x%08X, chapeu %d\n", mario_now.action, cap_now.state);
    return false;
}

static void test_captures(void) {
    SM64Look look;
    SM64ObjectSnapshot enemy;
    printf("\nCapturas\n");
    api.set_movement(SM64_MOVEMENT_MODERN);
    go_to(9);
    if (check(capture("bhvGoomba", 0, 300.0f, 30.0f), "captura um Goomba")) {
        check(!mario_now.visible && cap_now.state == SM64_CAP_ON_ENEMY, "Mario some e o chapeu fica nele");
        check(api.get_capture(&look) == SM64_BRIDGE_OK && look.kind >= 0, "aparencia para os outros");
        const float from[3] = { mario_now.pos[0], mario_now.pos[1], mario_now.pos[2] };
        pad.stick_y = 80;
        hold(20, 0);
        check(find_object("bhvGoomba", &enemy, 0), "Goomba ainda existe");
        printf("  andou %.0f\n", distance3(from, mario_now.pos));
        check(distance3(from, mario_now.pos) > 100.0f, "anda");
        pad.stick_y = 0;
        press(SM64_BUTTON_A, 0);
        hold(8, 0);
        check(mario_now.action == SM64_ACT_CAPTURED_AIR, "pula");
        hold(40, 0);
        printf("  acao 0x%08X, energia 0x%X\n", mario_now.action, mario_now.health);
        press(SM64_BUTTON_Z, 0);
        check(mario_now.action == SM64_ACT_CAP_BOUNCE && mario_now.visible, "agachar solta");
        hold(60, 0);
        check(cap_now.state == SM64_CAP_WORN, "o chapeu volta");
        check(api.get_capture(&look) == SM64_BRIDGE_ERR_NOT_AVAILABLE, "sem captura");
    }
    go_to(9);
    if (check(capture("bhvBobomb", 0, 300.0f, 30.0f), "captura um Bob-omb")) {
        press(SM64_BUTTON_B, 0);
        hold(20, 0);
        check(mario_now.visible && mario_now.health == 0x880, "explode sem machucar o Mario");
    }
    go_to(24);
    if (check(capture("bhvSmallWhomp", 0, 400.0f, 30.0f), "captura um Whomp")) {
        press(SM64_BUTTON_B, 0);
        hold(60, 0);
        check(mario_now.action == SM64_ACT_CAPTURED, "cai de barriga e levanta");
        press(SM64_BUTTON_Z, 0);
        hold(60, 0);
        check(mario_now.visible && mario_now.health == 0x880, "sai inteiro");
    }
    go_to(24);
    if (check(capture("bhvThwomp", 0, 350.0f, 30.0f) || capture("bhvThwomp2", 0, 350.0f, 30.0f),
              "captura um Thwomp")) {
        const float base = mario_now.pos[1];
        pad.buttons = SM64_BUTTON_A;
        hold(20, 0);
        check(mario_now.pos[1] > base + 150.0f, "sobe com o A");
        pad.buttons = 0;
        check(hold(40, SM64_ACT_CAPTURED) > 0, "e cai quando solta");
        press(SM64_BUTTON_Z, 0);
        hold(60, 0);
        check(mario_now.visible, "sai do Thwomp");
    }
    go_to(9);
    const uint32_t caught = call_through_any("bhvGoomba", 300.0f, 30.0f, false);
    check(caught == SM64_ACT_CAPTURED || caught == SM64_ACT_CAPTURED_AIR, "na volta, o Cappy tambem captura");
    press(SM64_BUTTON_Z, 0);
    hold(60, 0);
    check(cap_now.state == SM64_CAP_WORN && mario_now.visible, "e quem ele solta nao e capturado de novo");
}

/* Joga o Cappy no chefe por tras ou pela frente. Devolve a acao em que o Mario ficou. */
static uint32_t throw_at_boss(uint32_t id, float distance, bool behind, float ahead) {
    SM64ObjectSnapshot boss;
    uint32_t action = 0;
    if (!object_by_id(id, &boss)) {
        return 0;
    }
    const float yaw = boss.rot[1] * 3.14159265f / 32768.0f;
    const float side = behind ? -distance : distance;
    const float pos[3] = { boss.pos[0] + side * sinf(yaw), boss.pos[1] + 60.0f, boss.pos[2] + side * cosf(yaw) };
    memset(&pad, 0, sizeof(pad));
    api.place_mario(pos);
    hold(3, 0);
    object_by_id(id, &boss);
    if (ahead != 0.0f) {
        const float turned = boss.rot[1] * 3.14159265f / 32768.0f;
        boss.pos[0] -= ahead * sinf(turned);
        boss.pos[2] -= ahead * cosf(turned);
    }
    face_object(&boss);
    press(SM64_BUTTON_B, 0);
    pad.stick_x = pad.stick_y = 0;
    for (int i = 0; i < 30; i++) {
        hold(1, 0);
        if (mario_now.action == 0x00000390 || mario_now.action == 0x00000391 || mario_now.action == 0x00000383) {
            action = mario_now.action;
            break;
        }
    }
    return action;
}

static void test_bosses(void) {
    SM64ObjectSnapshot boss;
    printf("\nChefes\n");
    if (getenv("SM64_TEST_YOSHI") != NULL) {
        printf("  com a lingua do Yoshi\n");
        api.set_character(SM64_CHARACTER_YOSHI);
    }
    api.set_movement(SM64_MOVEMENT_MODERN);

    const SM64Rules arena = { 30, 1, SM64_STAR_ANY, 0 };
    api.set_rules(&arena);
    api.warp(30, SM64_ENTRY_AREA, SM64_ENTRY_NODE);
    wait_playing(400);
    if (check(find_object("bhvBowser", &boss, 0), "Bowser")) {
        const int health = mario_now.health;
        uint32_t action = 0;
        for (int i = 0; i < 6 && action == 0; i++) {
            action = throw_at_boss(boss.id, 700.0f, true, 100.0f);
        }
        printf("  acao 0x%08X, energia 0x%X -> 0x%X\n", action, health, mario_now.health);
        check(action == 0x00000390 || action == 0x00000391, "o Cappy no rabo: Mario agarra o Bowser");
        object_by_id(boss.id, &boss);
        printf("  acao do Bowser: %d\n", boss.action);
        const SM64Rules other_arena = { 33, 1, SM64_STAR_ANY, 0 };
        api.set_rules(&other_arena);
        api.warp(33, SM64_ENTRY_AREA, SM64_ENTRY_NODE);
        wait_playing(400);
        check(getenv("SM64_TEST_YOSHI") != NULL || call_through_any("bhvBowser", 600.0f, 60.0f, true) == 0x00000390, "na volta tambem");
    }

    const SM64Rules summit = { 9, 1, SM64_STAR_ANY, 0 };
    api.set_rules(&summit);
    api.warp(9, SM64_ENTRY_AREA, SM64_ENTRY_NODE);
    rest(30);
    wait_playing(170);
    if (check(find_object("bhvKingBobomb", &boss, 0), "Rei Bob-omb")) {
        const float close[3] = { boss.pos[0], boss.pos[1] + 60.0f, boss.pos[2] + 400.0f };
        api.place_mario(close);
        wait_playing(300);
        object_by_id(boss.id, &boss);
        printf("  acao do rei: %d\n", boss.action);
        uint32_t action = throw_at_boss(boss.id, 350.0f, false, 0.0f);
        check(action == 0, "de frente, o Cappy so bate e volta");
        for (int i = 0; i < 6 && action == 0; i++) {
            action = throw_at_boss(boss.id, 350.0f, true, 0.0f);
        }
        check(action == 0x00000383, "por tras, Mario agarra o rei");
        press(SM64_BUTTON_B, 0);
        hold(150, 0);
        check(getenv("SM64_TEST_YOSHI") != NULL || call_through_any("bhvKingBobomb", 350.0f, 60.0f, true) == 0x00000383, "na volta tambem");
        object_by_id(boss.id, &boss);
        printf("  acao do rei: %d\n", boss.action);
    }

    const SM64Rules fortress = { 24, 1, SM64_STAR_ANY, 0 };
    api.set_rules(&fortress);
    api.warp(24, SM64_ENTRY_AREA, SM64_ENTRY_NODE);
    rest(30);
    wait_playing(170);
    if (check(find_object("bhvWhompKingBoss", &boss, 0), "Rei Whomp")) {
        const float close[3] = { boss.pos[0], boss.pos[1] + 60.0f, boss.pos[2] + 550.0f };
        api.place_mario(close);
        wait_playing(200);
        throw_at_boss(boss.id, 450.0f, false, 0.0f);
        check(mario_now.action != SM64_ACT_CAPTURED && mario_now.visible, "no rei Whomp, o Cappy bate como em uma parede");
        check(object_by_id(boss.id, &boss) && boss.action != 8 && boss.action != 9, "e nao o machuca");
    }
}

static bool print_coins = false;

static int draws_now(void) {
    static SM64ObjectDraw draws[4096];
    return api.get_object_draws(draws, 4096);
}

static int count_coin_draws(void) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    static SM64ObjectDraw draws[4096];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    const int drawn = api.get_object_draws(draws, 4096);
    int coins = 0;
    for (int i = 0; i < drawn && i < 4096; i++) {
        for (int j = 0; j < count && j < MAX_OBJECTS; j++) {
            const char *name = objects[j].id == draws[i].object_id ? api.get_behavior_name(objects[j].behavior_hash) : NULL;
            if (name != NULL && strstr(name, "Coin") != NULL && strcmp(name, "bhvBlueCoinSwitch") != 0
                && strcmp(name, "bhvRedCoinStarMarker") != 0) {
                coins++;
                if (print_coins) {
                    printf("    %s, id %d\n", name, objects[j].id);
                }
            }
        }
    }
    return coins;
}

/* Sem moedas na fase, e com o que o cacador perdeu sem volta; e a camera longe do Mario */
static void test_no_coins(void) {
    SM64ObjectSnapshot coin;
    SM64LevelInfo info;
    SM64Rules rules = { 9, 2, SM64_STAR_ANY, 0 };
    printf("\nSem moedas\n");
    api.set_rules(&rules);
    go_to(9);
    const int before = count_coin_draws();
    printf("  %d moedas desenhadas\n", before);
    check(before > 20, "a fase toda mostra as moedas");
    if (!check(find_object("bhvYellowCoin", &coin, 0) || find_object("bhvRedCoin", &coin, 0), "uma moeda")) {
        return;
    }
    rules.flags = SM64_RULE_NO_COINS;
    api.set_rules(&rules);
    rest(3);
    if (!check(count_coin_draws() == 0, "nenhuma com a regra")) {
        print_coins = true;
        count_coin_draws();
        print_coins = false;
    }
    const int coins = mario_now.coins;
    api.place_mario(coin.pos);
    rest(20);
    check(mario_now.coins == coins, "nem se pega no lugar delas");
    rules.flags = 0;
    api.set_rules(&rules);
    rest(3);
    check(count_coin_draws() > 20, "e voltam sem ela");
    api.place_mario(coin.pos);
    rest(20);
    check(mario_now.coins > coins, "para pegar de novo");

    printf("\nCamera longe do Mario\n");
    rules.level_num = 0;
    go_to(4);
    const float above[3] = { 0.0f, 900.0f, 2800.0f };
    api.get_level_info(&info);
    const int room = info.visible_room;
    const int seen = draws_now();
    api.set_view(above);
    rest(3);
    api.get_level_info(&info);
    printf("  sala %d -> %d, pecas %d -> %d\n", room, info.visible_room, seen, draws_now());
    check(info.visible_room != 0 && draws_now() > 0, "mostra a sala de la");
    api.set_view(NULL);
    rest(3);
    api.get_level_info(&info);
    check(info.visible_room == room, "e volta para a do Mario");
}

/* Altura do pulo, e ticks no ar, segurando o A do comeco ao fim. */
static float jump_height(int character, int *ticks) {
    api.set_character(character);
    rest(60);
    const float ground = mario_now.pos[1];
    float highest = ground;
    memset(&pad, 0, sizeof(pad));
    pad.buttons = SM64_BUTTON_A;
    api.set_input(&pad);
    *ticks = 0;
    do {
        hold(1, 0);
        highest = fmaxf(highest, mario_now.pos[1]);
        ++*ticks;
    } while (((mario_now.action & ACT_FLAG_AIR) || *ticks < 4) && *ticks < 300);
    pad.buttons = 0;
    rest(20);
    return highest - ground;
}

static void test_abilities(int movement) {
    static const char *const names[] = { "Mario", "Luigi", "Peach", "Yoshi" };
    float height[4];
    int ticks[4];
    printf("\nHabilidades no movimento %s\n", movement ? "moderno" : "classico");
    api.set_movement(movement);
    go_to(getenv("SM64_TEST_LEVEL") != NULL ? atoi(getenv("SM64_TEST_LEVEL")) : 16);
    for (int i = 0; i < 4; i++) {
        height[i] = jump_height(i, &ticks[i]);
        printf("  %s: %.0f de altura, %d ticks no ar\n", names[i], height[i], ticks[i]);
    }
    check(height[1] > 1.2f * height[0] && height[1] < 1.6f * height[0], "o Luigi pula mais alto");
    check(ticks[1] > ticks[0] + 4, "e fica mais no ar");
    check(fabsf(height[2] - height[0]) < 8.0f && ticks[2] > ticks[0] + 40, "a Peach flutua sem subir");
    check(height[3] > height[0] + 20.0f && height[3] < height[0] + 150.0f, "o Yoshi sobe mais com as pernas");
    int again;
    api.set_character(0);
    check(fabsf(jump_height(0, &again) - height[0]) < 0.01f && again == ticks[0], "e o Mario segue igual");
    check(api.set_character(4) == SM64_BRIDGE_ERR_INVALID_ARG && api.set_character(-1) == SM64_BRIDGE_ERR_INVALID_ARG, "recusa quem nao existe");
}

static int count_objects(const char *part) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    int found = 0;
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        found += name != NULL && strstr(name, part) != NULL;
    }
    return found;
}

/* O Yoshi chega perto, estica a lingua, e o inimigo tem de virar moedas. */
static void eat(int level, const char *name, float distance, float height, int coins) {
    SM64ObjectSnapshot enemy;
    char text[96];
    go_to(level);
    api.set_character(SM64_CHARACTER_YOSHI);
    snprintf(text, sizeof(text), "%s: encontrado", name);
    if (!find_object(name, &enemy, 0)) {
        printf("  %s nao apareceu na fase %d\n", name, level);
        return;
    }
    /* O jogo so cria alguns quando ele chega perto */
    const float beside[3] = { enemy.pos[0] + distance, enemy.pos[1] + height, enemy.pos[2] };
    api.place_mario(beside);
    rest(12);
    float nearest = 1e9f;
    SM64ObjectSnapshot other;
    for (int i = 0; find_object(name, &other, i); i++) {
        const float away = distance3(other.pos, mario_now.pos);
        if (away < nearest) {
            nearest = away;
            enemy = other;
        }
    }
    const uint32_t id = enemy.id;
    for (int side = 0; side < 12; side++) {
        const float angle = side * 0.524f;
        if (!object_by_id(id, &enemy)) {
            break;
        }
        const float pos[3] = { enemy.pos[0] + distance * sinf(angle), enemy.pos[1] + height, enemy.pos[2] + distance * cosf(angle) };
        rest(1);
        api.place_mario(pos);
        rest(5);
        for (int i = 0; i < 12 && object_by_id(id, &enemy) && !enemy.visible; i++) {
            rest(5); /* Ainda vai sair de onde se esconde */
        }
        if (!object_by_id(id, &enemy)) {
            continue;
        }
        face_object(&enemy);
        const int before = count_objects("Coin");
        const int had = mario_now.coins;
        bool hurt = false, burned = false;
        press(SM64_BUTTON_B, 0);
        pad.stick_x = pad.stick_y = 0;
        bool stuck = false;
        const bool loud = getenv("SM64_TEST_LOUD") != NULL && strcmp(getenv("SM64_TEST_LOUD"), name) == 0;
        for (int i = 0; i < 45; i++) {
            const int health = mario_now.health;
            const bool held = stuck;
            hold(1, 0);
            SM64ObjectSnapshot now;
            stuck = stuck || (object_by_id(id, &now) && !now.visible) || !object_by_id(id, &now);
            burned = burned || mario_now.action == ACT_LAVA_BOOST; /* A lava da fase, e nao o inimigo */
            hurt = hurt || (held && !burned && mario_now.health < health);
            if (loud) {
                printf("   %d: acao 0x%08X, ponta %d em %.0f %.0f %.0f; inimigo %.0f %.0f %.0f acao %d visivel %d\n", i, mario_now.action, cap_now.state,
                       cap_now.pos[0], cap_now.pos[1], cap_now.pos[2], now.pos[0], now.pos[1], now.pos[2], now.action, now.visible);
            }
            const int more = count_objects("Coin") - before + mario_now.coins - had;
            if (stuck && i > 25 && (more > 0 || coins == 0)) {
                snprintf(text, sizeof(text), "%s engolido do lado %d: %d moedas novas", name, side, more);
                check(more >= coins, text);
                check(!hurt, "sem machucar o Yoshi");
                rest(30);
                check(mario_now.action != 0 && cap_now.state == SM64_CAP_WORN, "e a lingua volta");
                return;
            }
        }
    }
    if (object_by_id(id, &enemy)) {
        printf("  %s: acao %d, parametros 0x%08X, visivel %d, a %.0f do Yoshi\n", name, enemy.action, enemy.beh_params, enemy.visible, distance3(enemy.pos, mario_now.pos));
    }
    snprintf(text, sizeof(text), "%s engolido (acao 0x%08X)", name, mario_now.action);
    check(false, text);
}

static void test_tongue(void) {
    printf("\nLingua do Yoshi\n");
    api.set_movement(SM64_MOVEMENT_MODERN);
    eat(9, "bhvGoomba", 300.0f, 30.0f, 1);
    eat(9, "bhvBobomb", 300.0f, 30.0f, 1);
    eat(13, "bhvKoopa", 300.0f, 30.0f, 1);
    eat(24, "bhvSmallWhomp", 300.0f, 30.0f, 5);
    eat(24, "bhvPiranhaPlant", 300.0f, 30.0f, 1);
    eat(22, "bhvSmallBully", 300.0f, 30.0f, 1);
    eat(7, "bhvMrI", 300.0f, 30.0f, 1);
    eat(5, "bhvMrBlizzard", 300.0f, 30.0f, 1);
    eat(10, "bhvSpindrift", 300.0f, 30.0f, 1);
    eat(10, "bhvFlyGuy", 300.0f, 0.0f, 1);
    eat(8, "bhvPokeyBodyPart", 300.0f, 30.0f, 0);
    eat(7, "bhvScuttlebug", 300.0f, 30.0f, 1);
    eat(7, "bhvSwoop", 250.0f, 0.0f, 1);
    eat(7, "bhvSnufit", 250.0f, -60.0f, 1);
    eat(11, "bhvChuckya", 300.0f, 30.0f, 1);
    eat(7, "bhvMontyMole", 300.0f, 30.0f, 1);
    eat(13, "bhvFirePiranhaPlant", 300.0f, 30.0f, 1);
    eat(13, "bhvEnemyLakitu", 300.0f, 0.0f, 1);
    eat(11, "bhvSkeeter", 300.0f, 30.0f, 1);
    eat(4, "bhvBoo", 300.0f, 30.0f, 0);
    eat(10, "bhvMoneybag", 300.0f, 30.0f, 1);
}

/** Pula e devolve quantas falas o core avisou. */
static int jump_and_listen(uint32_t *last) {
    int count = 0;
    rest(20);
    while (api.take_voice() != 0) {
    }
    press(SM64_BUTTON_A, 0);
    for (int i = 0; i < 30; i++) {
        hold(1, 0);
        for (uint32_t voice; (voice = api.take_voice()) != 0; count++) {
            *last = voice;
        }
    }
    return count;
}

static void test_voices(void) {
    uint32_t voice = 0;
    printf("\nVozes\n");
    go_to(9);
    api.set_character(SM64_CHARACTER_LUIGI);
    check(jump_and_listen(&voice) == 0, "a do Mario fica com o core");
    api.set_own_voice(1);
    check(jump_and_listen(&voice) == 1 && voice >> 28 == 2 && (voice >> 16 & 0xFF) < 3, "com voz propria, o pulo e avisado uma vez");
    api.set_character(SM64_CHARACTER_YOSHI);
    api.set_movement(SM64_MOVEMENT_MODERN);
    rest(20);
    while (api.take_voice() != 0) {
    }
    press(SM64_BUTTON_B, 0);
    int tongue = 0;
    for (int i = 0; i < 40; i++) {
        hold(1, 0);
        while ((voice = api.take_voice()) != 0) {
            tongue += voice == SM64_VOICE_TONGUE;
        }
    }
    check(tongue == 1, "a lingua do Yoshi tambem");
    api.set_movement(SM64_MOVEMENT_CLASSIC);
    api.set_own_voice(0);
    api.set_character(SM64_CHARACTER_MARIO);
    check(jump_and_listen(&voice) == 0, "e volta para o core");
}

static void test_characters(void) {
    test_voices();
    test_abilities(SM64_MOVEMENT_CLASSIC);
    test_abilities(SM64_MOVEMENT_MODERN);
    test_tongue();
}

static void test_disguises(void) {
    SM64Look look;
    SM64ObjectSnapshot tree, puppet;
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    printf("\nDisfarces\n");
    api.set_movement(SM64_MOVEMENT_CLASSIC);
    go_to(9);
    if (!check(find_object("bhvTree", &tree, 0), "arvore")) {
        return;
    }
    const float beside[3] = { tree.pos[0] + 150.0f, tree.pos[1] + 30.0f, tree.pos[2] };
    api.place_mario(beside);
    rest(20);
    check(api.find_look(400.0f, &look) == SM64_BRIDGE_OK, "acha a aparencia ao lado");
    check(api.find_look(1.0f, &look) == SM64_BRIDGE_ERR_NOT_AVAILABLE, "nada tao perto");
    api.find_look(400.0f, &look);
    printf("  tipo %d, escala %.2f, altura %.0f\n", look.kind, look.scale, look.height);
    const int before = api.get_objects(objects, MAX_OBJECTS);
    SM64Puppet puppets[2] = { { .id = SM64_PUPPET_SELF, .look = look },
                              { .id = 3, .look = look, .pos = { 100.0f, 50.0f, 200.0f }, .yaw = 0x2000 } };
    check(api.set_puppets(puppets, 2) == SM64_BRIDGE_OK, "aceita os disfarces");
    rest(3);
    check(api.get_objects(objects, MAX_OBJECTS) == before + 2, "aparecem dois objetos");
    check(!mario_now.visible, "o Mario some");
    int near_mario = 0;
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count; i++) {
        if (objects[i].behavior_hash == tree.behavior_hash && distance3(objects[i].pos, mario_now.gfx_pos) < 5.0f + fabsf(look.height)) {
            puppet = objects[i];
            near_mario++;
        }
    }
    check(near_mario == 1 && puppet.model_id == tree.model_id && puppet.visible, "com a cara da arvore, no lugar dele");
    puppets[0].look.kind = 9999;
    check(api.set_puppets(puppets, 1) == SM64_BRIDGE_ERR_INVALID_ARG, "recusa aparencia que nao existe");
    api.set_puppets(NULL, 0);
    rest(3);
    check(api.get_objects(objects, MAX_OBJECTS) == before && mario_now.visible, "e desfaz");

    printf("\nCaca\n");
    SM64Rules rules = { 9, 2, SM64_STAR_ANY, SM64_RULE_HUNT };
    int hits = 0;
    api.set_rules(&rules);
    rest(60);
    rival_ahead(20.0f, 0.0f);
    check(fight(0, 40, &hits) == 0 && hits == 0, "encostar nao pega ninguem");
    rival_ahead(80.0f, 0.0f);
    check(fight(SM64_BUTTON_B, 20, &hits) == (int) SM64_FATAL_DAMAGE, "bater pega");
    api.set_rivals(NULL, 0);
    SM64ObjectSnapshot sign;
    if (check(find_object("bhvTree", &sign, 0), "um objeto comum")) {
        const float close[3] = { sign.pos[0], sign.pos[1] + 20.0f, sign.pos[2] + 130.0f };
        api.place_mario(close);
        rest(20);
        face_object(&sign);
        hold(2, 0);
        pad.stick_x = pad.stick_y = 0;
        rest(10);
        const int health = mario_now.health >> 8;
        press(0, SM64_EXTRA_PUNCH);
        hold(30, 0);
        printf("  energia %d -> %d\n", health, mario_now.health >> 8);
        check((mario_now.health >> 8) == health - 1, "bater no objeto custa uma fatia");
    }
    test_no_coins();
}

/* ---- Todos os disfarces ------------------------------------------------ */

#define LOOK_COUNT 60 /* sKinds, em puppets.c */
#define MAX_LOOKS 16  /* alturas diferentes do mesmo tipo de objeto */

/* De onde a onde vai, na vertical, o que o jogo desenhou de um objeto */
static bool get_extent(uint32_t id, float *low, float *high) {
    static SM64ObjectDraw draws[2048];
    const int count = api.get_object_draws(draws, 2048);
    *low = 1e9f;
    *high = -1e9f;
    for (int i = 0; i < count && i < 2048; i++) {
        SM64LevelMesh mesh;
        if (draws[i].object_id != id || api.get_draw_mesh(draws[i].mesh_id, &mesh) != SM64_BRIDGE_OK) {
            continue;
        }
        for (int t = 0; t < mesh.visual_count * 3; t++) {
            const float *v = mesh.visual[t / 3].v[t % 3].pos;
            const float (*m)[3] = (const float (*)[3]) draws[i].matrix;
            const float y = v[0] * m[0][1] + v[1] * m[1][1] + v[2] * m[2][1] + m[3][1];
            *low = fminf(*low, y);
            *high = fmaxf(*high, y);
        }
    }
    return *high >= *low;
}

/* O disfarce do Mario: o objeto que esta exatamente onde ele esta */
static bool find_own_puppet(SM64ObjectSnapshot *out) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        if (objects[i].model_id != 1 && objects[i].model_id > 0 && objects[i].pos[0] == mario_now.gfx_pos[0]
            && objects[i].pos[2] == mario_now.gfx_pos[2]) {
            *out = objects[i];
            return true;
        }
    }
    return false;
}

/* Volta ao comeco da fase com o Mario vivo e parado */
static bool start_level(int level) {
    for (int attempt = 0; attempt < 5; attempt++) {
        SM64LevelInfo info;
        go_to(level);
        rest(30);
        api.get_level_info(&info);
        if (info.level_num == level && mario_now.health >= 0x500) {
            return true;
        }
        rest(120);
    }
    return false;
}

/* Copia os objetos de uma fase e mede onde cada disfarce fica em relacao ao chao */
static void test_looks(int level) {
    static SM64ObjectSnapshot objects[MAX_OBJECTS], objects_now[MAX_OBJECTS];
    static SM64Look looks[LOOK_COUNT][MAX_LOOKS];
    int samples[LOOK_COUNT] = { 0 };
    printf("\nDisfarces da fase %d\n", level);
    api.set_movement(SM64_MOVEMENT_CLASSIC);
    if (!check(start_level(level), "o Mario chega")) {
        return;
    }
    const SM64Rules safe = { level, 2, SM64_STAR_ANY, SM64_RULE_SAFE };
    api.set_rules(&safe);
    const int count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < count && i < MAX_OBJECTS; i++) {
        SM64Look look;
        const float beside[3] = { objects[i].pos[0] + 60.0f, objects[i].pos[1] + 20.0f, objects[i].pos[2] };
        if (objects[i].model_id <= 1) {
            continue;
        }
        if (mario_now.health < 0x400) {
            if (!start_level(level)) {
                break;
            }
            api.set_rules(&safe);
        }
        api.place_mario(beside);
        rest(2);
        /* Passar por tudo em segundos enche a lista de objetos do jogo, que trava cheia */
        for (int wait = 0; wait < 20 && api.get_objects(objects_now, MAX_OBJECTS) > 200; wait++) {
            rest(20);
        }
        if (api.find_look(300.0f, &look) != SM64_BRIDGE_OK || look.kind >= LOOK_COUNT || samples[look.kind] == MAX_LOOKS) {
            continue;
        }
        bool known = false;
        for (int k = 0; k < samples[look.kind]; k++) {
            known |= fabsf(looks[look.kind][k].height - look.height) < 2.0f;
        }
        if (!known) {
            looks[look.kind][samples[look.kind]++] = look;
        }
    }
    if (!check(start_level(level), "e volta")) {
        return;
    }
    for (int kind = 0; kind < LOOK_COUNT; kind++) {
        /* Os que o Mario nao alcancou, no tamanho do modelo e na altura dos pes */
        const bool copied = samples[kind] > 0;
        if (!copied) {
            looks[kind][0] = (SM64Look) { .kind = kind, .scale = 1.0f, .anim_id = 0 };
        }
        for (int k = 0; k < samples[kind] + !copied; k++) {
            const SM64Look *look = &looks[kind][k];
            const SM64Puppet self = { .id = SM64_PUPPET_SELF, .look = *look };
            SM64ObjectSnapshot puppet;
            float low, high;
            api.set_puppets(&self, 1);
            rest(3);
            const bool found = find_own_puppet(&puppet);
            if (!found && !copied) {
                continue; /* a fase nao tem o modelo */
            }
            if (!found || !get_extent(puppet.id, &low, &high)) {
                check(!copied, "o disfarce aparece");
                printf("  tipo %d nao aparece\n", kind);
                continue;
            }
            low -= mario_now.floor_height;
            high -= mario_now.floor_height;
            printf("  %s tipo %d %s: altura %.0f, escala %.2f, de %.0f a %.0f acima do chao\n", copied ? "copiado" : "modelo", kind,
                   api.get_behavior_name(puppet.behavior_hash), look->height, look->scale, low, high);
            if (copied) {
                check(low > -20.0f && high > 0.0f - 1.0f && low < 230.0f, "fica acima do chao");
            }
        }
    }
    api.set_puppets(NULL, 0);
}


/* O castelo e o jardim isolados: ninguem sai, por mais que tente */

#define CASTLE_FLAGS 0x7F10FCFFu /* como em versus.gd */
#define LEVEL_CASTLE 6

static uint32_t sSeed = 12345;

static float chance(void) {
    sSeed = sSeed * 1664525u + 1013904223u;
    return (float) (sSeed >> 8) / (float) (1 << 24);
}

static void enter_closed(int level) {
    const SM64Rules rules = { level, 6, SM64_STAR_NONE, SM64_RULE_CLOSED };
    api.set_rules(&rules);
    SM64LevelInfo info = { 0 };
    for (int i = 0; i < 6 && info.level_num != level; i++) { /* um hack pode comecar com uma cena */
        api.warp(level, SM64_ENTRY_AREA, level == LEVEL_CASTLE ? SM64_ENTRY_NODE_CASTLE : SM64_ENTRY_NODE_GROUNDS);
        rest(30);
        wait_playing(170);
        api.get_level_info(&info);
        for (int j = 0; j < 20 && info.level_num != level; j++) {
            press(SM64_BUTTON_A, 0);
            rest(8);
            api.get_level_info(&info);
        }
        if (info.level_num != level) { /* A cena nao deixa sair, mas quem entra numa partida passa por cima dela */
            SM64Location there;
            api.get_location(&there);
            there.level_num = level;
            there.area_index = there.entry_area = SM64_ENTRY_AREA;
            there.entry_node = level == LEVEL_CASTLE ? SM64_ENTRY_NODE_CASTLE : SM64_ENTRY_NODE_GROUNDS;
            api.join(&there, NULL);
            rest(60);
            wait_playing(200);
            api.get_level_info(&info);
        }
    }
}

static int ripples;

static void count_ripples(void) {
    SM64PaintingState paintings[64];
    const int count = api.get_paintings(paintings, 64);
    for (int i = 0; i < count && i < 64; i++) {
        ripples += paintings[i].ripple_magnitude != 0.0f;
    }
}

/* Anda ate um ponto, pulando ou nao. Falso se o Mario deixou a area. */
static bool try_to_enter(const float target[3], float angle, float distance, bool jumping, uint32_t generation) {
    const float from[3] = { target[0] + distance * sinf(angle), target[1] + 60.0f, target[2] + distance * cosf(angle) };
    SM64ObjectSnapshot goal = { 0 };
    SM64LevelInfo info;
    rest(1);
    api.place_mario(from);
    rest(3);
    memcpy(goal.pos, target, sizeof(goal.pos));
    for (int i = 0; i < 45; i++) {
        face_object(&goal);
        pad.buttons = jumping && i % 15 < 8 ? SM64_BUTTON_A : 0;
        hold(1, 0);
        if (i % 5 == 4) {
            count_ripples();
        }
        api.get_level_info(&info);
        if (info.generation != generation || info.area_index < 0) {
            return false;
        }
    }
    return true;
}

/* Vai para uma area do castelo por uma porta de dentro. */
static bool use_door(const float door[3], float side, int area) {
    SM64LevelInfo info;
    api.get_level_info(&info);
    try_to_enter(door, side > 0 ? 0.0f : 3.14159f, 200.0f, false, info.generation);
    rest(120);
    api.get_level_info(&info);
    return info.area_index == area && info.level_num == LEVEL_CASTLE;
}

static void test_closed_area(int level, int area) {
    static SM64PaintingState paintings[64];
    static SM64ObjectSnapshot objects[MAX_OBJECTS];
    SM64LevelInfo info;
    SM64LevelMesh mesh;
    SM64Location start, now;
    int tries = 0, exits = 0, doors = 0;
    ripples = 0;

    printf("\nFase %d, area %d\n", level, area);
    api.get_level_info(&info);
    if (!check(info.level_num == level && info.area_index == area, "esta nela")) {
        printf("  fase %d, area %d\n", info.level_num, info.area_index);
        return;
    }
    api.get_location(&start);
    uint32_t generation = info.generation;
    api.get_level_mesh(&mesh);
    const int painting_count = api.get_paintings(paintings, 64), count = api.get_objects(objects, MAX_OBJECTS);
    for (int i = 0; i < painting_count; i++) {
        for (int j = 0; j < 16; j++, tries++) {
            const float yaw = paintings[i].yaw * 0.0174533f, half = 0.5f * paintings[i].size;
            const float middle[3] = { paintings[i].pos[0] + half * cosf(yaw), paintings[i].pos[1],
                                      paintings[i].pos[2] - half * sinf(yaw) };
            if (!try_to_enter(middle, yaw + (j / 2 - 3.5f) * 0.4f, 300.0f, j % 2, generation) && exits++ < 5) {
                printf("  saiu pelo quadro %d\n", i);
            }
        }
    }
    for (int i = 0; i < count; i++) {
        const char *name = api.get_behavior_name(objects[i].behavior_hash);
        if (name == NULL || (strcmp(name, "bhvWarp") != 0 && strcmp(name, "bhvDoorWarp") != 0)) {
            continue;
        }
        doors++;
        for (int j = 0; j < 16; j++, tries++) {
            if (!try_to_enter(objects[i].pos, (j / 2) * 0.785398f, 250.0f, j % 2, generation)) {
                api.get_level_info(&info);
                rest(120);
                api.get_location(&now);
                /* As portas de dentro levam a outra area do castelo */
                if (now.level_num != level || (now.entry_area == start.entry_area && now.entry_node == start.entry_node && area == 1)) {
                    printf("  saiu por %s (%.0f %.0f %.0f)\n", name, objects[i].pos[0], objects[i].pos[1], objects[i].pos[2]);
                    exits++;
                }
                if (now.area_index != area) {
                    api.join(&start, objects[i].pos);
                }
                rest(120);
                api.get_level_info(&info);
                generation = info.generation;
                break;
            }
        }
    }
    check(ripples == 0, "nenhum quadro ondula");
    printf("  %d quadros e %d portas ou buracos, %d tentativas\n", painting_count, doors, tries);
    check(exits == 0, "nenhum leva para fora");

    /* E andando ao acaso por toda parte */
    api.get_level_info(&info);
    uint32_t loaded = info.generation;
    int walks = 0;
    exits = 0;
    api.get_level_mesh(&mesh);
    float death = -1e9f; /* cair para fora da ilha e morrer, e nao sair */
    for (int i = 0; i < mesh.collision_count; i++) {
        if (mesh.collision[i].surface_type == 0x0A) {
            death = fmaxf(death, mesh.collision[i].pos[0][1] + 2100.0f);
        }
    }
    int falls = 0;
    for (int i = 0; i < 260 && exits == 0; i++) {
        const SM64CollisionTriangle *tri = &mesh.collision[(int) (chance() * mesh.collision_count) % mesh.collision_count];
        if (tri->normal[1] < 0.7f || tri->force == 0x5C1D) {
            continue;
        }
        float to[3];
        const float angle = chance() * 6.2831853f;
        for (int k = 0; k < 3; k++) {
            to[k] = (tri->pos[0][k] + tri->pos[1][k] + tri->pos[2][k]) / 3.0f;
        }
        const bool stayed = try_to_enter(to, angle, 10.0f, false, loaded);
        pad.stick_x = (int8_t) (sinf(angle) * 78.0f);
        pad.stick_y = (int8_t) (cosf(angle) * 78.0f);
        float lowest = mario_now.pos[1];
        SM64MarioSnapshot before = mario_now;
        for (int j = 0; j < 70 && stayed; j++) {
            pad.buttons = j % 20 < 6 ? SM64_BUTTON_A : 0;
            hold(1, 0);
            api.get_level_info(&info);
            if (info.generation != loaded) {
                break;
            }
            lowest = fminf(lowest, mario_now.pos[1]);
            before = mario_now;
        }
        walks++;
        api.get_level_info(&info);
        if (info.generation != loaded) {
            rest(60);
            api.get_location(&now);
            if (now.level_num == level && (now.area_index != area || now.entry_node != start.entry_node)) {
                /* Uma porta de dentro */
                enter_closed(level);
                api.get_level_info(&info);
                loaded = info.generation;
                if (info.area_index != area) {
                    break;
                }
                api.get_level_mesh(&mesh);
                continue;
            }
            /* Nos hacks uma placa pode ser uma passagem, e a regra devolve o Mario ao comeco */
            if (lowest < death || (before.action == 0x20001306 && now.level_num == level)) {
                falls++;
                enter_closed(level);
                api.get_level_info(&info);
                loaded = info.generation;
                api.get_level_mesh(&mesh);
                continue;
            }
            exits++;
            printf("  saiu andando de (%.0f %.0f %.0f), em (%.0f %.0f %.0f) com a acao %08X, para %d:%d:%02X\n", to[0], to[1], to[2],
                   before.pos[0], before.pos[1], before.pos[2], before.action, now.level_num, now.entry_area, now.entry_node);
        }
    }
    printf("  %d caminhadas, %d quedas\n", walks, falls);
    check(exits == 0 && walks > 0, "nem andando por ai");
}

/* place: 0 = o jardim, 1 a 3 = as areas do castelo */
static int test_closed(int place) {
    static SM64Progress progress;
    static const float upstairs[3] = { -1023.0f, 512.0f, -1074.0f }, basement[3] = { -1023.0f, -1074.0f, 922.0f };
    rest(60);
    if (place == 0) {
        enter_closed(LEVEL_CASTLE_GROUNDS);
        test_closed_area(LEVEL_CASTLE_GROUNDS, 1);
        return 0;
    }
    progress.flags = CASTLE_FLAGS;
    for (int i = 0; i < 15; i++) {
        progress.course_stars[i] = i == 8 ? 0x7E : 0x7F;
    }
    api.merge_progress(&progress);
    enter_closed(LEVEL_CASTLE);
    if (place == 1 || (place == 2 && check(use_door(upstairs, 1.0f, 2), "a porta de cima abre"))
        || (place == 3 && check(use_door(basement, -1.0f, 3), "a do porao abre"))) {
        test_closed_area(LEVEL_CASTLE, place);
    }
    return 0;
}

/* Quantos Goombas de um trio aparecem, estejam perto ou ainda por nascer */
static int count_trio(const float at[3], SM64ObjectSnapshot *last) {
    SM64ObjectSnapshot goomba;
    int count = 0;
    for (int i = 0; find_object("bhvGoomba", &goomba, i); i++) {
        const float away[3] = { goomba.pos[0], at[1], goomba.pos[2] };
        if (distance3(away, at) < 1800.0f) {
            *last = goomba;
            count++;
        }
    }
    return count;
}

/* Os inimigos que ja foram vencidos nao aparecem de longe; os outros, sim */
static int test_beaten(void) {
    SM64ObjectSnapshot trio, goomba;
    float home[3], place[3];
    if (!wait_playing(80)) {
        return 1;
    }
    go_to(9);
    memcpy(home, mario_now.pos, sizeof(home));
    if (!check(find_object("bhvGoombaTripletSpawner", &trio, 0), "a fase tem um trio de Goombas")) {
        return 1;
    }
    check(distance3(home, trio.pos) > 4000.0f && count_trio(trio.pos, &goomba) == 3, "os tres aparecem de longe");
    for (int beaten = 1; beaten <= 3; beaten++) {
        memcpy(place, trio.pos, sizeof(place));
        place[1] += 300.0f;
        api.place_mario(place);
        rest(20);
        for (int i = 0; i < 6 && count_trio(trio.pos, &goomba) > 3 - beaten; i++) {
            memcpy(place, goomba.pos, sizeof(place));
            place[1] += 220.0f;
            api.place_mario(place);
            rest(25);
        }
        const int near_ones = count_trio(trio.pos, &goomba);
        api.place_mario(home);
        rest(40);
        const int far_ones = count_trio(trio.pos, &goomba);
        printf("  vencidos %d: de perto %d, de longe %d\n", beaten, near_ones, far_ones);
        check(near_ones <= 3 - beaten && far_ones == near_ones, "de longe so aparecem os que faltam vencer");
    }
    return 0;
}

/* Quantos destes aparecem */
static int count_shown(const char *wanted) {
    SM64ObjectSnapshot object;
    int count = 0;
    for (int i = 0; find_object(wanted, &object, i); i++) {
        count += object.visible != 0;
    }
    return count;
}

/* O que se esconde sozinho quando o Mario se afasta continua a aparecer de longe */
static int test_far(void) {
    SM64ObjectSnapshot cannon, cloud;
    float home[3], place[3];
    if (!wait_playing(80)) {
        return 1;
    }
    go_to(9);
    memcpy(home, mario_now.pos, sizeof(home));
    int cannons = 0;
    while (find_object("bhvWaterBombCannon", &cannon, cannons)) {
        cannons++;
    }
    printf("\n%d canhoes de bolhas\n", cannons);
    check(cannons > 0 && count_shown("bhvWaterBombCannon") == cannons && count_shown("bhvCannonBarrelBubbles") == cannons,
          "todos aparecem no comeco da fase, com o cano");
    for (int i = 0; i < cannons; i++) {
        find_object("bhvWaterBombCannon", &cannon, i);
        memcpy(place, cannon.pos, sizeof(place));
        place[0] += 500.0f;
        place[1] += 300.0f;
        api.place_mario(place);
        rest(30);
        check(count_shown("bhvWaterBombCannon") == cannons && count_shown("bhvCannonBarrelBubbles") == cannons, "de perto de um, todos");
        bool always = true;
        api.place_mario(home);
        for (int frame = 0; frame < 60; frame++) {
            rest(1);
            always = always && count_shown("bhvWaterBombCannon") == cannons && count_shown("bhvCannonBarrelBubbles") == cannons;
        }
        check(always, "e nenhum some, nem por um quadro, quando o Mario se afasta");
    }
    go_to(36);
    check(find_object("bhvCloud", &cloud, 0) && distance3(mario_now.pos, cloud.pos) > 3000.0f, "a nuvem que sopra esta longe");
    printf("  partes dela: %d\n", count_shown("bhvCloudPart"));
    check(count_shown("bhvCloudPart") == 6, "e aparece inteira");
    static const struct { int level; const char *name; } others[] = {
        { 15, "bhvEnemyLakitu" }, { 13, "bhvEnemyLakitu" }, { 23, "bhvWhirlpool" },
    };
    for (int i = 0; i < 3; i++) {
        SM64ObjectSnapshot object;
        go_to(others[i].level);
        int count = 0;
        while (find_object(others[i].name, &object, count)) {
            count++;
        }
        printf("  fase %d: %d %s, %d visiveis\n", others[i].level, count, others[i].name, count_shown(others[i].name));
        check(count == count_shown(others[i].name), "todos visiveis de onde o Mario comeca");
    }
    return 0;
}

static int test_modern(bool captures, bool bosses, bool control, bool characters, int looks) {
    if (!wait_playing(80)) {
        return 1;
    }
    /* Onde o hack comeca pode ser ladeira ou ter cena de abertura */
    const char *level = getenv("SM64_TEST_LEVEL"), *wait = getenv("SM64_TEST_WAIT");
    if (level != NULL && *level) {
        go_to(atoi(level));
    }
    if (wait != NULL) {
        rest(atoi(wait));
    }
    memcpy(spot, mario_now.pos, sizeof(spot));
    if (looks) {
        test_looks(looks);
    } else if (characters) {
        test_characters();
    } else if (control) {
        test_control();
    } else if (bosses) {
        test_bosses();
    } else if (captures) {
        test_captures();
        test_disguises();
    } else {
        test_moves();
    }
    return 0;
}

static int test_original_boot(void) {
    SM64LevelInfo info, last = { 0 };
    SM64MarioSnapshot mario;
    int frame;
    bool reached = false;

    for (frame = 1; frame <= ORIGINAL_BOOT_MAX_FRAMES && !reached; frame++) {
        /* START passa pelo titulo; A escolhe o arquivo */
        SM64Input input = { 0, 0, 0, 0 };
        if (frame % 40 < 3) {
            input.buttons = SM64_BUTTON_START;
        } else if (frame % 40 >= 20 && frame % 40 < 23) {
            input.buttons = SM64_BUTTON_A;
        }
        api.set_input(&input);

        const int result = api.step_frame();
        if (result != SM64_BRIDGE_OK) {
            return fail_step(frame, result);
        }
        api.get_level_info(&info);
        if (info.generation != last.generation) {
            printf("frame %4d: fase %d, area %d\n", frame, info.level_num, info.area_index);
            last = info;
        }
        reached = info.level_num == LEVEL_CASTLE_GROUNDS
                  && api.get_mario_state(&mario) == SM64_BRIDGE_OK;
    }
    if (check(reached, "chegou ao Jardim do Castelo pelo boot original")) {
        printf("  frame %d, acao 0x%08X (0x04001301 = cutscene de introducao)\n", frame - 1,
               mario.action);
    }
    return 0;
}

/* A DLL que roda a propria ROM a recebe antes do init */
static bool load_rom(const char *path) {
    int32_t (*rom_load)(const uint8_t *, uint32_t) =
        (void *) GetProcAddress(GetModuleHandleA("libsm64_rom.dll"), "sm64_rom_load");
    FILE *file = fopen(path, "rb");
    if (rom_load == NULL || file == NULL) {
        printf("nao foi possivel abrir %s\n", path);
        return false;
    }
    fseek(file, 0, SEEK_END);
    const long size = ftell(file);
    rewind(file);
    uint8_t *data = malloc(size);
    const bool complete = data != NULL && fread(data, 1, size, file) == (size_t) size;
    fclose(file);
    const bool loaded = complete && rom_load(data, (uint32_t) size) == SM64_BRIDGE_OK;
    free(data);
    return check(loaded, "a ROM foi carregada");
}

int main(int argc, char **argv) {
    const bool warps = argc > 1 && strcmp(argv[1], "--warps") == 0;
    const bool join = argc > 1 && strcmp(argv[1], "--join") == 0;
    const bool rules = argc > 1 && strcmp(argv[1], "--rules") == 0;
    const bool moves = argc > 1 && strcmp(argv[1], "--moves") == 0;
    const bool control = argc > 1 && strcmp(argv[1], "--control") == 0;
    const int looks = argc > 2 && strcmp(argv[1], "--looks") == 0 ? atoi(argv[2]) : 0;
    const bool captures = argc > 1 && strcmp(argv[1], "--captures") == 0;
    const bool bosses = argc > 1 && strcmp(argv[1], "--bosses") == 0;
    const bool characters = argc > 1 && strcmp(argv[1], "--characters") == 0;
    const bool closed = argc > 1 && strcmp(argv[1], "--closed") == 0;
    const bool beaten = argc > 1 && strcmp(argv[1], "--beaten") == 0;
    const bool distant = argc > 1 && strcmp(argv[1], "--far") == 0;
    const bool original = argc > 1 && strcmp(argv[1], "--original") == 0;
    char save_dir[MAX_PATH];
    const char *rom = getenv("SM64_TEST_ROM"), *save = getenv("SM64_TEST_SAVE");

    setvbuf(stdout, NULL, _IONBF, 0);
    if (!load_api()
        || !path_beside_exe(save_dir, sizeof(save_dir), save != NULL ? save : original ? "save_original" : "save_test")) {
        return 1;
    }

    if (rom != NULL && !load_rom(rom)) {
        return 1;
    }

    printf("\nCiclo de vida\n");
    check(api.step_frame() == SM64_BRIDGE_ERR_NOT_INITIALIZED, "step antes do init e recusado");

    const SM64BridgeConfig config = {
        .skip_intro = !original,
        .save_dir = save_dir,
        .aspect_ratio = 16.0f / 9.0f,
    };
    const int result = api.init(&config);
    if (!check(result == SM64_BRIDGE_OK, "init")) {
        printf("  erro %d: %s\n", result, api.get_last_error());
        return 1;
    }
    check(api.init(&config) == SM64_BRIDGE_ERR_ALREADY_USED && api.get_last_error()[0] != '\0',
          "segundo init e recusado, com mensagem");

    if ((original ? test_original_boot() : beaten ? test_beaten() : distant ? test_far() : warps ? test_warps() : join ? test_join() : closed ? test_closed(argc > 2 ? atoi(argv[2]) : 0) : rules ? test_rules()
         : moves || captures || bosses || control || characters || looks ? test_modern(captures, bosses, control, characters, looks) : test_direct_boot()) != 0) {
        failures++;
    }

    api.shutdown();
    printf("\n");
    check(api.step_frame() == SM64_BRIDGE_ERR_NOT_INITIALIZED, "step depois do shutdown e recusado");

    printf("\nRESULTADO: %s", failures == 0 ? "PASSOU\n" : "FALHOU");
    if (failures != 0) {
        printf(" (%d)\n", failures);
    }
    return failures == 0 ? 0 : 1;
}
