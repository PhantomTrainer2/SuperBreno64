#pragma once

#include <vector>

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/audio_stream_generator_playback.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/typed_array.hpp>

#include "core_library.h"

// Runs the SM64 core and converts its state to Godot: meters, radians and
// interpolation between the last two 30 Hz ticks. No gameplay logic here.
class SM64Runtime : public godot::Node {
	GDCLASS(SM64Runtime, godot::Node)

public:
	enum Button {
		BUTTON_A = SM64_BUTTON_A,
		BUTTON_B = SM64_BUTTON_B,
		BUTTON_Z = SM64_BUTTON_Z,
		BUTTON_START = SM64_BUTTON_START,
		BUTTON_L = SM64_BUTTON_L,
		BUTTON_R = SM64_BUTTON_R,
		BUTTON_C_UP = SM64_BUTTON_C_UP,
		BUTTON_C_DOWN = SM64_BUTTON_C_DOWN,
		BUTTON_C_LEFT = SM64_BUTTON_C_LEFT,
		BUTTON_C_RIGHT = SM64_BUTTON_C_RIGHT,
	};

	// Buttons the N64 does not have, in p_extra of set_input()
	enum {
		EXTRA_THROW_UP = SM64_EXTRA_THROW_UP,
		EXTRA_THROW_DOWN = SM64_EXTRA_THROW_DOWN,
		EXTRA_PUNCH = SM64_EXTRA_PUNCH,
	};

	enum MaterialFlag {
		MATERIAL_TEXTURED = SM64_MATERIAL_TEXTURED,
		MATERIAL_LIT = SM64_MATERIAL_LIT,
		MATERIAL_CULL_BACK = SM64_MATERIAL_CULL_BACK,
		MATERIAL_TEXTURE_GEN = SM64_MATERIAL_TEXTURE_GEN,
		MATERIAL_TEXTURE_ALPHA = SM64_MATERIAL_TEXTURE_ALPHA,
	};

	enum Background {
		BACKGROUND_NONE = SM64_BACKGROUND_NONE,
		BACKGROUND_COLOR = SM64_BACKGROUND_COLOR,
		BACKGROUND_SKYBOX = SM64_BACKGROUND_SKYBOX,
	};

	enum Menu {
		MENU_NONE = SM64_MENU_NONE,
		MENU_PAUSE_COURSE = SM64_MENU_PAUSE_COURSE,
		MENU_PAUSE_CASTLE = SM64_MENU_PAUSE_CASTLE,
		MENU_COURSE_COMPLETE = SM64_MENU_COURSE_COMPLETE,
		MENU_SAVE = SM64_MENU_SAVE,
		MENU_STAR_SELECT = SM64_MENU_STAR_SELECT,
	};

	enum TextKind {
		TEXT_DIALOG_PAGE = SM64_TEXT_DIALOG_PAGE,
		TEXT_COURSE = SM64_TEXT_COURSE,
		TEXT_ACT = SM64_TEXT_ACT,
		TEXT_MENU = SM64_TEXT_MENU,
	};

	// What the object classifier may return besides a batch
	enum {
		OBJECT_ORIGINAL = -1, // Drawn with the parts the game draws
		OBJECT_HIDDEN = -2,
	};

	// Matches between players
	enum {
		ENTRY_AREA = SM64_ENTRY_AREA,
		ENTRY_NODE = SM64_ENTRY_NODE,
		ENTRY_NODE_CASTLE = SM64_ENTRY_NODE_CASTLE,
		ENTRY_NODE_GROUNDS = SM64_ENTRY_NODE_GROUNDS,
		STAR_ANY = SM64_STAR_ANY,
		STAR_NONE = SM64_STAR_NONE,
		FATAL_DAMAGE = SM64_FATAL_DAMAGE,
		RULE_FIGHT = SM64_RULE_FIGHT,
		RULE_TOUCH = SM64_RULE_TOUCH,
		RULE_SAFE = SM64_RULE_SAFE,
		RULE_SPECTATE = SM64_RULE_SPECTATE,
		RULE_SKIP_SAVE = SM64_RULE_SKIP_SAVE,
		RULE_HUNT = SM64_RULE_HUNT,
		RULE_CAP_BOUNCE = SM64_RULE_CAP_BOUNCE,
		RULE_NO_COINS = SM64_RULE_NO_COINS,
		RULE_CLOSED = SM64_RULE_CLOSED,
		CAP_WING = SM64_CAP_WING,
		CAP_METAL = SM64_CAP_METAL,
		CAP_VANISH = SM64_CAP_VANISH,
	};

