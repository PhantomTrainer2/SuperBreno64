#include "sm64_runtime.h"

#include <algorithm>
#include <array>
#include <map>
#include <utility>
#include <vector>

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>

#include "rom_file.h"
#include "texture_decoder.h"

using namespace godot;

namespace {

constexpr float SCALE = 0.01f; // SM64 units to meters
constexpr float ANGLE = static_cast<float>(Math::TAU) / 65536.0f;

// Anything that moves more than this in a tick was teleported, not moved. The
// fastest legitimate movement in the game is around 2 meters per tick.
constexpr float TELEPORT_DISTANCE = 5.0f;
// From the hands of the SM64 Mario to those of the Odyssey one
const Vector3 HELD_OFFSET(0.0f, -0.3f, 0.12f);
constexpr float SNAP_ANGLE = 1.8f; // radians in one tick
constexpr float CAMERA_CUT_DISTANCE = 8.0f;
constexpr float CAMERA_CUT_COS = 0.5f; // 60 degrees


Vector3 to_vector(const float *p_v) {
	return Vector3(p_v[0], p_v[1], p_v[2]) * SCALE;
}

// Same order as mtxf_rotate_zxy_and_translate(). Both engines are right-handed
// and Y-up, so angles keep their sign.
Quaternion to_rotation(const int16_t *p_angles) {
	return Basis::from_euler(Vector3(p_angles[0], p_angles[1], p_angles[2]) * ANGLE, EULER_ORDER_YXZ)
			.get_rotation_quaternion();
}

// In these the SM64 turns the model around because its animation turns it back
// (gfx.angle[1] += 0x8000). The Odyssey ones start from where Mario is going.
bool is_turned_around(const SM64MarioSnapshot &p_state) {
	constexpr uint32_t ACT_FINISH_TURNING_AROUND = 0x00000444;
	return p_state.action == ACT_FINISH_TURNING_AROUND || p_state.anim_id == 190 || p_state.anim_id == 191; // SLIDEFLIP
}

Quaternion to_mario_rotation(const SM64MarioSnapshot &p_state) {
	constexpr uint32_t ACT_GROUND_POUND = 0x008008A9;
	if (p_state.action == ACT_GROUND_POUND) {
		// The game only updates the angle of the model when he starts to fall. Until then it
		// keeps the one of the last jump, turned around if that was a side flip
		const int16_t angles[3] = { 0, p_state.face_angle[1], 0 };
		return to_rotation(angles);
	}
	const Vector3 up(p_state.up[0], p_state.up[1], p_state.up[2]);
	const float yaw = p_state.gfx_angle[1] * ANGLE + (is_turned_around(p_state) ? static_cast<float>(Math::PI) : 0.0f);
	if (up.y > 0.9999f) {
		return to_rotation(p_state.gfx_angle) * Quaternion(Vector3(0, 1, 0), yaw - p_state.gfx_angle[1] * ANGLE);
	}
	// Same as mtxf_align_terrain_triangle()
	const Vector3 side = up.cross(Vector3(Math::sin(yaw), 0.0f, Math::cos(yaw))).normalized();
	return Basis(side, up, side.cross(up)).get_rotation_quaternion();
}

std::wstring to_wide(const String &p_path) {
	const Char16String utf16 = p_path.replace("/", "\\").utf16();
	return std::wstring(reinterpret_cast<const wchar_t *>(utf16.get_data()));
}

Transform3D to_transform(const float p_matrix[4][3]) {
	return Transform3D(Basis(Vector3(p_matrix[0][0], p_matrix[0][1], p_matrix[0][2]),
							   Vector3(p_matrix[1][0], p_matrix[1][1], p_matrix[1][2]),
							   Vector3(p_matrix[2][0], p_matrix[2][1], p_matrix[2][2])),
			to_vector(p_matrix[3]));
}

float *write_transform(float *p_out, const Transform3D &p_transform) {
	for (int row = 0; row < 3; row++) {
		*p_out++ = p_transform.basis.rows[row].x;
		*p_out++ = p_transform.basis.rows[row].y;
		*p_out++ = p_transform.basis.rows[row].z;
		*p_out++ = p_transform.origin[row];
	}
	return p_out;
}

// Parts may be sheared by their parents, so there is no rotation to slerp. The
// angle between two ticks is small enough for this not to be visible.
Transform3D blend_matrix(const Transform3D &p_from, const Transform3D &p_to, float p_fraction) {
	Transform3D result;
	for (int row = 0; row < 3; row++) {
		result.basis.rows[row] = p_from.basis.rows[row].lerp(p_to.basis.rows[row], p_fraction);
	}
	result.origin = p_from.origin.lerp(p_to.origin, p_fraction);
	return result;
}

} // namespace

SM64Runtime::~SM64Runtime() {
	core.unload();
}

bool SM64Runtime::fail(const String &p_message) {
	last_error = p_message;
	running = false;
	ERR_PRINT("SM64Runtime: " + p_message);
	return false;
}

void SM64Runtime::reset_state() {
	running = false;
	quit = false;
	mario[0] = mario[1] = MarioTick();
	camera[0] = camera[1] = CameraTick();
	cap[0] = cap[1] = CapTick();
	level = {};
	level.area_index = -1;
	objects.clear();
	object_by_slot.clear();
	parts.clear();
	part_batches.clear();
	shadows.clear();
}

// Lifecycle

bool SM64Runtime::init_core(bool p_skip_intro, const String &p_save_dir, float p_aspect_ratio) {
	shutdown_core();
	last_error = String();

	ProjectSettings *settings = ProjectSettings::get_singleton();
	const String library_path = settings->globalize_path(core_path);
	std::string error;
	if (!core.load(to_wide(library_path), error)) {
		return fail(vformat("nao foi possivel carregar '%s': %s", library_path, String::utf8(error.c_str())));
	}

	if (core.load_rom != nullptr) {
		const PackedByteArray rom = read_rom(rom_path);
		if (rom.is_empty() || core.load_rom(rom.ptr(), rom.size()) != SM64_BRIDGE_OK) {
			const String message = rom.is_empty() ? vformat("a ROM '%s' nao abre", rom_path) : String::utf8(core.get_last_error());
			core.unload();
			return fail(message);
		}
	}

	const String save_dir = settings->globalize_path(p_save_dir);
	std::string ansi_save_dir;
	if (!path_to_ansi(to_wide(save_dir), ansi_save_dir)) {
		core.unload();
		return fail(vformat("a pasta de save '%s' nao existe ou tem caracteres nao suportados", save_dir));
	}

	SM64BridgeConfig config = {};
	config.skip_intro = p_skip_intro;
	config.save_dir = ansi_save_dir.c_str();
	config.aspect_ratio = p_aspect_ratio;
	if (core.init(&config) != SM64_BRIDGE_OK) {
		const String message = String::utf8(core.get_last_error());
		core.unload();
		return fail(message);
	}
	running = true;
	return true;
}

static std::vector<uint8_t> read_file(const String &p_path) {
	const PackedByteArray bytes = FileAccess::get_file_as_bytes(p_path);
	return std::vector<uint8_t>(bytes.ptr(), bytes.ptr() + bytes.size());
}

static PackedByteArray to_bytes(const std::vector<uint8_t> &p_data) {
	PackedByteArray bytes;
	bytes.resize(p_data.size());
	std::copy(p_data.begin(), p_data.end(), bytes.ptrw());
	return bytes;
}

PackedByteArray SM64Runtime::read_rom(const String &p_path) {
	std::vector<uint8_t> rom = read_file(p_path);
	return rom_normalize(rom) ? to_bytes(rom) : PackedByteArray();
}

String SM64Runtime::find_rom_problem(const String &p_library_path, const String &p_rom_path) {
	const PackedByteArray rom = read_rom(p_rom_path);
	if (rom.is_empty()) {
		return String::utf8("o arquivo não é uma ROM do Nintendo 64");
	}
	CoreLibrary probe;
	std::string error;
	if (!probe.load(to_wide(ProjectSettings::get_singleton()->globalize_path(p_library_path)), error)) {
		return String::utf8(error.c_str());
	}
	if (probe.load_rom == nullptr) {
		return String::utf8("a biblioteca não roda ROMs");
	}
	return probe.load_rom(rom.ptr(), rom.size()) == SM64_BRIDGE_OK ? String() : String::utf8(probe.get_last_error());
}

