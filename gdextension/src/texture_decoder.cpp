#include "texture_decoder.h"

using namespace godot;

namespace {

enum Format { FORMAT_RGBA = 0, FORMAT_IA = 3, FORMAT_I = 4 };
enum Size { SIZE_4B = 0, SIZE_8B = 1, SIZE_16B = 2, SIZE_32B = 3 };

constexpr int format_key(int p_format, int p_size) {
	return p_format * 4 + p_size;
}

uint8_t expand(int p_value, int p_max) {
	return static_cast<uint8_t>(p_value * 255 / p_max);
}

} // namespace

// Same conversions as the import_texture_* functions in gfx_pc.c
Ref<Image> decode_texture(const SM64MeshMaterial &p_material) {
	const uint8_t *src = static_cast<const uint8_t *>(p_material.texture_data);
	const int texels = p_material.texture_width * p_material.texture_height;

	if (src == nullptr || texels == 0 ||
			(static_cast<uint32_t>(texels) * (4u << p_material.texture_siz) + 7) / 8 > p_material.texture_size_bytes) {
		return Ref<Image>();
	}

	PackedByteArray data;
	data.resize(static_cast<int64_t>(texels) * 4);
	uint8_t *out = data.ptrw();
	const int key = format_key(p_material.texture_format, p_material.texture_siz);

	for (int i = 0; i < texels; i++, out += 4) {
		const int nibble = (src[i / 2] >> (i % 2 == 0 ? 4 : 0)) & 0xF;
		out[3] = 255;

		switch (key) {
			case format_key(FORMAT_RGBA, SIZE_16B): {
				const int color = (src[i * 2] << 8) | src[i * 2 + 1];
				out[0] = expand((color >> 11) & 31, 31);
				out[1] = expand((color >> 6) & 31, 31);
				out[2] = expand((color >> 1) & 31, 31);
				out[3] = (color & 1) ? 255 : 0;
				break;
			}
			case format_key(FORMAT_RGBA, SIZE_32B):
				for (int channel = 0; channel < 4; channel++) {
					out[channel] = src[i * 4 + channel];
				}
				break;
			case format_key(FORMAT_IA, SIZE_4B):
				out[0] = out[1] = out[2] = expand(nibble >> 1, 7);
				out[3] = (nibble & 1) ? 255 : 0;
				break;
			case format_key(FORMAT_IA, SIZE_8B):
				out[0] = out[1] = out[2] = expand(src[i] >> 4, 15);
				out[3] = expand(src[i] & 0xF, 15);
				break;
			case format_key(FORMAT_IA, SIZE_16B):
				out[0] = out[1] = out[2] = src[i * 2];
				out[3] = src[i * 2 + 1];
				break;
			case format_key(FORMAT_I, SIZE_4B):
				out[0] = out[1] = out[2] = expand(nibble, 15);
				break;
			case format_key(FORMAT_I, SIZE_8B):
				out[0] = out[1] = out[2] = src[i];
				break;
			default:
				return Ref<Image>();
		}
	}
	return Image::create_from_data(p_material.texture_width, p_material.texture_height, false, Image::FORMAT_RGBA8, data);
}