	~SM64Runtime() override;

	bool init_core(bool p_skip_intro, const godot::String &p_save_dir, float p_aspect_ratio);
	void shutdown_core();
	bool is_running() const { return running; }
	godot::String get_last_error() const { return last_error; }

	// Where libsm64_core.dll is. It may not exist yet: init_core() then fails, and
	// is_setup_complete() says so without printing an error.
	void set_core_path(const godot::String &p_path) { core_path = p_path; }
	godot::String get_core_path() const { return core_path; }
	bool is_setup_complete();
	// The ROM to run, when the library is the one that runs them
	void set_rom_path(const godot::String &p_path) { rom_path = p_path; }
	godot::String get_rom_path() const { return rom_path; }
	// The bytes of a ROM in the order of the console, or none if the file is not one
	static godot::PackedByteArray read_rom(const godot::String &p_path);
	// Why the library cannot run the ROM, or an empty string
	static godot::String find_rom_problem(const godot::String &p_library_path, const godot::String &p_rom_path);
	// The ROM with the .bps or .ips patch on it, or what went wrong
	static godot::Variant apply_patch(const godot::PackedByteArray &p_rom, const godot::String &p_patch_path);

	void set_input(const godot::Vector2 &p_stick, int p_buttons, int p_extra);
	bool step_frame();

	bool has_mario() const { return mario[1].valid; }
	godot::Dictionary get_mario() const { return mario_to_dictionary(mario[1]); }
	godot::Dictionary get_previous_mario() const { return mario_to_dictionary(mario[0]); }
	godot::Transform3D get_mario_transform(float p_fraction) const;

	bool has_camera() const { return camera[1].valid; }
	godot::Transform3D get_camera_transform(float p_fraction) const;
	float get_camera_fov(float p_fraction) const;
	bool is_camera_free() const { return camera[1].free; }
	bool is_first_person() const { return camera[1].first_person; }
	void set_camera(bool p_modern, const godot::Vector2 &p_look, bool p_recenter);

	godot::Dictionary get_level_info() const;
	int get_visible_room() const { return level.visible_room; }
	int64_t get_visible_parts() const { return level.visible_parts; }
	bool is_room_visible(int p_room) const;
	godot::Dictionary get_area_geometry();
	godot::Dictionary get_part_geometry(int p_mesh_id);
	int add_model_parts();
	godot::Array get_paintings();
	godot::Array get_water_boxes();

	void set_object_classifier(const godot::Callable &p_classifier);
	void set_part_factory(const godot::Callable &p_factory);
	void set_shadow_multimesh(const godot::RID &p_multimesh);
	int add_object_batch(const godot::RID &p_multimesh, bool p_colors);
	void clear_object_batches();
	void update_object_batches(float p_fraction);
	godot::Array get_batch_objects(int p_batch, float p_fraction) const;
	int get_object_count() const { return static_cast<int>(objects.size()); }
	godot::Array get_objects() const;

	godot::Dictionary get_ui_state();
	bool set_pause_option(int p_selection, int p_camera_option);
	godot::String get_text(int p_kind, int p_index);
	godot::Vector2i get_course_progress(int p_course);
	bool warp(int p_level, int p_area, int p_node);
	godot::PackedByteArray get_progress();
	bool merge_progress(const godot::PackedByteArray &p_progress);
	godot::Dictionary get_location();
	bool join(const godot::Dictionary &p_location, const godot::Vector3 &p_position);
	bool place_mario(const godot::Vector3 &p_position);
	bool step_aside(int p_side);
	bool set_rules(const godot::Dictionary &p_rules);
	void set_rivals(const godot::PackedInt32Array &p_ids, const godot::PackedVector3Array &p_positions);
	godot::Dictionary take_hits();
	bool receive_hit(const godot::Vector3 &p_from, int p_damage);
	godot::PackedInt32Array take_cap_hits();
	bool receive_cap();
	bool give_cap(int p_cap);
	bool set_movement(bool p_modern);
	bool set_character(int p_character);
	bool set_own_voice(bool p_own);
	// What the player said in the last ticks: SOUND_MARIO_* or SM64_VOICE_*
	godot::PackedInt64Array take_voices();
	// Where the thrown cap is; empty while Mario wears it
	godot::Dictionary get_thrown_cap(float p_fraction) const;
	godot::Dictionary find_look(float p_max_distance);
	godot::Dictionary get_capture();
	bool set_puppets(const godot::Array &p_puppets);
	void set_view(bool p_elsewhere, const godot::Vector3 &p_position);
	void set_moon_jump(bool p_enabled);
	bool has_quit() const { return quit; }