Variant SM64Runtime::apply_patch(const PackedByteArray &p_rom, const String &p_patch_path) {
	const std::vector<uint8_t> rom(p_rom.ptr(), p_rom.ptr() + p_rom.size());
	std::vector<uint8_t> patched;
	std::string error;
	if (!rom_apply_patch(rom, read_file(p_patch_path), patched, error)) {
		return String::utf8(error.c_str());
	}
	return rom_normalize(patched) ? Variant(to_bytes(patched)) : Variant(String::utf8("o resultado não é uma ROM"));
}

bool SM64Runtime::is_setup_complete() {
	if (core.is_loaded()) {
		return true;
	}
	std::string error;
	CoreLibrary probe; // Checks the version too: an old DLL has to be rebuilt
	const bool usable = probe.load(to_wide(ProjectSettings::get_singleton()->globalize_path(core_path)), error);
	probe.unload();
	return usable;
}

void SM64Runtime::shutdown_core() {
	reset_state();
	core.unload();
	batch_cache.clear();
}

void SM64Runtime::set_input(const Vector2 &p_stick, int p_buttons, int p_extra) {
	if (!running) {
		return;
	}
	const Vector2 stick = p_stick.limit_length(1.0f) * 80.0f;
	SM64Input input = {};
	input.stick_x = static_cast<int8_t>(Math::round(stick.x));
	input.stick_y = static_cast<int8_t>(Math::round(stick.y));
	input.buttons = static_cast<uint16_t>(p_buttons);
	input.extra = static_cast<uint16_t>(p_extra);
	core.set_input(&input);
}

bool SM64Runtime::step_frame() {
	if (!running) {
		return false;
	}
	const int32_t result = core.step_frame();
	if (result != SM64_BRIDGE_OK) {
		quit = result == SM64_BRIDGE_ERR_EXIT_REQUESTED;
		return fail(String::utf8(core.get_last_error()));
	}

	const uint32_t generation = level.generation;
	core.get_level_info(&level);
	const bool area_changed = level.generation != generation;
	if (area_changed) {
		// Model ids mean something else in every level. The listeners must drop
		// what they built from them before the objects are classified again.
		batch_cache.clear();
		part_batches.clear();
		parts.clear();
		emit_signal("area_changed", level.level_num, level.area_index);
	}
	read_tick(area_changed);
	return true;
}

// Snapshots

void SM64Runtime::read_tick(bool p_area_changed) {
	mario[0] = mario[1];
	MarioTick &m = mario[1];
	m.valid = core.get_mario_state(&m.state) == SM64_BRIDGE_OK;
	m.pose.position = to_vector(m.state.gfx_pos);
	m.pose.rotation = m.valid ? to_mario_rotation(m.state) : Quaternion();
	m.pose.scale = Vector3(1, 1, 1);
	if (p_area_changed || !mario[0].valid ||
			mario[0].pose.position.distance_to(m.pose.position) > TELEPORT_DISTANCE) {
		mario[0].pose = m.pose;
	} else if (mario[0].pose.rotation.angle_to(m.pose.rotation) > SNAP_ANGLE) {
		// He faces the other way at once, and the animation shows him turning
		mario[0].pose.rotation = m.pose.rotation;
	}

	camera[0] = camera[1];
	CameraTick &c = camera[1];
	SM64CameraSnapshot snapshot;
	c.valid = core.get_camera_state(&snapshot) == SM64_BRIDGE_OK;
	if (c.valid) {
		c.position = to_vector(snapshot.pos);
		c.focus = to_vector(snapshot.focus);
		c.fov = snapshot.fov;
		c.roll = snapshot.roll * ANGLE;
		c.free = snapshot.flags & SM64_CAMERA_FREE;
		c.first_person = snapshot.flags & SM64_CAMERA_FIRST_PERSON;
		const Vector3 direction = c.position.direction_to(c.focus);
		const Vector3 previous_direction = camera[0].position.direction_to(camera[0].focus);
		if (p_area_changed || !camera[0].valid ||
				camera[0].position.distance_to(c.position) > CAMERA_CUT_DISTANCE ||
				direction.dot(previous_direction) < CAMERA_CUT_COS) {
			camera[0] = c;
		}
	}

	cap[0] = cap[1];
	core.get_cap_state(&cap[1].state);
	cap[1].position = to_vector(cap[1].state.pos);
	if (p_area_changed || cap[0].state.state == SM64_CAP_WORN ||
			cap[0].position.distance_to(cap[1].position) > TELEPORT_DISTANCE) {
		cap[0] = cap[1];
	}

	read_objects(p_area_changed);
	read_parts(p_area_changed);
	read_shadows(p_area_changed);
}

int SM64Runtime::classify(const SM64ObjectSnapshot &p_object) {
	const bool animated = p_object.anim_id >= 0;
	const uint64_t key = (static_cast<uint64_t>(p_object.behavior_hash) << 32) |
			(static_cast<uint32_t>(p_object.model_id) << 1) | (animated ? 1 : 0);
	if (const int *cached = batch_cache.getptr(key)) {
		return *cached;
	}
	const char *name = core.get_behavior_name(p_object.behavior_hash);
	const int batch = classifier.is_valid()
			? static_cast<int>(classifier.call(StringName(name ? name : ""), p_object.model_id, animated))
			: OBJECT_ORIGINAL;
	batch_cache[key] = batch;
	return batch;
}

void SM64Runtime::read_objects(bool p_area_changed) {
	int count = core.get_objects(object_snapshots.data(), static_cast<int>(object_snapshots.size()));
	if (count > static_cast<int>(object_snapshots.size())) {
		object_snapshots.resize(count);
		count = core.get_objects(object_snapshots.data(), count);
	}
	count = std::max(count, 0);

	std::vector<ObjectState> previous;
	previous.swap(objects);
	objects.reserve(count);

	std::vector<int> slots;
	for (int i = 0; i < count; i++) {
		const SM64ObjectSnapshot &snapshot = object_snapshots[i];
		ObjectState object;
		object.slot = snapshot.id;
		object.behavior_hash = snapshot.behavior_hash;
		object.model_id = snapshot.model_id;
		object.action = snapshot.action;
		object.anim_id = snapshot.anim_id;
		object.anim_frame = snapshot.anim_frame;
		object.params = snapshot.beh_params;
		object.visible = snapshot.visible != 0 && snapshot.model_id > 0;
		object.batch = object.visible ? classify(snapshot) : OBJECT_HIDDEN;
		object.current.position = to_vector(snapshot.pos);
		object.current.rotation = to_rotation(snapshot.rot);
		object.current.scale = Vector3(snapshot.scale[0], snapshot.scale[1], snapshot.scale[2]);
		object.previous = object.current;

		// Slots are reused, so the same slot is only the same object if nothing
		// about it jumped. Hidden objects may be parked anywhere.
		if (!p_area_changed && object.slot < object_by_slot.size() && object_by_slot[object.slot] >= 0) {
			const ObjectState &old = previous[object_by_slot[object.slot]];
			if (old.behavior_hash == object.behavior_hash && old.visible && object.visible &&
					old.current.position.distance_to(object.current.position) < TELEPORT_DISTANCE) {
				object.previous = old.current;
				object.still = old.current.position == object.current.position &&
						old.current.rotation == object.current.rotation && old.current.scale == object.current.scale;
			}
		}
		if (object.slot >= slots.size()) {
			slots.resize(object.slot + 1, -1);
		}
		slots[object.slot] = i;
		objects.push_back(object);
	}
	object_by_slot.swap(slots);
}

const SM64Runtime::ObjectState *SM64Runtime::find_object(uint32_t p_slot) const {
	return p_slot < object_by_slot.size() && object_by_slot[p_slot] >= 0 ? &objects[object_by_slot[p_slot]] : nullptr;
}

int SM64Runtime::get_part_batch(const SM64ObjectDraw &p_draw, uint32_t p_behavior_hash) {
	const size_t id = p_draw.mesh_id;
	if (id >= part_batches.size()) {
		part_batches.resize(id + 1, -2);
	}
	if (part_batches[id] == -2) {
		const char *name = core.get_behavior_name(p_behavior_hash);
		// -2 again: the factory is busy, and gets another chance next tick
		part_batches[id] = part_factory.is_valid()
				? static_cast<int>(part_factory.call(p_draw.mesh_id, (p_draw.flags & SM64_DRAW_BILLBOARD) != 0,
						  StringName(name ? name : "")))
				: -1;
	}
	return part_batches[id];
}

