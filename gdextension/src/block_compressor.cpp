#include "block_compressor.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

using namespace godot;

namespace {

constexpr int WEIGHTS[16] = { 0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64 };

struct BitWriter {
	uint8_t *out;
	int at = 0;

	void put(uint32_t p_value, int p_bits) {
		for (int i = 0; i < p_bits; i++, at++) {
			out[at >> 3] |= static_cast<uint8_t>(((p_value >> i) & 1) << (at & 7));
		}
	}
};

struct Mode6 {
	int ends[2][4]; // 7 bits
	int low_bits[2];
	int indices[16];
	int error;
};

// 7 bits per channel plus one low bit shared by the four channels
void quantize(const float p_end[4], bool p_opaque, int r_end[4], int &r_low_bit) {
	float best = INFINITY;
	for (int low = p_opaque ? 1 : 0; low < 2; low++) {
		int end[4];
		float error = 0.0f;
		for (int c = 0; c < 4; c++) {
			end[c] = std::clamp(static_cast<int>(std::lround((p_end[c] - low) * 0.5f)), 0, 127);
			const float difference = p_end[c] - (end[c] * 2 + low);
			error += difference * difference;
		}
		if (error < best) {
			best = error;
			r_low_bit = low;
			std::memcpy(r_end, end, sizeof(end));
		}
	}
}

Mode6 fit(const uint8_t p_pixels[16][4], const float p_low[4], const float p_high[4], bool p_opaque) {
	Mode6 block;
	quantize(p_low, p_opaque, block.ends[0], block.low_bits[0]);
	quantize(p_high, p_opaque, block.ends[1], block.low_bits[1]);
	int palette[16][4];
	float axis[4];
	float length = 0.0f;
	for (int c = 0; c < 4; c++) {
		const int low = block.ends[0][c] * 2 + block.low_bits[0];
		const int high = block.ends[1][c] * 2 + block.low_bits[1];
		for (int i = 0; i < 16; i++) {
			palette[i][c] = ((64 - WEIGHTS[i]) * low + WEIGHTS[i] * high + 32) >> 6;
		}
		axis[c] = static_cast<float>(high - low);
		length += axis[c] * axis[c];
	}
	block.error = 0;
	for (int p = 0; p < 16; p++) {
		float along = 0.0f;
		for (int c = 0; c < 4; c++) {
			along += (p_pixels[p][c] - palette[0][c]) * axis[c];
		}
		const int guess = length > 0.0f ? std::clamp(static_cast<int>(along / length * 15.0f + 0.5f), 0, 15) : 0;
		int best = INT32_MAX;
		for (int i = std::max(guess - 1, 0); i <= std::min(guess + 1, 15); i++) {
			int error = 0;
			for (int c = 0; c < 4; c++) {
				const int difference = p_pixels[p][c] - palette[i][c];
				error += difference * difference;
			}
			if (error < best) {
				best = error;
				block.indices[p] = i;
			}
		}
		block.error += best;
	}
	return block;
}

// Least squares: the ends that best explain the chosen indices
bool refine(const uint8_t p_pixels[16][4], const Mode6 &p_block, float r_low[4], float r_high[4]) {
	float aa = 0.0f, ab = 0.0f, bb = 0.0f;
	float ax[4] = {}, bx[4] = {};
	for (int p = 0; p < 16; p++) {
		const float b = WEIGHTS[p_block.indices[p]] / 64.0f;
		const float a = 1.0f - b;
		aa += a * a;
		ab += a * b;
		bb += b * b;
		for (int c = 0; c < 4; c++) {
			ax[c] += a * p_pixels[p][c];
			bx[c] += b * p_pixels[p][c];
		}
	}
	const float determinant = aa * bb - ab * ab;
	if (determinant < 1e-4f) {
		return false;
	}
	for (int c = 0; c < 4; c++) {
		r_low[c] = std::clamp((ax[c] * bb - bx[c] * ab) / determinant, 0.0f, 255.0f);
		r_high[c] = std::clamp((bx[c] * aa - ax[c] * ab) / determinant, 0.0f, 255.0f);
	}
	return true;
}

void compress_bc7(const uint8_t p_pixels[16][4], uint8_t *r_block) {
	float mean[4] = {};
	bool opaque = true;
	for (int p = 0; p < 16; p++) {
		for (int c = 0; c < 4; c++) {
			mean[c] += p_pixels[p][c] / 16.0f;
		}
		opaque = opaque && p_pixels[p][3] == 255;
	}
	float covariance[4][4] = {};
	for (int p = 0; p < 16; p++) {
		for (int i = 0; i < 4; i++) {
			for (int j = 0; j < 4; j++) {
				covariance[i][j] += (p_pixels[p][i] - mean[i]) * (p_pixels[p][j] - mean[j]);
			}
		}
	}
	// Main direction of the colors, by power iteration from the widest channel
	int widest = 0;
	for (int c = 1; c < 4; c++) {
		widest = covariance[c][c] > covariance[widest][widest] ? c : widest;
	}
	float axis[4];
	std::memcpy(axis, covariance[widest], sizeof(axis));
	for (int step = 0; step < 6; step++) {
		float next[4] = {};
		float largest = 0.0f;
		for (int i = 0; i < 4; i++) {
			for (int j = 0; j < 4; j++) {
				next[i] += covariance[i][j] * axis[j];
			}
			largest = std::max(largest, std::fabs(next[i]));
		}
		if (largest < 1e-6f) {
			break;
		}
		for (int i = 0; i < 4; i++) {
			axis[i] = next[i] / largest;
		}
	}
	float length = 0.0f;
	for (float value : axis) {
		length += value * value;
	}
	float first = 0.0f, last = 0.0f;
	if (length > 1e-6f) {
		for (int p = 0; p < 16; p++) {
			float along = 0.0f;
			for (int c = 0; c < 4; c++) {
				along += (p_pixels[p][c] - mean[c]) * axis[c];
			}
			first = std::min(first, along / length);
			last = std::max(last, along / length);
		}
	}
	float low[4], high[4];
	for (int c = 0; c < 4; c++) {
		low[c] = std::clamp(mean[c] + axis[c] * first, 0.0f, 255.0f);
		high[c] = std::clamp(mean[c] + axis[c] * last, 0.0f, 255.0f);
	}
	Mode6 best = fit(p_pixels, low, high, opaque);
	for (int step = 0; step < 2 && best.error > 0 && refine(p_pixels, best, low, high); step++) {
		const Mode6 next = fit(p_pixels, low, high, opaque);
		if (next.error >= best.error) {
			break;
		}
		best = next;
	}

	// The first index is stored without its top bit
	if (best.indices[0] & 8) {
		std::swap(best.ends[0], best.ends[1]);
		std::swap(best.low_bits[0], best.low_bits[1]);
		for (int &index : best.indices) {
			index = 15 - index;
		}
	}
	std::memset(r_block, 0, 16);
	BitWriter writer{ r_block };
	writer.put(1 << 6, 7);
	for (int c = 0; c < 4; c++) {
		writer.put(best.ends[0][c], 7);
		writer.put(best.ends[1][c], 7);
	}
	writer.put(best.low_bits[0], 1);
	writer.put(best.low_bits[1], 1);
	for (int p = 0; p < 16; p++) {
		writer.put(best.indices[p], p == 0 ? 3 : 4);
	}
}

void compress_bc4(const uint8_t p_pixels[16][4], int p_channel, uint8_t *r_block) {
	int low = 255, high = 0;
	for (int p = 0; p < 16; p++) {
		low = std::min<int>(low, p_pixels[p][p_channel]);
		high = std::max<int>(high, p_pixels[p][p_channel]);
	}
	std::memset(r_block, 0, 8);
	r_block[0] = static_cast<uint8_t>(high);
	r_block[1] = static_cast<uint8_t>(low);
	if (high == low) {
		return;
	}
	BitWriter writer{ r_block, 16 };
	for (int p = 0; p < 16; p++) {
		// Steps down from the highest value; 0 and 1 are the ends themselves
		const int range = high - low;
		const int step = ((high - p_pixels[p][p_channel]) * 7 + range / 2) / range;
		writer.put(step == 0 ? 0 : step == 7 ? 1 : step + 1, 3);
	}
}

} // namespace

