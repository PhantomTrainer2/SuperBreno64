#include "rom_file.h"

#include <algorithm>
#include <array>
#include <cstring>

namespace {

constexpr size_t MAX_ROM_SIZE = 128u << 20;

uint32_t get_crc32(const uint8_t *p_data, size_t p_size) {
	static const std::array<uint32_t, 256> table = [] {
		std::array<uint32_t, 256> t{};
		for (uint32_t i = 0; i < 256; i++) {
			uint32_t v = i;
			for (int bit = 0; bit < 8; bit++) {
				v = v & 1 ? v >> 1 ^ 0xEDB88320u : v >> 1;
			}
			t[i] = v;
		}
		return t;
	}();
	uint32_t crc = 0xFFFFFFFFu;
	for (size_t i = 0; i < p_size; i++) {
		crc = table[(crc ^ p_data[i]) & 255] ^ crc >> 8;
	}
	return ~crc;
}

// Whatever a damaged patch says, nothing outside of it is read
class Reader {
	const std::vector<uint8_t> &data;
	size_t at;
	size_t end;

public:
	bool failed = false;

	Reader(const std::vector<uint8_t> &p_data, size_t p_start, size_t p_end) :
			data(p_data), at(p_start), end(p_end) {}

	size_t left() const { return end - at; }
	uint32_t byte() {
		if (at >= end) {
			failed = true;
			return 0;
		}
		return data[at++];
	}
	uint32_t big_endian(int p_bytes) {
		uint32_t v = 0;
		while (p_bytes-- > 0) {
			v = v << 8 | byte();
		}
		return v;
	}
	uint64_t number() { // The variable length ones of the BPS
		uint64_t v = 0, shift = 1;
		for (int i = 0; i < 9 && !failed; i++) {
			const uint32_t b = byte();
			v += (b & 0x7F) * shift;
			if (b & 0x80) {
				return v;
			}
			shift <<= 7;
			v += shift;
		}
		failed = true;
		return 0;
	}
	void skip(uint64_t p_count) {
		if (p_count > left()) {
			failed = true;
		} else {
			at += p_count;
		}
	}
};

uint32_t read_little_endian(const std::vector<uint8_t> &p_data, size_t p_at) {
	return p_data[p_at] | p_data[p_at + 1] << 8 | p_data[p_at + 2] << 16 | static_cast<uint32_t>(p_data[p_at + 3]) << 24;
}

bool apply_bps(const std::vector<uint8_t> &p_rom, const std::vector<uint8_t> &p_patch, std::vector<uint8_t> &r_rom,
		std::string &r_error) {
	const size_t end = p_patch.size() - 12;
	if (get_crc32(p_patch.data(), p_patch.size() - 4) != read_little_endian(p_patch, end + 8)) {
		r_error = "o patch está corrompido";
		return false;
	}
	Reader in(p_patch, 4, end);
	const uint64_t source_size = in.number(), target_size = in.number();
	in.skip(in.number());
	if (in.failed || target_size > MAX_ROM_SIZE) {
		r_error = "o patch está corrompido";
		return false;
	}
	if (source_size != p_rom.size() || get_crc32(p_rom.data(), p_rom.size()) != read_little_endian(p_patch, end)) {
		r_error = "este patch não foi feito para a ROM americana (US) original";
		return false;
	}
	r_rom.assign(target_size, 0);
	uint64_t out = 0;
	int64_t source_at = 0, target_at = 0;
	while (in.left() > 0 && !in.failed) {
		const uint64_t action = in.number(), length = (action >> 2) + 1;
		if (length > target_size - out) {
			in.failed = true;
			break;
		}
		switch (action & 3) {
			case 0: // The same as the original there
				if (out + length > source_size) {
					in.failed = true;
					break;
				}
				std::memcpy(&r_rom[out], &p_rom[out], length);
				out += length;
				break;
			case 1:
				for (uint64_t i = 0; i < length; i++) {
					r_rom[out++] = in.byte();
				}
				break;
			default: {
				const uint64_t move = in.number();
				const int64_t offset = static_cast<int64_t>(move >> 1) * (move & 1 ? -1 : 1);
				const bool from_source = (action & 3) == 2;
				int64_t &from = from_source ? source_at : target_at;
				const std::vector<uint8_t> &data = from_source ? p_rom : r_rom;
				from += offset;
				if (from < 0 || static_cast<uint64_t>(from) + length > data.size() ||
						(!from_source && static_cast<uint64_t>(from) >= out)) {
					in.failed = true;
					break;
				}
				for (uint64_t i = 0; i < length; i++) { // It may repeat what it is writing
					r_rom[out++] = data[from++];
				}
			}
		}
	}
	if (in.failed || out != target_size || get_crc32(r_rom.data(), r_rom.size()) != read_little_endian(p_patch, end + 4)) {
		r_error = "o patch está corrompido";
		return false;
	}
	return true;
}

bool apply_ips(const std::vector<uint8_t> &p_rom, const std::vector<uint8_t> &p_patch, std::vector<uint8_t> &r_rom,
		std::string &r_error) {
	constexpr uint32_t END = 0x454F46; // "EOF"
	Reader in(p_patch, 5, p_patch.size());
	r_rom = p_rom;
	while (!in.failed) {
		const uint32_t at = in.big_endian(3);
		if (at == END) {
			if (in.left() == 3) {
				r_rom.resize(in.big_endian(3));
			}
			return true;
		}
		uint32_t length = in.big_endian(2);
		const bool repeated = length == 0;
		if (repeated) {
			length = in.big_endian(2);
		}
		const uint32_t value = repeated ? in.byte() : 0;
		if (in.failed || (!repeated && length > in.left())) {
			break;
		}
		if (r_rom.size() < at + length) {
			r_rom.resize(at + length);
		}
		for (uint32_t i = 0; i < length; i++) {
			r_rom[at + i] = repeated ? value : in.byte();
		}
	}
	r_error = "o patch está corrompido";
	return false;
}

} // namespace

bool rom_normalize(std::vector<uint8_t> &r_rom) {
	if (r_rom.size() < 0x100000 || r_rom.size() > MAX_ROM_SIZE || r_rom.size() % 4 != 0) {
		return false;
	}
	// The first byte is always 0x80. The rest of the word is up to each ROM
	if (r_rom[0] == 0x80) {
		return true;
	}
	if (r_rom[1] == 0x80) { // .v64
		for (size_t i = 0; i < r_rom.size(); i += 2) {
			std::swap(r_rom[i], r_rom[i + 1]);
		}
		return true;
	}
	if (r_rom[3] == 0x80) { // .n64
		for (size_t i = 0; i < r_rom.size(); i += 4) {
			std::swap(r_rom[i], r_rom[i + 3]);
			std::swap(r_rom[i + 1], r_rom[i + 2]);
		}
		return true;
	}
	return false;
}

bool rom_apply_patch(const std::vector<uint8_t> &p_rom, const std::vector<uint8_t> &p_patch, std::vector<uint8_t> &r_rom,
		std::string &r_error) {
	if (p_patch.size() > 19 && std::memcmp(p_patch.data(), "BPS1", 4) == 0) {
		return apply_bps(p_rom, p_patch, r_rom, r_error);
	}
	if (p_patch.size() > 8 && std::memcmp(p_patch.data(), "PATCH", 5) == 0) {
		return apply_ips(p_rom, p_patch, r_rom, r_error);
	}
	r_error = "o arquivo não é um patch .bps ou .ips";
	return false;
}