// The object itself is hidden while Mario holds it; it shows up in his hands,
// facing the way he does.
void SM64Runtime::hold(ObjectState &r_object, const SM64ObjectSnapshot &p_snapshot, const Vector3 &p_hand) {
	r_object.held = true;
	r_object.batch = classify(p_snapshot);
	r_object.current.rotation = mario[1].pose.rotation;
	r_object.current.position = p_hand + Basis(mario[1].pose.rotation).xform(HELD_OFFSET);
	r_object.hand = r_object.current.position;
	const bool same = held_slot == static_cast<int>(r_object.slot) &&
			held_pose.position.distance_to(r_object.current.position) < TELEPORT_DISTANCE;
	r_object.previous = same ? held_pose : r_object.current;
	held_pose = r_object.current;
	held_slot = static_cast<int>(r_object.slot);
}

void SM64Runtime::read_parts(bool p_area_changed) {
	int count = core.get_object_draws(draw_snapshots.data(), static_cast<int>(draw_snapshots.size()));
	if (count > static_cast<int>(draw_snapshots.size())) {
		draw_snapshots.resize(count);
		count = core.get_object_draws(draw_snapshots.data(), count);
	}
	std::vector<Part> previous;
	previous.swap(parts);
	if (p_area_changed) {
		previous.clear();
		return; // Drawn before the change
	}

	// The parts of an object are together, in the same order every tick
	std::vector<std::pair<int, int>> ranges(object_by_slot.size(), { 0, 0 });
	for (int i = 0; i < static_cast<int>(previous.size()); i++) {
		if (previous[i].slot < ranges.size()) {
			auto &range = ranges[previous[i].slot];
			if (range.second == 0) {
				range.first = i;
			}
			range.second = i + 1;
		}
	}
	std::vector<bool> drawn(object_by_slot.size(), false);
	std::vector<bool> matched(previous.size(), false);

	for (int i = 0; i < count; i++) {
		const SM64ObjectDraw &draw = draw_snapshots[i];
		const ObjectState *object = find_object(draw.object_id);
		if (object == nullptr) {
			continue;
		}
		if (draw.flags & SM64_DRAW_HELD) {
			ObjectState &held = objects[object_by_slot[draw.object_id]];
			if (!held.held) {
				hold(held, object_snapshots[object_by_slot[draw.object_id]], to_vector(draw.matrix[3]));
			}
		}
		// The game draws what it holds even if the object is hidden
		if (object->batch >= 0 || (object->batch == OBJECT_HIDDEN && !(draw.flags & SM64_DRAW_HELD))) {
			continue;
		}
		Part part;
		part.slot = draw.object_id;
		part.mesh_id = draw.mesh_id;
		part.batch = get_part_batch(draw, object->behavior_hash);
		part.alpha = draw.env_color[3] / 255.0f;
		part.current = to_transform(draw.matrix);
		if (draw.flags & SM64_DRAW_HELD) {
			part.current.origin += Basis(mario[1].pose.rotation).xform(HELD_OFFSET);
		}
		part.previous = part.current;
		part.drawn = true;
		drawn[part.slot] = true;
		for (int j = ranges[part.slot].first; j < ranges[part.slot].second; j++) {
			if (!matched[j] && previous[j].mesh_id == part.mesh_id && previous[j].slot == part.slot) {
				matched[j] = true;
				if (previous[j].current.origin.distance_to(part.current.origin) < TELEPORT_DISTANCE) {
					part.previous = previous[j].current;
				}
				break;
			}
		}
		parts.push_back(part);
	}

	if (held_slot >= 0) {
		const ObjectState *held = find_object(held_slot);
		if (held == nullptr || !held->held) {
			held_slot = -1;
		}
	}

	// The game stops drawing what leaves its view. The camera on screen is up to
	// a tick behind, and shadows reach further, so what did not move stays.
	for (const Part &old : previous) {
		const ObjectState *object = find_object(old.slot);
		if (object != nullptr && !drawn[old.slot] && object->batch == OBJECT_ORIGINAL &&
				(object->still || old.drawn)) {
			Part part = old;
			part.previous = part.current;
			part.drawn = false;
			parts.push_back(part);
		}
	}
}

void SM64Runtime::read_shadows(bool p_area_changed) {
	static SM64ObjectShadow snapshots[1024];
	const int count = std::clamp(core.get_object_shadows(snapshots, 1024), 0, 1024);
	std::vector<Shadow> previous;
	previous.swap(shadows);
	if (p_area_changed) {
		return;
	}
	for (int i = 0; i < count; i++) {
		if (snapshots[i].opacity == 0 || find_object(snapshots[i].object_id) == nullptr) {
			continue;
		}
		Shadow shadow;
		shadow.state = snapshots[i];
		shadow.previous = to_vector(snapshots[i].pos);
		for (const Shadow &old : previous) {
			if (old.state.object_id == shadow.state.object_id &&
					to_vector(old.state.pos).distance_to(shadow.previous) < TELEPORT_DISTANCE * 0.2f) {
				shadow.previous = to_vector(old.state.pos);
				break;
			}
		}
		shadows.push_back(shadow);
	}
}

SM64Runtime::Pose SM64Runtime::blend(const Pose &p_from, const Pose &p_to, float p_fraction) {
	Pose pose;
	pose.position = p_from.position.lerp(p_to.position, p_fraction);
	pose.rotation = p_from.rotation.slerp(p_to.rotation, p_fraction);
	pose.scale = p_from.scale.lerp(p_to.scale, p_fraction);
	return pose;
}

Transform3D SM64Runtime::get_mario_transform(float p_fraction) const {
	const Pose pose = blend(mario[0].pose, mario[1].pose, p_fraction);
	return Transform3D(Basis(pose.rotation), pose.position);
}

Dictionary SM64Runtime::mario_to_dictionary(const MarioTick &p_tick) {
	const SM64MarioSnapshot &s = p_tick.state;
	Dictionary d;
	d["valid"] = p_tick.valid;
	d["visible"] = p_tick.state.visible != 0;
	d["position"] = to_vector(s.pos);
	d["velocity"] = to_vector(s.vel) * 30.0f;
	d["forward_velocity"] = s.forward_vel * SCALE * 30.0f;
	d["face_angle"] = Vector3(s.face_angle[0], s.face_angle[1], s.face_angle[2]) * ANGLE;
	d["action"] = static_cast<int64_t>(s.action);
	d["previous_action"] = static_cast<int64_t>(s.prev_action);
	d["action_arg"] = static_cast<int64_t>(s.action_arg);
	d["action_state"] = s.action_state;
	d["action_timer"] = s.action_timer;
	d["flags"] = static_cast<int64_t>(s.flags);
	d["anim_id"] = s.anim_id;
	d["anim_frame"] = s.anim_frame;
	d["health"] = s.health >> 8;
	d["coins"] = s.coins;
	d["stars"] = s.stars;
	d["lives"] = s.lives;
	d["invincibility_timer"] = s.invinc_timer;
	d["ability"] = s.ability;
	d["has_floor"] = s.has_floor != 0;
	d["model_position"] = to_vector(s.gfx_pos);
	d["floor_height"] = s.floor_height * SCALE;
	d["floor_normal"] = Vector3(s.floor_normal[0], s.floor_normal[1], s.floor_normal[2]);
	return d;
}

Transform3D SM64Runtime::get_camera_transform(float p_fraction) const {
	const Vector3 position = camera[0].position.lerp(camera[1].position, p_fraction);
	const Vector3 focus = camera[0].focus.lerp(camera[1].focus, p_fraction);
	const Vector3 direction = focus - position;

	Transform3D transform(Basis(), position);
	// looking_at() fails if the direction is zero or parallel to the up vector
	if (direction.cross(Vector3(0, 1, 0)).length_squared() > 1e-8f) {
		transform.basis = Basis::looking_at(direction);
	}
	const float roll = Math::lerp_angle(camera[0].roll, camera[1].roll, p_fraction);
	transform.basis = transform.basis * Basis(Vector3(0, 0, 1), -roll);
	return transform;
}

float SM64Runtime::get_camera_fov(float p_fraction) const {
	return Math::lerp(camera[0].fov, camera[1].fov, p_fraction);
}

// Level

bool SM64Runtime::is_room_visible(int p_room) const {
	const int part = p_room - SM64_FIRST_PART;
	if (part >= 0 && part < SM64_MAX_PARTS) {
		return level.visible_parts >> part & 1;
	}
	return p_room == 0 || p_room == level.visible_room;
}

