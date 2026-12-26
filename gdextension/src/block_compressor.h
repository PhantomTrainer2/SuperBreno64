#pragma once

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/classes/ref.hpp>

// Compresses textures for the GPU. The engine only ships its compressors with the
// editor, and the exported game has to do it when it prepares the converted assets.
class BlockCompressor : public godot::Object {
	GDCLASS(BlockCompressor, godot::Object)

public:
	// BC7 (mode 6), or BC5 with only red and green for normal maps. Expects an RGBA8
	// image; mipmaps are kept. Returns null if the image cannot be compressed.
	static godot::Ref<godot::Image> compress(const godot::Ref<godot::Image> &p_image, bool p_normal_map);

protected:
	static void _bind_methods();
};