Ref<Image> BlockCompressor::compress(const Ref<Image> &p_image, bool p_normal_map) {
	ERR_FAIL_COND_V(p_image.is_null() || p_image->is_empty() || p_image->get_format() != Image::FORMAT_RGBA8, Ref<Image>());
	const int width = p_image->get_width();
	const int height = p_image->get_height();
	ERR_FAIL_COND_V_MSG(width % 4 != 0 || height % 4 != 0, Ref<Image>(), "The sides must be multiples of 4.");

	const PackedByteArray source = p_image->get_data();
	const int levels = p_image->has_mipmaps() ? p_image->get_mipmap_count() + 1 : 1;
	int64_t blocks = 0;
	for (int level = 0; level < levels; level++) {
		blocks += int64_t((std::max(width >> level, 1) + 3) / 4) * ((std::max(height >> level, 1) + 3) / 4);
	}
	PackedByteArray result;
	result.resize(blocks * 16);
	uint8_t *out = result.ptrw();
	for (int level = 0; level < levels; level++) {
		const uint8_t *pixels = source.ptr() + p_image->get_mipmap_offset(level);
		const int columns = std::max(width >> level, 1);
		const int rows = std::max(height >> level, 1);
		for (int top = 0; top < rows; top += 4) {
			for (int left = 0; left < columns; left += 4, out += 16) {
				uint8_t block[16][4];
				for (int p = 0; p < 16; p++) {
					const int x = std::min(left + (p & 3), columns - 1);
					const int y = std::min(top + (p >> 2), rows - 1);
					std::memcpy(block[p], pixels + (int64_t(y) * columns + x) * 4, 4);
				}
				if (p_normal_map) {
					compress_bc4(block, 0, out);
					compress_bc4(block, 1, out + 8);
				} else {
					compress_bc7(block, out);
				}
			}
		}
	}
	return Image::create_from_data(width, height, levels > 1,
			p_normal_map ? Image::FORMAT_RGTC_RG : Image::FORMAT_BPTC_RGBA, result);
}

void BlockCompressor::_bind_methods() {
	ClassDB::bind_static_method("BlockCompressor", D_METHOD("compress", "image", "normal_map"), &BlockCompressor::compress);
}