Dictionary SM64Runtime::get_level_info() const {
	Dictionary d;
	d["level_num"] = level.level_num;
	d["area_index"] = level.area_index;
	d["generation"] = level.generation;
	d["global_timer"] = level.global_timer;
	d["visible_room"] = level.visible_room;
	d["background_type"] = level.background_type;
	d["background"] = level.background;
	return d;
}

// The pieces of a level do not always share their edges, and thin cracks show the sky or the
// next room. Every loose edge of an opaque surface gets a strip that goes a little further,
// sunk behind the neighbor so that both never fight for the same depth.
namespace {
constexpr float SEAM_REACH = 0.03f, SEAM_SINK = 0.012f;

struct SeamCorner {
	Vector3 position, normal;
	Vector2 uv;
	Color color;
};

typedef std::array<int, 3> SeamKey;

SeamKey corner_key(const Vector3 &p_position) {
	return { static_cast<int>(Math::round(p_position.x * 100.0f)), static_cast<int>(Math::round(p_position.y * 100.0f)),
		static_cast<int>(Math::round(p_position.z * 100.0f)) };
}

std::pair<SeamKey, SeamKey> edge_key(const Vector3 &p_a, const Vector3 &p_b) {
	const SeamKey a = corner_key(p_a), b = corner_key(p_b);
	return a < b ? std::make_pair(a, b) : std::make_pair(b, a);
}

// Appends the strips of the triangles in p_corners (3 each, in Godot's winding)
void add_seams(std::vector<SeamCorner> &p_corners, const std::map<std::pair<SeamKey, SeamKey>, int> &p_edges) {
	const size_t count = p_corners.size();
	for (size_t start = 0; start < count; start += 3) {
		const SeamCorner triangle[3] = { p_corners[start], p_corners[start + 1], p_corners[start + 2] };
		const Vector3 face = (triangle[2].position - triangle[0].position).cross(triangle[1].position - triangle[0].position).normalized();
		for (int side = 0; side < 3; side++) {
			const SeamCorner &a = triangle[side], &b = triangle[(side + 1) % 3], &c = triangle[(side + 2) % 3];
			const auto found = p_edges.find(edge_key(a.position, b.position));
			const Vector3 along = b.position - a.position;
			const float length = along.length();
			if (found == p_edges.end() || found->second != 1 || length < 0.01f) {
				continue;
			}
			// Away from the third corner, in the plane of the triangle
			Vector3 inward = c.position - a.position;
			inward -= along * (inward.dot(along) / (length * length));
			const float height = inward.length();
			if (height < 0.01f) {
				continue;
			}
			const float share = SEAM_REACH / height; // How much of the triangle's height it goes beyond
			const float foot = (c.position - a.position).dot(along) / (length * length);
			const Vector2 uv_step = (a.uv + (b.uv - a.uv) * foot - c.uv) * share;
			const Vector3 step = -inward * share - face * SEAM_SINK;
			SeamCorner outer_a = a, outer_b = b;
			outer_a.position += step;
			outer_a.uv += uv_step;
			outer_b.position += step;
			outer_b.uv += uv_step;
			for (const SeamCorner &corner : { a, outer_a, b, b, outer_a, outer_b }) {
				p_corners.push_back(corner);
			}
		}
	}
}
} // namespace

// Returns:
//   rooms: Array of { room, mesh: ArrayMesh, materials: PackedInt32Array }, with
//          one surface per material. Room 0 is always visible.
//   materials: Array of { id, texture_id, flags, layer, wrap_s, wrap_t, image }
Dictionary SM64Runtime::geometry_to_dictionary(const SM64LevelMesh &p_mesh, bool p_close_seams) {
	Array room_list, material_list;

	std::map<int, std::map<int, std::vector<int>>> rooms;
	for (int i = 0; i < p_mesh.visual_count; i++) {
		rooms[p_mesh.visual[i].room][p_mesh.visual[i].material].push_back(i);
	}

	const auto is_solid = [&](int p_material) {
		const SM64MeshMaterial &m = p_mesh.materials[p_material];
		return m.layer <= 1 && m.painting == 0 && m.scroll == 0.0f;
	};
	std::map<std::pair<SeamKey, SeamKey>, int> edges;
	for (int i = 0; p_close_seams && i < p_mesh.visual_count; i++) {
		if (is_solid(p_mesh.visual[i].material)) {
			for (int side = 0; side < 3; side++) {
				edges[edge_key(to_vector(p_mesh.visual[i].v[side].pos), to_vector(p_mesh.visual[i].v[(side + 1) % 3].pos))]++;
			}
		}
	}

	for (const auto &[room, surfaces] : rooms) {
		Ref<ArrayMesh> array_mesh;
		array_mesh.instantiate();
		PackedInt32Array material_indices;

		for (const auto &[material, triangles] : surfaces) {
			std::vector<SeamCorner> corners;
			corners.reserve(triangles.size() * 3);
			for (const int index : triangles) {
				// Front faces are counter-clockwise in SM64 and clockwise in Godot
				for (const int corner : { 0, 2, 1 }) {
					const SM64MeshVertex &v = p_mesh.visual[index].v[corner];
					corners.push_back({ to_vector(v.pos), Vector3(v.normal[0], v.normal[1], v.normal[2]), Vector2(v.uv[0], v.uv[1]),
							Color::from_rgba8(v.color[0], v.color[1], v.color[2], v.color[3]) });
				}
			}
			if (p_close_seams && is_solid(material)) {
				add_seams(corners, edges);
			}

			const int64_t vertex_count = static_cast<int64_t>(corners.size());
			PackedVector3Array positions, normals;
			PackedVector2Array uvs;
			PackedColorArray colors;
			positions.resize(vertex_count);
			normals.resize(vertex_count);
			uvs.resize(vertex_count);
			colors.resize(vertex_count);
			Vector3 *position = positions.ptrw(), *normal = normals.ptrw();
			Vector2 *uv = uvs.ptrw();
			Color *color = colors.ptrw();

			for (const SeamCorner &corner : corners) {
				*position++ = corner.position;
				*normal++ = corner.normal;
				*uv++ = corner.uv;
				*color++ = corner.color;
			}

			Array arrays;
			arrays.resize(Mesh::ARRAY_MAX);
			arrays[Mesh::ARRAY_VERTEX] = positions;
			arrays[Mesh::ARRAY_NORMAL] = normals;
			arrays[Mesh::ARRAY_TEX_UV] = uvs;
			arrays[Mesh::ARRAY_COLOR] = colors;
			array_mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, arrays);
			material_indices.push_back(material);
		}

		Dictionary d;
		d["room"] = room;
		d["mesh"] = array_mesh;
		d["materials"] = material_indices;
		room_list.push_back(d);
	}

	for (int i = 0; i < p_mesh.material_count; i++) {
		const SM64MeshMaterial &m = p_mesh.materials[i];
		Dictionary d;
		d["id"] = static_cast<int64_t>(m.id);
		d["texture_id"] = static_cast<int64_t>(m.texture_id);
		d["flags"] = m.flags;
		d["layer"] = m.layer;
		d["wrap_s"] = m.wrap_s;
		d["wrap_t"] = m.wrap_t;
		d["painting"] = m.painting;
		d["scroll"] = m.scroll * 30.0f; // Per second
		d["image"] = (m.flags & SM64_MATERIAL_TEXTURED) ? decode_texture(m) : Ref<Image>();
		material_list.push_back(d);
	}

	Dictionary result;
	result["rooms"] = room_list;
	result["materials"] = material_list;
	return result;
}

Dictionary SM64Runtime::get_area_geometry() {
	SM64LevelMesh mesh = {};
	if (core.is_loaded()) {
		core.get_level_mesh(&mesh);
	}
	return geometry_to_dictionary(mesh, true);
}

Dictionary SM64Runtime::get_part_geometry(int p_mesh_id) {
	SM64LevelMesh mesh = {};
	if (core.is_loaded()) {
		core.get_draw_mesh(p_mesh_id, &mesh);
	}
	return geometry_to_dictionary(mesh);
}

// Every part of every model of the level, drawn already or not. Returns how many ids there are.
int SM64Runtime::add_model_parts() {
	return core.is_loaded() ? std::max(core.add_model_meshes(), 0) : 0;
}

