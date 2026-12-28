#pragma once

#include <string>

#include "sm64_bridge.h"

#define SM64_CORE_FUNCTIONS(X) \
	X(get_api_version)         \
	X(init)                    \
	X(shutdown)                \
	X(step_frame)              \
	X(get_last_error)          \
	X(set_input)               \
	X(get_mario_state)         \
	X(get_camera_state)        \
	X(set_camera)              \
	X(set_pause_option)        \
	X(get_objects)             \
	X(get_behavior_name)       \
	X(get_draw_mesh)           \
	X(add_model_meshes)        \
	X(get_object_draws)        \
	X(get_object_shadows)      \
	X(get_paintings)           \
	X(get_water_boxes)         \
	X(get_ui_state)            \
	X(get_text)                \
	X(get_course_progress)     \
	X(get_progress)            \
	X(merge_progress)          \
	X(get_location)            \
	X(join)                    \
	X(step_aside)              \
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
	X(give_cap)                \
	X(set_moon_jump)           \
	X(warp)                    \
	X(place_mario)             \
	X(get_level_info)          \
	X(get_level_mesh)          \
	X(read_audio)              \
	X(play_sound)

// libsm64_core.dll or, for the hacks, libsm64_rom.dll, loaded at runtime. The core keeps all of its state in
// globals, so unloading the library is the only way to restart it from scratch.
class CoreLibrary {
	void *handle = nullptr;

public:
#define SM64_DECLARE(m_name) decltype(&sm64_bridge_##m_name) m_name = nullptr;
	SM64_CORE_FUNCTIONS(SM64_DECLARE)
#undef SM64_DECLARE
	// Only in libsm64_rom.dll, which runs the ROM it is given: to be called before init()
	int32_t (*load_rom)(const uint8_t *p_data, uint32_t p_size) = nullptr;
	// In place of get_progress() and merge_progress(): a hack may have more courses. The first returns the size
	int32_t (*get_rom_progress)(uint8_t *r_data, uint32_t p_capacity) = nullptr;
	int32_t (*merge_rom_progress)(const uint8_t *p_data, uint32_t p_size) = nullptr;

	CoreLibrary() = default;
	CoreLibrary(const CoreLibrary &) = delete;
	CoreLibrary &operator=(const CoreLibrary &) = delete;
	~CoreLibrary() { unload(); }

	bool is_loaded() const { return handle != nullptr; }
	// On failure returns false and describes the reason in r_error.
	bool load(const std::wstring &p_path, std::string &r_error);
	void unload();
};

// The core opens files with fopen(), which takes paths in the ANSI code page.
// p_directory must exist. Returns false if there is no way to represent it.
bool path_to_ansi(const std::wstring &p_directory, std::string &r_path);
