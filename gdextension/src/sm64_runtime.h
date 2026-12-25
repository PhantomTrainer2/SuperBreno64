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

	~SM64Runtime() override;

	bool init_core(bool p_skip_intro, const godot::String &p_save_dir, float p_aspect_ratio);
	void shutdown_core();
	bool is_running() const { return running; }
	godot::String get_last_error() const { return last_error; }

	void set_input(const godot::Vector2 &p_stick, int p_buttons);
	bool step_frame();

	bool has_mario() const { return mario[1].valid; }
	godot::Dictionary get_mario() const { return mario_to_dictionary(mario[1]); }
	godot::Dictionary get_previous_mario() const { return mario_to_dictionary(mario[0]); }
	godot::Transform3D get_mario_transform(float p_fraction) const;

	bool has_camera() const { return camera[1].valid; }
	godot::Transform3D get_camera_transform(float p_fraction) const;
	float get_camera_fov(float p_fraction) const;

	godot::Dictionary get_level_info() const;
	int get_visible_room() const { return level.visible_room; }
	godot::Dictionary get_area_geometry();
	godot::Dictionary get_model_geometry(int p_model_id);
	godot::Array get_water_boxes();

	void set_object_classifier(const godot::Callable &p_classifier);
	int add_object_batch(const godot::RID &p_multimesh);
	void clear_object_batches();
	void update_object_batches(float p_fraction);
	godot::Array get_batch_objects(int p_batch, float p_fraction) const;
	int get_object_count() const { return static_cast<int>(objects.size()); }
	godot::Array get_objects() const;

	int get_menu_mode();
	godot::String get_dialog_text();

	int push_audio(const godot::Ref<godot::AudioStreamGeneratorPlayback> &p_playback);
	void discard_audio();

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
		bool valid = false;
	};

	struct ObjectState {
		Pose previous;
		Pose current;
		uint32_t slot = 0;
		uint32_t behavior_hash = 0;
		int32_t model_id = -1;
		int32_t action = 0;
		int batch = -1;
		bool visible = false;
	};

	struct ObjectBatch {
		godot::RID multimesh;
		godot::PackedFloat32Array buffer;
		int capacity = 0;
		int count = 0;
	};

	CoreLibrary core;
	bool running = false;
	godot::String last_error;

	// [0] is the previous tick, [1] the current one
	MarioTick mario[2];
	CameraTick camera[2];
	SM64LevelInfo level = {};

	std::vector<SM64ObjectSnapshot> object_snapshots;
	std::vector<ObjectState> objects;
	std::vector<int> object_by_slot;
	std::vector<ObjectBatch> batches;
	godot::Callable classifier;
	godot::HashMap<uint64_t, int> batch_cache;

	bool fail(const godot::String &p_message);
	void reset_state();
	void read_tick(bool p_area_changed);
	void read_objects(bool p_area_changed);
	int classify(const SM64ObjectSnapshot &p_object);
	static godot::Dictionary geometry_to_dictionary(const SM64LevelMesh &p_mesh);

	static Pose blend(const Pose &p_from, const Pose &p_to, float p_fraction);
	static godot::Dictionary mario_to_dictionary(const MarioTick &p_tick);
};

VARIANT_ENUM_CAST(SM64Runtime::Button);
VARIANT_ENUM_CAST(SM64Runtime::MaterialFlag);
VARIANT_ENUM_CAST(SM64Runtime::Background);