Array SM64Runtime::get_paintings() {
	Array result;
	SM64PaintingState paintings[64];
	const int count = core.is_loaded() ? std::clamp(core.get_paintings(paintings, 64), 0, 64) : 0;
	for (int i = 0; i < count; i++) {
		const SM64PaintingState &p = paintings[i];
		Dictionary d;
		d["transform"] = Transform3D(Basis::from_euler(Vector3(Math::deg_to_rad(p.pitch), Math::deg_to_rad(p.yaw), 0)),
				to_vector(p.pos));
		d["size"] = p.size * SCALE;
		d["magnitude"] = p.ripple_magnitude * SCALE;
		d["rate"] = p.ripple_rate;
		d["timer"] = p.ripple_timer;
		d["dispersion"] = p.ripple_dispersion * SCALE; // Meters per tick
		d["origin"] = Vector2(p.ripple_origin[0], p.ripple_origin[1]) * SCALE;
		result.push_back(d);
	}
	return result;
}

Array SM64Runtime::get_water_boxes() {
	Array result;
	SM64WaterBox boxes[32];
	if (!core.is_loaded()) {
		return result;
	}
	const int count = std::min(core.get_water_boxes(boxes, 32), 32);
	for (int i = 0; i < count; i++) {
		const SM64WaterBox &box = boxes[i];
		Dictionary d;
		// x and z, on the ground plane
		const Rect2 rect = Rect2(box.min_x, box.min_z, box.max_x - box.min_x, box.max_z - box.min_z).abs();
		d["rect"] = Rect2(rect.position * SCALE, rect.size * SCALE);
		d["height"] = box.height * SCALE;
		d["kind"] = box.kind;
		d["visible"] = box.visible != 0;
		result.push_back(d);
	}
	return result;
}

// Objects

void SM64Runtime::set_object_classifier(const Callable &p_classifier) {
	classifier = p_classifier;
	batch_cache.clear();
}

// Called once per mesh the game draws: (mesh_id, billboard, behavior) -> batch
void SM64Runtime::set_part_factory(const Callable &p_factory) {
	part_factory = p_factory;
	part_batches.clear();
}

void SM64Runtime::set_shadow_multimesh(const RID &p_multimesh) {
	shadow_batch = ObjectBatch();
	shadow_batch.multimesh = p_multimesh;
	shadow_batch.colors = true;
}

// With an invalid RID the batch is not drawn here; its objects are read with
// get_batch_objects(). Used by the animated models, which cannot share a MultiMesh.
int SM64Runtime::add_object_batch(const RID &p_multimesh, bool p_colors) {
	ObjectBatch batch;
	batch.multimesh = p_multimesh;
	batch.colors = p_colors;
	batches.push_back(batch);
	return static_cast<int>(batches.size()) - 1;
}

void SM64Runtime::clear_object_batches() {
	batches.clear();
	batch_cache.clear();
	part_batches.clear();
	parts.clear();
}

void SM64Runtime::reserve(ObjectBatch &p_batch, int p_count) {
	if (p_count > p_batch.capacity) {
		p_batch.capacity = std::max(16, p_count * 2);
		p_batch.buffer.resize(p_batch.capacity * (p_batch.colors ? 16 : 12));
		p_batch.buffer.fill(0.0f);
		RenderingServer::get_singleton()->multimesh_allocate_data(p_batch.multimesh, p_batch.capacity,
				RenderingServer::MULTIMESH_TRANSFORM_3D, p_batch.colors);
	}
}

void SM64Runtime::upload(ObjectBatch &p_batch, int p_count) {
	RenderingServer *rendering = RenderingServer::get_singleton();
	if (p_count > 0) {
		rendering->multimesh_set_buffer(p_batch.multimesh, p_batch.buffer);
	}
	if (p_count != p_batch.count) {
		p_batch.count = p_count;
		rendering->multimesh_set_visible_instances(p_batch.multimesh, p_count);
	}
}

void SM64Runtime::update_object_batches(float p_fraction) {
	const int batch_count = static_cast<int>(batches.size());
	const auto is_drawn = [&](int p_batch) {
		return p_batch >= 0 && p_batch < batch_count && batches[p_batch].multimesh.is_valid();
	};
	std::vector<int> counts(batch_count, 0);
	for (const ObjectState &object : objects) {
		if (is_drawn(object.batch)) {
			counts[object.batch]++;
		}
	}
	for (const Part &part : parts) {
		if (is_drawn(part.batch)) {
			counts[part.batch]++;
		}
	}
	std::vector<float *> cursors(batch_count, nullptr);
	for (int i = 0; i < batch_count; i++) {
		if (counts[i] > 0) {
			reserve(batches[i], counts[i]);
			cursors[i] = batches[i].buffer.ptrw();
		}
	}

	const auto write_color = [&](int p_batch, float p_alpha) {
		if (batches[p_batch].colors) {
			float *&out = cursors[p_batch];
			*out++ = 1.0f;
			*out++ = 1.0f;
			*out++ = 1.0f;
			*out++ = p_alpha;
		}
	};
	for (const ObjectState &object : objects) {
		if (is_drawn(object.batch)) {
			const Pose pose = blend(object.previous, object.current, p_fraction);
			const Transform3D transform(Basis(pose.rotation).scaled_local(pose.scale), pose.position);
			cursors[object.batch] = write_transform(cursors[object.batch], transform);
			write_color(object.batch, 1.0f);
		}
	}
	for (const Part &part : parts) {
		if (is_drawn(part.batch)) {
			cursors[part.batch] =
					write_transform(cursors[part.batch], blend_matrix(part.previous, part.current, p_fraction));
			write_color(part.batch, part.alpha);
		}
	}
	for (int i = 0; i < batch_count; i++) {
		if (batches[i].multimesh.is_valid()) {
			upload(batches[i], counts[i]);
		}
	}

	if (!shadow_batch.multimesh.is_valid()) {
		return;
	}
	const int shadow_count = static_cast<int>(shadows.size());
	reserve(shadow_batch, shadow_count);
	float *out = shadow_count > 0 ? shadow_batch.buffer.ptrw() : nullptr;
	for (const Shadow &shadow : shadows) {
		const SM64ObjectShadow &state = shadow.state;
		const Vector3 normal(state.normal[0], state.normal[1], state.normal[2]);
		const Vector3 position = shadow.previous.lerp(to_vector(state.pos), p_fraction);
		const Basis basis = Basis(Quaternion(Vector3(0, 1, 0), normal)).scaled_local(Vector3(1, 1, 1) * (state.size * SCALE));
		out = write_transform(out, Transform3D(basis, position));
		*out++ = state.is_square ? 1.0f : 0.0f;
		*out++ = 0.0f;
		*out++ = 0.0f;
		*out++ = state.opacity / 255.0f;
	}
	upload(shadow_batch, shadow_count);
}

Array SM64Runtime::get_batch_objects(int p_batch, float p_fraction) const {
	Array result;
	for (const ObjectState &object : objects) {
		if (object.batch != p_batch) {
			continue;
		}
		const Pose pose = blend(object.previous, object.current, p_fraction);
		Vector3 step = object.current.position - object.previous.position;
		step.y = 0.0f;
		Dictionary d;
		d["slot"] = object.slot;
		d["transform"] = Transform3D(Basis(pose.rotation).scaled_local(pose.scale), pose.position);
		d["speed"] = step.length() * 30.0f;
		d["action"] = object.action;
		d["anim_id"] = object.anim_id;
		d["anim_frame"] = object.anim_frame;
		d["model_id"] = object.model_id;
		d["held"] = object.held;
		d["hand"] = object.hand;
		result.push_back(d);
	}
	return result;
}

Array SM64Runtime::get_objects() const {
	Array result;
	if (!core.is_loaded()) {
		return result;
	}
	for (const ObjectState &object : objects) {
		if (object.slot >= SM64_FAR_OBJECT_ID) {
			continue; // Only something to draw
		}
		const char *name = core.get_behavior_name(object.behavior_hash);
		Dictionary d;
		d["slot"] = object.slot;
		d["behavior"] = StringName(name ? name : "");
		d["model_id"] = object.model_id;
		d["position"] = object.current.position;
		d["visible"] = object.visible;
		d["batch"] = object.batch;
		d["action"] = object.action;
		d["anim_id"] = object.anim_id;
		d["anim_frame"] = object.anim_frame;
		d["params"] = object.params;
		result.push_back(d);
	}
	return result;
}