	int push_audio(const godot::Ref<godot::AudioStreamGeneratorPlayback> &p_playback);
	void discard_audio();
	void play_sound(int64_t p_sound);

protected:
	static void _bind_methods();

private:
	struct Pose {
		godot::Vector3 position;
		godot::Quaternion rotation;
		godot::Vector3 scale;
	};

	struct MarioTick {
		SM64MarioSnapshot state = {};
		Pose pose;
		bool valid = false;
	};

	struct CameraTick {
		godot::Vector3 position;
		godot::Vector3 focus;
		float fov = 45.0f;
		float roll = 0.0f;
		bool free = false; // The modern camera, moved by the player
		bool first_person = false;
		bool valid = false;
	};

	struct CapTick {
		SM64CapSnapshot state = {};
		godot::Vector3 position;
	};

	struct ObjectState {
		Pose previous;
		Pose current;
		uint32_t slot = 0;
		uint32_t behavior_hash = 0;
		int32_t model_id = -1;
		int32_t action = 0;
		int32_t anim_id = -1;
		int32_t anim_frame = 0;
		uint32_t params = 0;
		int batch = OBJECT_HIDDEN;
		bool visible = false;
		bool held = false;
		bool still = false; // Same pose as in the previous tick
		godot::Vector3 hand; // Where it is held
	};

	// A part of an object, as the game drew it
	struct Part {
		godot::Transform3D previous;
		godot::Transform3D current;
		uint32_t slot = 0;
		int32_t mesh_id = -1;
		int batch = -1;
		float alpha = 1.0f;
		bool drawn = false; // False for parts kept on screen after the game culled them
	};

	struct Shadow {
		godot::Vector3 previous;
		SM64ObjectShadow state;
	};

	struct ObjectBatch {
		godot::RID multimesh;
		godot::PackedFloat32Array buffer;
		int capacity = 0;
		int count = 0;
		bool colors = false;
	};

	godot::String core_path = "res://bin/libsm64_core.dll";
	godot::String rom_path;
	CoreLibrary core;
	bool running = false;
	bool quit = false;
	godot::String last_error;

	// [0] is the previous tick, [1] the current one
	MarioTick mario[2];
	CameraTick camera[2];
	CapTick cap[2];
	SM64LevelInfo level = {};

	std::vector<SM64ObjectSnapshot> object_snapshots;
	std::vector<ObjectState> objects;
	std::vector<int> object_by_slot;
	std::vector<ObjectBatch> batches;
	std::vector<SM64ObjectDraw> draw_snapshots;
	std::vector<Part> parts;
	std::vector<int> part_batches; // By mesh id
	std::vector<Shadow> shadows;
	ObjectBatch shadow_batch;
	godot::Callable classifier;
	godot::Callable part_factory;
	godot::HashMap<uint64_t, int> batch_cache;

	bool fail(const godot::String &p_message);
	void reset_state();
	void read_tick(bool p_area_changed);
	void read_objects(bool p_area_changed);
	void hold(ObjectState &r_object, const SM64ObjectSnapshot &p_snapshot, const godot::Vector3 &p_hand);
	void read_parts(bool p_area_changed);
	int held_slot = -1; // What Mario holds, to interpolate it between ticks
	Pose held_pose;
	void read_shadows(bool p_area_changed);
	int get_part_batch(const SM64ObjectDraw &p_draw, uint32_t p_behavior_hash);
	const ObjectState *find_object(uint32_t p_slot) const;
	static void upload(ObjectBatch &p_batch, int p_count);
	static void reserve(ObjectBatch &p_batch, int p_count);
	int classify(const SM64ObjectSnapshot &p_object);
	static godot::Dictionary geometry_to_dictionary(const SM64LevelMesh &p_mesh, bool p_close_seams = false);

	static Pose blend(const Pose &p_from, const Pose &p_to, float p_fraction);
	static godot::Dictionary mario_to_dictionary(const MarioTick &p_tick);
};

VARIANT_ENUM_CAST(SM64Runtime::Button);
VARIANT_ENUM_CAST(SM64Runtime::MaterialFlag);
VARIANT_ENUM_CAST(SM64Runtime::Background);
VARIANT_ENUM_CAST(SM64Runtime::Menu);
VARIANT_ENUM_CAST(SM64Runtime::TextKind);
