#include "sm64_runtime.h"

#include <algorithm>
#include <map>

#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/classes/rendering_server.hpp>
#include <godot_cpp/core/class_db.hpp>

#include "texture_decoder.h"

using namespace godot;

namespace {

constexpr float SCALE = 0.01f; // SM64 units to meters
constexpr float ANGLE = static_cast<float>(Math::TAU) / 65536.0f;

// Anything that moves more than this in a tick was teleported, not moved. The
// fastest legitimate movement in the game is around 2 meters per tick.
constexpr float TELEPORT_DISTANCE = 5.0f;
constexpr float CAMERA_CUT_DISTANCE = 8.0f;
constexpr float CAMERA_CUT_COS = 0.5f; // 60 degrees

constexpr int FLOATS_PER_INSTANCE = 12;

Vector3 to_vector(const float *p_v) {
	return Vector3(p_v[0], p_v[1], p_v[2]) * SCALE;
}

// Same order as mtxf_rotate_zxy_and_translate(). Both engines are right-handed
// and Y-up, so angles keep their sign.
Quaternion to_rotation(const int16_t *p_angles) {
	return Basis::from_euler(Vector3(p_angles[0], p_angles[1], p_angles[2]) * ANGLE, EULER_ORDER_YXZ)
			.get_rotation_quaternion();
}

std::wstring to_wide(const String &p_path) {
	const Char16String utf16 = p_path.replace("/", "\\").utf16();
	return std::wstring(reinterpret_cast<const wchar_t *>(utf16.get_data()));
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
	mario[0] = mario[1] = MarioTick();
	camera[0] = camera[1] = CameraTick();
	level = {};
	level.area_index = -1;
	objects.clear();
	object_by_slot.clear();
}

// Lifecycle

bool SM64Runtime::init_core(bool p_skip_intro, const String &p_save_dir, float p_aspect_ratio) {
	shutdown_core();
	last_error = String();

	ProjectSettings *settings = ProjectSettings::get_singleton();
	const String library_path = settings->globalize_path("res://bin/libsm64_core.dll");
	std::string error;
	if (!core.load(to_wide(library_path), error)) {
		return fail(vformat("nao foi possivel carregar '%s': %s", library_path, String::utf8(error.c_str())));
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

void SM64Runtime::shutdown_core() {
	reset_state();
	core.unload();
	batch_cache.clear();
}

void SM64Runtime::set_input(const Vector2 &p_stick, int p_buttons) {
	if (!running) {
		return;
	}
	const Vector2 stick = p_stick.limit_length(1.0f) * 80.0f;
	SM64Input input = {};
	input.stick_x = static_cast<int8_t>(Math::round(stick.x));
	input.stick_y = static_cast<int8_t>(Math::round(stick.y));
	input.buttons = static_cast<uint16_t>(p_buttons);
	core.set_input(&input);
}

bool SM64Runtime::step_frame() {
	if (!running) {
		return false;
	}
	if (core.step_frame() != SM64_BRIDGE_OK) {
		return fail(String::utf8(core.get_last_error()));
	}

	const uint32_t generation = level.generation;
	core.get_level_info(&level);
	const bool area_changed = level.generation != generation;
	if (area_changed) {
		// Model ids mean something else in every level. The listeners must drop
		// what they built from them before the objects are classified again.
		batch_cache.clear();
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
	m.pose.rotation = to_rotation(m.state.gfx_angle);
	m.pose.scale = Vector3(1, 1, 1);
	if (p_area_changed || !mario[0].valid ||
			mario[0].pose.position.distance_to(m.pose.position) > TELEPORT_DISTANCE) {
		mario[0].pose = m.pose;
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
		const Vector3 direction = c.position.direction_to(c.focus);
		const Vector3 previous_direction = camera[0].position.direction_to(camera[0].focus);
		if (p_area_changed || !camera[0].valid ||
				camera[0].position.distance_to(c.position) > CAMERA_CUT_DISTANCE ||
				direction.dot(previous_direction) < CAMERA_CUT_COS) {
			camera[0] = c;
		}
	}

	read_objects(p_area_changed);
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
			: -1;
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
		object.visible = snapshot.visible != 0 && snapshot.model_id > 0;
		object.batch = object.visible ? classify(snapshot) : -1;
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
	d["position"] = to_vector(s.pos);
	d["velocity"] = to_vector(s.vel) * 30.0f;
	d["forward_velocity"] = s.forward_vel * SCALE * 30.0f;
	d["face_angle"] = Vector3(s.face_angle[0], s.face_angle[1], s.face_angle[2]) * ANGLE;
	d["action"] = static_cast<int64_t>(s.action);
	d["previous_action"] = static_cast<int64_t>(s.prev_action);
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

// Returns:
//   rooms: Array of { room, mesh: ArrayMesh, materials: PackedInt32Array }, with
//          one surface per material. Room 0 is always visible.
//   materials: Array of { id, texture_id, flags, layer, wrap_s, wrap_t, image }
Dictionary SM64Runtime::geometry_to_dictionary(const SM64LevelMesh &p_mesh) {
	Array room_list, material_list;

	std::map<int, std::map<int, std::vector<int>>> rooms;
	for (int i = 0; i < p_mesh.visual_count; i++) {
		rooms[p_mesh.visual[i].room][p_mesh.visual[i].material].push_back(i);
	}

	for (const auto &[room, surfaces] : rooms) {
		Ref<ArrayMesh> array_mesh;
		array_mesh.instantiate();
		PackedInt32Array material_indices;

		for (const auto &[material, triangles] : surfaces) {
			const int64_t vertex_count = static_cast<int64_t>(triangles.size()) * 3;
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

			for (const int index : triangles) {
				// Front faces are counter-clockwise in SM64 and clockwise in Godot
				for (const int corner : { 0, 2, 1 }) {
					const SM64MeshVertex &v = p_mesh.visual[index].v[corner];
					*position++ = to_vector(v.pos);
					*normal++ = Vector3(v.normal[0], v.normal[1], v.normal[2]);
					*uv++ = Vector2(v.uv[0], v.uv[1]);
					*color++ = Color::from_rgba8(v.color[0], v.color[1], v.color[2], v.color[3]);
				}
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
	return geometry_to_dictionary(mesh);
}

Dictionary SM64Runtime::get_model_geometry(int p_model_id) {
	SM64LevelMesh mesh = {};
	if (core.is_loaded()) {
		core.get_model_mesh(p_model_id, &mesh);
	}
	return geometry_to_dictionary(mesh);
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
		d["is_gas"] = box.is_gas != 0;
		result.push_back(d);
	}
	return result;
}

// Objects

void SM64Runtime::set_object_classifier(const Callable &p_classifier) {
	classifier = p_classifier;
	batch_cache.clear();
}

// With an invalid RID the batch is not drawn here; its objects are read with
// get_batch_objects(). Used by the animated models, which cannot share a MultiMesh.
int SM64Runtime::add_object_batch(const RID &p_multimesh) {
	ObjectBatch batch;
	batch.multimesh = p_multimesh;
	batches.push_back(batch);
	return static_cast<int>(batches.size()) - 1;
}

void SM64Runtime::clear_object_batches() {
	batches.clear();
	batch_cache.clear();
}

void SM64Runtime::update_object_batches(float p_fraction) {
	RenderingServer *rendering = RenderingServer::get_singleton();
	std::vector<int> counts(batches.size(), 0);

	for (const ObjectState &object : objects) {
		if (object.batch >= 0 && object.batch < static_cast<int>(batches.size())) {
			counts[object.batch]++;
		}
	}
	for (size_t i = 0; i < batches.size(); i++) {
		ObjectBatch &batch = batches[i];
		if (!batch.multimesh.is_valid()) {
			counts[i] = 0;
		}
		if (counts[i] > batch.capacity) {
			batch.capacity = std::max(16, counts[i] * 2);
			batch.buffer.resize(batch.capacity * FLOATS_PER_INSTANCE);
			batch.buffer.fill(0.0f);
			rendering->multimesh_allocate_data(batch.multimesh, batch.capacity,
					RenderingServer::MULTIMESH_TRANSFORM_3D);
		}
	}

	std::vector<float *> cursors(batches.size());
	for (size_t i = 0; i < batches.size(); i++) {
		cursors[i] = counts[i] > 0 ? batches[i].buffer.ptrw() : nullptr;
	}
	for (const ObjectState &object : objects) {
		if (object.batch < 0 || object.batch >= static_cast<int>(batches.size())) {
			continue;
		}
		const Pose pose = blend(object.previous, object.current, p_fraction);
		const Basis basis = Basis(pose.rotation).scaled_local(pose.scale);
		float *&out = cursors[object.batch];
		if (out == nullptr) {
			continue;
		}
		for (int row = 0; row < 3; row++) {
			*out++ = basis.rows[row].x;
			*out++ = basis.rows[row].y;
			*out++ = basis.rows[row].z;
			*out++ = pose.position[row];
		}
	}

	for (size_t i = 0; i < batches.size(); i++) {
		ObjectBatch &batch = batches[i];
		if (counts[i] > 0) {
			rendering->multimesh_set_buffer(batch.multimesh, batch.buffer);
		}
		if (counts[i] != batch.count) {
			batch.count = counts[i];
			rendering->multimesh_set_visible_instances(batch.multimesh, batch.count);
		}
	}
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
		const char *name = core.get_behavior_name(object.behavior_hash);
		Dictionary d;
		d["slot"] = object.slot;
		d["behavior"] = StringName(name ? name : "");
		d["model_id"] = object.model_id;
		d["position"] = object.current.position;
		d["visible"] = object.visible;
		d["batch"] = object.batch;
		result.push_back(d);
	}
	return result;
}

// Interface

int SM64Runtime::get_menu_mode() {
	SM64UiState state;
	return core.is_loaded() && core.get_ui_state(&state) == SM64_BRIDGE_OK ? state.menu_mode : -1;
}

String SM64Runtime::get_dialog_text() {
	char text[2048];
	if (!core.is_loaded() || core.get_dialog_text(text, sizeof(text)) < 0) {
		return String();
	}
	return String::utf8(text);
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

void SM64Runtime::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init_core", "skip_intro", "save_dir", "aspect_ratio"), &SM64Runtime::init_core,
			DEFVAL(16.0f / 9.0f));
	ClassDB::bind_method(D_METHOD("shutdown_core"), &SM64Runtime::shutdown_core);
	ClassDB::bind_method(D_METHOD("is_running"), &SM64Runtime::is_running);
	ClassDB::bind_method(D_METHOD("get_last_error"), &SM64Runtime::get_last_error);
	ClassDB::bind_method(D_METHOD("set_input", "stick", "buttons"), &SM64Runtime::set_input);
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
	ClassDB::bind_method(D_METHOD("get_area_geometry"), &SM64Runtime::get_area_geometry);
	ClassDB::bind_method(D_METHOD("get_model_geometry", "model_id"), &SM64Runtime::get_model_geometry);
	ClassDB::bind_method(D_METHOD("get_water_boxes"), &SM64Runtime::get_water_boxes);

	ClassDB::bind_method(D_METHOD("set_object_classifier", "classifier"), &SM64Runtime::set_object_classifier);
	ClassDB::bind_method(D_METHOD("add_object_batch", "multimesh"), &SM64Runtime::add_object_batch);
	ClassDB::bind_method(D_METHOD("clear_object_batches"), &SM64Runtime::clear_object_batches);
	ClassDB::bind_method(D_METHOD("update_object_batches", "fraction"), &SM64Runtime::update_object_batches);
	ClassDB::bind_method(D_METHOD("get_batch_objects", "batch", "fraction"), &SM64Runtime::get_batch_objects);
	ClassDB::bind_method(D_METHOD("get_object_count"), &SM64Runtime::get_object_count);
	ClassDB::bind_method(D_METHOD("get_objects"), &SM64Runtime::get_objects);

	ClassDB::bind_method(D_METHOD("get_menu_mode"), &SM64Runtime::get_menu_mode);
	ClassDB::bind_method(D_METHOD("get_dialog_text"), &SM64Runtime::get_dialog_text);
	ClassDB::bind_method(D_METHOD("push_audio", "playback"), &SM64Runtime::push_audio);
	ClassDB::bind_method(D_METHOD("discard_audio"), &SM64Runtime::discard_audio);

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
}