// Interface

// p_look: radians to turn in the next tick, right and up
void SM64Runtime::set_camera(bool p_modern, const Vector2 &p_look, bool p_recenter) {
	if (!core.is_loaded()) {
		return;
	}
	SM64CameraControl control = {};
	control.mode = p_modern ? SM64_CAMERA_MODERN : SM64_CAMERA_CLASSIC;
	control.yaw = static_cast<int16_t>(CLAMP(p_look.x, -1.5f, 1.5f) / ANGLE);
	control.pitch = static_cast<int16_t>(CLAMP(p_look.y, -1.5f, 1.5f) / ANGLE);
	control.recenter = p_recenter;
	core.set_camera(&control);
}

bool SM64Runtime::set_pause_option(int p_selection, int p_camera_option) {
	return core.is_loaded() && core.set_pause_option(p_selection, p_camera_option) == SM64_BRIDGE_OK;
}

Dictionary SM64Runtime::get_ui_state() {
	SM64UiState state = {};
	state.dialog_id = -1;
	if (core.is_loaded()) {
		core.get_ui_state(&state);
	}
	Dictionary d;
	d["dialog_id"] = state.dialog_id;
	d["dialog_choice"] = state.dialog_choice;
	d["dialog_has_more"] = state.dialog_has_more != 0;
	d["menu"] = state.menu;
	d["selection"] = state.selection;
	d["option_count"] = state.option_count;
	d["camera_option"] = state.camera_option;
	d["course"] = state.course;
	d["act"] = state.act;
	d["star_count"] = state.star_count;
	d["red_coins"] = state.red_coins;
	d["hud_flags"] = state.hud_flags;
	d["health"] = state.health;
	d["coins"] = state.coins;
	d["stars"] = state.stars;
	d["lives"] = state.lives;
	d["keys"] = state.keys;
	d["timer"] = state.timer / 30.0f;
	return d;
}

String SM64Runtime::get_text(int p_kind, int p_index) {
	char text[2048];
	if (!core.is_loaded() || core.get_text(p_kind, p_index, text, sizeof(text)) < 0) {
		return String();
	}
	return String::utf8(text);
}

// x = star flags, y = best coin score
Vector2i SM64Runtime::get_course_progress(int p_course) {
	int32_t stars = 0, coins = 0;
	if (core.is_loaded()) {
		core.get_course_progress(p_course, &stars, &coins);
	}
	return Vector2i(stars, coins);
}

bool SM64Runtime::place_mario(const Vector3 &p_position) {
	const Vector3 position = p_position / SCALE;
	const float pos[3] = { static_cast<float>(position.x), static_cast<float>(position.y), static_cast<float>(position.z) };
	return core.is_loaded() && core.place_mario(pos) == SM64_BRIDGE_OK;
}

bool SM64Runtime::warp(int p_level, int p_area, int p_node) {
	return core.is_loaded() && core.warp(p_level, p_area, p_node) == SM64_BRIDGE_OK;
}

// Playing together. The bytes are SM64Progress, with more courses in some hacks: every player runs the same core.

PackedByteArray SM64Runtime::get_progress() {
	PackedByteArray bytes;
	if (core.get_rom_progress != nullptr) {
		uint8_t data[256];
		const int32_t size = core.get_rom_progress(data, sizeof(data));
		bytes.resize(size);
		memcpy(bytes.ptrw(), data, size);
		return bytes;
	}
	SM64Progress progress;
	if (core.is_loaded() && core.get_progress(&progress) == SM64_BRIDGE_OK) {
		bytes.resize(sizeof(progress));
		memcpy(bytes.ptrw(), &progress, sizeof(progress));
	}
	return bytes;
}

bool SM64Runtime::merge_progress(const PackedByteArray &p_progress) {
	if (core.merge_rom_progress != nullptr) {
		return core.merge_rom_progress(p_progress.ptr(), p_progress.size()) == 1;
	}
	SM64Progress progress;
	if (!core.is_loaded() || p_progress.size() != sizeof(progress)) {
		return false;
	}
	memcpy(&progress, p_progress.ptr(), sizeof(progress));
	return core.merge_progress(&progress) == 1;
}

bool SM64Runtime::step_aside(int p_side) {
	return core.is_loaded() && core.step_aside(p_side) == SM64_BRIDGE_OK;
}

bool SM64Runtime::set_rules(const Dictionary &p_rules) {
	SM64Rules rules;
	rules.level_num = p_rules.get("level_num", 0);
	rules.act = p_rules.get("act", 0);
	rules.star = p_rules.get("star", SM64_STAR_ANY);
	rules.flags = static_cast<uint32_t>(static_cast<int>(p_rules.get("flags", 0)));
	return core.is_loaded() && core.set_rules(&rules) == SM64_BRIDGE_OK;
}

void SM64Runtime::set_rivals(const PackedInt32Array &p_ids, const PackedVector3Array &p_positions) {
	SM64Rival rivals[SM64_MAX_RIVALS];
	const int count = static_cast<int>(MIN(MIN(p_ids.size(), p_positions.size()), SM64_MAX_RIVALS));
	for (int i = 0; i < count; i++) {
		const Vector3 position = p_positions[i] / SCALE;
		rivals[i] = { p_ids[i], { static_cast<float>(position.x), static_cast<float>(position.y), static_cast<float>(position.z) } };
	}
	if (core.is_loaded()) {
		core.set_rivals(rivals, count);
	}
}

Dictionary SM64Runtime::take_hits() {
	Dictionary hits;
	SM64Hit list[SM64_MAX_RIVALS];
	const int count = core.is_loaded() ? core.take_hits(list, SM64_MAX_RIVALS) : 0;
	for (int i = 0; i < count; i++) {
		hits[list[i].id] = list[i].damage;
	}
	return hits;
}

bool SM64Runtime::give_cap(int p_cap) {
	return core.is_loaded() && core.give_cap(p_cap) == SM64_BRIDGE_OK;
}

void SM64Runtime::set_moon_jump(bool p_enabled) {
	if (core.is_loaded()) {
		core.set_moon_jump(p_enabled);
	}
}

PackedInt32Array SM64Runtime::take_cap_hits() {
	int32_t list[SM64_MAX_RIVALS];
	const int count = core.is_loaded() ? core.take_cap_hits(list, SM64_MAX_RIVALS) : 0;
	PackedInt32Array ids;
	for (int i = 0; i < count; i++) {
		ids.push_back(list[i]);
	}
	return ids;
}

bool SM64Runtime::receive_cap() {
	return core.is_loaded() && core.receive_cap() == 1;
}

bool SM64Runtime::set_movement(bool p_modern) {
	return core.is_loaded() && core.set_movement(p_modern ? SM64_MOVEMENT_MODERN : SM64_MOVEMENT_CLASSIC) == SM64_BRIDGE_OK;
}

bool SM64Runtime::set_character(int p_character) {
	return core.is_loaded() && core.set_character(p_character) == SM64_BRIDGE_OK;
}

bool SM64Runtime::set_own_voice(bool p_own) {
	return core.is_loaded() && core.set_own_voice(p_own) == SM64_BRIDGE_OK;
}

PackedInt64Array SM64Runtime::take_voices() {
	PackedInt64Array voices;
	if (core.is_loaded()) {
		while (const uint32_t voice = core.take_voice()) {
			voices.push_back(voice);
		}
	}
	return voices;
}

Dictionary SM64Runtime::get_thrown_cap(float p_fraction) const {
	Dictionary d;
	if (cap[1].state.state != SM64_CAP_WORN) {
		d["state"] = cap[1].state.state;
		d["kind"] = cap[1].state.throw_kind;
		d["position"] = cap[0].position.lerp(cap[1].position, p_fraction);
		d["yaw"] = cap[1].state.yaw * ANGLE;
	}
	return d;
}

static Dictionary look_to_dictionary(const SM64Look &p_look) {
	Dictionary d;
	d["kind"] = p_look.kind;
	d["scale"] = p_look.scale;
	d["height"] = p_look.height * SCALE;
	d["pitch"] = p_look.pitch * ANGLE;
	d["anim"] = p_look.anim_id;
	return d;
}

Dictionary SM64Runtime::find_look(float p_max_distance) {
	SM64Look look;
	if (!core.is_loaded() || core.find_look(p_max_distance / SCALE, &look) != SM64_BRIDGE_OK) {
		return Dictionary();
	}
	return look_to_dictionary(look);
}

Dictionary SM64Runtime::get_capture() {
	SM64Look look;
	if (!core.is_loaded() || core.get_capture(&look) != SM64_BRIDGE_OK) {
		return Dictionary();
	}
	return look_to_dictionary(look);
}

void SM64Runtime::set_view(bool p_elsewhere, const Vector3 &p_position) {
	if (core.is_loaded()) {
		const Vector3 position = p_position / SCALE;
		const float pos[3] = { static_cast<float>(position.x), static_cast<float>(position.y), static_cast<float>(position.z) };
		core.set_view(p_elsewhere ? pos : nullptr);
	}
}

bool SM64Runtime::set_puppets(const Array &p_puppets) {
	SM64Puppet puppets[SM64_MAX_PUPPETS] = {};
	const int count = static_cast<int>(MIN(p_puppets.size(), SM64_MAX_PUPPETS));
	for (int i = 0; i < count; i++) {
		const Dictionary d = p_puppets[i];
		const Vector3 position = Vector3(d.get("position", Vector3())) / SCALE;
		SM64Puppet &puppet = puppets[i];
		puppet.id = d.get("id", 0);
		puppet.look.kind = d.get("kind", -1);
		puppet.look.scale = d.get("scale", 1.0f);
		puppet.look.height = static_cast<float>(d.get("height", 0.0f)) / SCALE;
		puppet.look.pitch = static_cast<int16_t>(Math::wrapf(static_cast<float>(d.get("pitch", 0.0f)), -Math::PI, Math::PI) / ANGLE);
		puppet.look.anim_id = static_cast<int16_t>(static_cast<int>(d.get("anim", -1)));
		puppet.pos[0] = position.x;
		puppet.pos[1] = position.y;
		puppet.pos[2] = position.z;
		puppet.yaw = static_cast<int16_t>(static_cast<int>(Math::wrapf(static_cast<float>(d.get("yaw", 0.0f)), -Math::PI, Math::PI) / ANGLE));
	}
	return core.is_loaded() && core.set_puppets(puppets, count) == SM64_BRIDGE_OK;
}

bool SM64Runtime::receive_hit(const Vector3 &p_from, int p_damage) {
	const Vector3 position = p_from / SCALE;
	const float from[3] = { static_cast<float>(position.x), static_cast<float>(position.y), static_cast<float>(position.z) };
	return core.is_loaded() && core.receive_hit(from, p_damage) == 1;
}

Dictionary SM64Runtime::get_location() {
	Dictionary d;
	SM64Location location;
	if (core.is_loaded() && core.get_location(&location) == SM64_BRIDGE_OK) {
		d["level_num"] = location.level_num;
		d["area_index"] = location.area_index;
		d["act"] = location.act;
		d["entry_area"] = location.entry_area;
		d["entry_node"] = location.entry_node;
	}
	return d;
}

bool SM64Runtime::join(const Dictionary &p_location, const Vector3 &p_position) {
	SM64Location location;
	location.level_num = p_location.get("level_num", 0);
	location.area_index = p_location.get("area_index", 0);
	location.act = p_location.get("act", 0);
	location.entry_area = p_location.get("entry_area", 0);
	location.entry_node = p_location.get("entry_node", 0);
	location.side = p_location.get("side", 0);
	const Vector3 position = p_position / SCALE;
	const float pos[3] = { static_cast<float>(position.x), static_cast<float>(position.y), static_cast<float>(position.z) };
	return core.is_loaded() && core.join(&location, pos) == SM64_BRIDGE_OK;
}

// Audio

int SM64Runtime::push_audio(const Ref<AudioStreamGeneratorPlayback> &p_playback) {
	int16_t samples[1024 * SM64_BRIDGE_AUDIO_CHANNELS];
	int pushed = 0;
	if (!core.is_loaded() || p_playback.is_null()) {
		return 0;
	}
	while (true) {
		const int available = std::min(p_playback->get_frames_available(), 1024);
		const int count = available > 0 ? core.read_audio(samples, available) : 0;
		if (count <= 0) {
			return pushed;
		}
		PackedVector2Array frames;
		frames.resize(count);
		Vector2 *out = frames.ptrw();
		for (int i = 0; i < count; i++) {
			out[i] = Vector2(samples[i * 2], samples[i * 2 + 1]) / 32768.0f;
		}
		p_playback->push_buffer(frames);
		pushed += count;
	}
}

void SM64Runtime::discard_audio() {
	int16_t samples[1024 * SM64_BRIDGE_AUDIO_CHANNELS];
	while (core.is_loaded() && core.read_audio(samples, 1024) > 0) {
	}
}

void SM64Runtime::play_sound(int64_t p_sound) {
	if (core.is_loaded()) {
		core.play_sound(uint32_t(p_sound));
	}
}

void SM64Runtime::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init_core", "skip_intro", "save_dir", "aspect_ratio"), &SM64Runtime::init_core,
			DEFVAL(16.0f / 9.0f));
	ClassDB::bind_method(D_METHOD("shutdown_core"), &SM64Runtime::shutdown_core);
	ClassDB::bind_method(D_METHOD("is_running"), &SM64Runtime::is_running);
	ClassDB::bind_method(D_METHOD("get_last_error"), &SM64Runtime::get_last_error);
	ClassDB::bind_method(D_METHOD("set_core_path", "path"), &SM64Runtime::set_core_path);
	ClassDB::bind_method(D_METHOD("get_core_path"), &SM64Runtime::get_core_path);
	ClassDB::bind_method(D_METHOD("set_rom_path", "path"), &SM64Runtime::set_rom_path);
	ClassDB::bind_method(D_METHOD("get_rom_path"), &SM64Runtime::get_rom_path);
	ClassDB::bind_static_method("SM64Runtime", D_METHOD("read_rom", "path"), &SM64Runtime::read_rom);
	ClassDB::bind_static_method("SM64Runtime", D_METHOD("find_rom_problem", "library_path", "rom_path"), &SM64Runtime::find_rom_problem);
	ClassDB::bind_static_method("SM64Runtime", D_METHOD("apply_patch", "rom", "patch_path"), &SM64Runtime::apply_patch);
	ClassDB::bind_method(D_METHOD("is_setup_complete"), &SM64Runtime::is_setup_complete);
	ClassDB::bind_method(D_METHOD("set_input", "stick", "buttons", "extra"), &SM64Runtime::set_input, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("step_frame"), &SM64Runtime::step_frame);

	ClassDB::bind_method(D_METHOD("has_mario"), &SM64Runtime::has_mario);
	ClassDB::bind_method(D_METHOD("get_mario"), &SM64Runtime::get_mario);
	ClassDB::bind_method(D_METHOD("get_previous_mario"), &SM64Runtime::get_previous_mario);
	ClassDB::bind_method(D_METHOD("get_mario_transform", "fraction"), &SM64Runtime::get_mario_transform);
	ClassDB::bind_method(D_METHOD("has_camera"), &SM64Runtime::has_camera);
	ClassDB::bind_method(D_METHOD("get_camera_transform", "fraction"), &SM64Runtime::get_camera_transform);
	ClassDB::bind_method(D_METHOD("get_camera_fov", "fraction"), &SM64Runtime::get_camera_fov);

	ClassDB::bind_method(D_METHOD("get_level_info"), &SM64Runtime::get_level_info);
	ClassDB::bind_method(D_METHOD("get_visible_room"), &SM64Runtime::get_visible_room);
	ClassDB::bind_method(D_METHOD("get_visible_parts"), &SM64Runtime::get_visible_parts);
	ClassDB::bind_method(D_METHOD("is_room_visible", "room"), &SM64Runtime::is_room_visible);
	ClassDB::bind_method(D_METHOD("get_area_geometry"), &SM64Runtime::get_area_geometry);
	ClassDB::bind_method(D_METHOD("get_part_geometry", "mesh_id"), &SM64Runtime::get_part_geometry);
	ClassDB::bind_method(D_METHOD("add_model_parts"), &SM64Runtime::add_model_parts);
	ClassDB::bind_method(D_METHOD("get_paintings"), &SM64Runtime::get_paintings);
	ClassDB::bind_method(D_METHOD("get_water_boxes"), &SM64Runtime::get_water_boxes);

	ClassDB::bind_method(D_METHOD("set_object_classifier", "classifier"), &SM64Runtime::set_object_classifier);
	ClassDB::bind_method(D_METHOD("add_object_batch", "multimesh", "colors"), &SM64Runtime::add_object_batch, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("set_part_factory", "factory"), &SM64Runtime::set_part_factory);
	ClassDB::bind_method(D_METHOD("set_shadow_multimesh", "multimesh"), &SM64Runtime::set_shadow_multimesh);
	ClassDB::bind_method(D_METHOD("clear_object_batches"), &SM64Runtime::clear_object_batches);
	ClassDB::bind_method(D_METHOD("update_object_batches", "fraction"), &SM64Runtime::update_object_batches);
	ClassDB::bind_method(D_METHOD("get_batch_objects", "batch", "fraction"), &SM64Runtime::get_batch_objects);
	ClassDB::bind_method(D_METHOD("get_object_count"), &SM64Runtime::get_object_count);
	ClassDB::bind_method(D_METHOD("get_objects"), &SM64Runtime::get_objects);

	ClassDB::bind_method(D_METHOD("get_ui_state"), &SM64Runtime::get_ui_state);
	ClassDB::bind_method(D_METHOD("get_text", "kind", "index"), &SM64Runtime::get_text, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("is_camera_free"), &SM64Runtime::is_camera_free);
	ClassDB::bind_method(D_METHOD("is_first_person"), &SM64Runtime::is_first_person);
	ClassDB::bind_method(D_METHOD("set_camera", "modern", "look", "recenter"), &SM64Runtime::set_camera);
	ClassDB::bind_method(D_METHOD("set_pause_option", "selection", "camera_option"), &SM64Runtime::set_pause_option);
	ClassDB::bind_method(D_METHOD("get_course_progress", "course"), &SM64Runtime::get_course_progress);
	ClassDB::bind_method(D_METHOD("get_progress"), &SM64Runtime::get_progress);
	ClassDB::bind_method(D_METHOD("merge_progress", "progress"), &SM64Runtime::merge_progress);
	ClassDB::bind_method(D_METHOD("get_location"), &SM64Runtime::get_location);
	ClassDB::bind_method(D_METHOD("join", "location", "position"), &SM64Runtime::join);
	ClassDB::bind_method(D_METHOD("place_mario", "position"), &SM64Runtime::place_mario);
	ClassDB::bind_method(D_METHOD("step_aside", "side"), &SM64Runtime::step_aside);
	ClassDB::bind_method(D_METHOD("set_rules", "rules"), &SM64Runtime::set_rules);
	ClassDB::bind_method(D_METHOD("set_rivals", "ids", "positions"), &SM64Runtime::set_rivals);
	ClassDB::bind_method(D_METHOD("take_hits"), &SM64Runtime::take_hits);
	ClassDB::bind_method(D_METHOD("receive_hit", "from", "damage"), &SM64Runtime::receive_hit);
	ClassDB::bind_method(D_METHOD("take_cap_hits"), &SM64Runtime::take_cap_hits);
	ClassDB::bind_method(D_METHOD("receive_cap"), &SM64Runtime::receive_cap);
	ClassDB::bind_method(D_METHOD("set_movement", "modern"), &SM64Runtime::set_movement);
	ClassDB::bind_method(D_METHOD("set_character", "character"), &SM64Runtime::set_character);
	ClassDB::bind_method(D_METHOD("set_own_voice", "own"), &SM64Runtime::set_own_voice);
	ClassDB::bind_method(D_METHOD("take_voices"), &SM64Runtime::take_voices);
	ClassDB::bind_method(D_METHOD("get_thrown_cap", "fraction"), &SM64Runtime::get_thrown_cap);
	ClassDB::bind_method(D_METHOD("find_look", "max_distance"), &SM64Runtime::find_look);
	ClassDB::bind_method(D_METHOD("get_capture"), &SM64Runtime::get_capture);
	ClassDB::bind_method(D_METHOD("set_puppets", "puppets"), &SM64Runtime::set_puppets);
	ClassDB::bind_method(D_METHOD("set_view", "elsewhere", "position"), &SM64Runtime::set_view);
	ClassDB::bind_method(D_METHOD("give_cap", "cap"), &SM64Runtime::give_cap);
	ClassDB::bind_method(D_METHOD("set_moon_jump", "enabled"), &SM64Runtime::set_moon_jump);
	ClassDB::bind_method(D_METHOD("has_quit"), &SM64Runtime::has_quit);
	ClassDB::bind_method(D_METHOD("warp", "level", "area", "node"), &SM64Runtime::warp);
	ClassDB::bind_method(D_METHOD("push_audio", "playback"), &SM64Runtime::push_audio);
	ClassDB::bind_method(D_METHOD("discard_audio"), &SM64Runtime::discard_audio);
	ClassDB::bind_method(D_METHOD("play_sound", "sound"), &SM64Runtime::play_sound);

	ADD_SIGNAL(MethodInfo("area_changed", PropertyInfo(Variant::INT, "level_num"),
			PropertyInfo(Variant::INT, "area_index")));

	BIND_ENUM_CONSTANT(BUTTON_A);
	BIND_ENUM_CONSTANT(BUTTON_B);
	BIND_ENUM_CONSTANT(BUTTON_Z);
	BIND_ENUM_CONSTANT(BUTTON_START);
	BIND_ENUM_CONSTANT(BUTTON_L);
	BIND_ENUM_CONSTANT(BUTTON_R);
	BIND_ENUM_CONSTANT(BUTTON_C_UP);
	BIND_ENUM_CONSTANT(BUTTON_C_DOWN);
	BIND_ENUM_CONSTANT(BUTTON_C_LEFT);
	BIND_ENUM_CONSTANT(BUTTON_C_RIGHT);

	BIND_ENUM_CONSTANT(MATERIAL_TEXTURED);
	BIND_ENUM_CONSTANT(MATERIAL_LIT);
	BIND_ENUM_CONSTANT(MATERIAL_CULL_BACK);
	BIND_ENUM_CONSTANT(MATERIAL_TEXTURE_GEN);
	BIND_ENUM_CONSTANT(MATERIAL_TEXTURE_ALPHA);

	BIND_ENUM_CONSTANT(BACKGROUND_NONE);
	BIND_ENUM_CONSTANT(BACKGROUND_COLOR);
	BIND_ENUM_CONSTANT(BACKGROUND_SKYBOX);

	BIND_ENUM_CONSTANT(MENU_NONE);
	BIND_ENUM_CONSTANT(MENU_PAUSE_COURSE);
	BIND_ENUM_CONSTANT(MENU_PAUSE_CASTLE);
	BIND_ENUM_CONSTANT(MENU_COURSE_COMPLETE);
	BIND_ENUM_CONSTANT(MENU_SAVE);
	BIND_ENUM_CONSTANT(MENU_STAR_SELECT);

	BIND_ENUM_CONSTANT(TEXT_DIALOG_PAGE);
	BIND_ENUM_CONSTANT(TEXT_COURSE);
	BIND_ENUM_CONSTANT(TEXT_ACT);
	BIND_ENUM_CONSTANT(TEXT_MENU);

	BIND_CONSTANT(OBJECT_ORIGINAL);
	BIND_CONSTANT(OBJECT_HIDDEN);

	BIND_CONSTANT(ENTRY_AREA);
	BIND_CONSTANT(ENTRY_NODE);
	BIND_CONSTANT(ENTRY_NODE_CASTLE);
	BIND_CONSTANT(ENTRY_NODE_GROUNDS);
	BIND_CONSTANT(STAR_ANY);
	BIND_CONSTANT(STAR_NONE);
	BIND_CONSTANT(FATAL_DAMAGE);
	BIND_CONSTANT(RULE_FIGHT);
	BIND_CONSTANT(RULE_TOUCH);
	BIND_CONSTANT(RULE_SAFE);
	BIND_CONSTANT(RULE_SPECTATE);
	BIND_CONSTANT(RULE_SKIP_SAVE);
	BIND_CONSTANT(RULE_HUNT);
	BIND_CONSTANT(RULE_CAP_BOUNCE);
	BIND_CONSTANT(RULE_NO_COINS);
	BIND_CONSTANT(RULE_CLOSED);
	BIND_CONSTANT(EXTRA_THROW_UP);
	BIND_CONSTANT(EXTRA_THROW_DOWN);
	BIND_CONSTANT(EXTRA_PUNCH);
	BIND_CONSTANT(CAP_WING);
	BIND_CONSTANT(CAP_METAL);
	BIND_CONSTANT(CAP_VANISH);
}
