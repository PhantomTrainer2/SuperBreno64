#pragma once

#include <cstdint>
#include <string>
#include <vector>

// Puts a ROM in the byte order of the console (.z64), whichever of the three it is in.
// Returns false if it is not an N64 ROM.
bool rom_normalize(std::vector<uint8_t> &r_rom);

// Applies a .bps or .ips patch. r_error is only set when it returns false.
bool rom_apply_patch(const std::vector<uint8_t> &p_rom, const std::vector<uint8_t> &p_patch, std::vector<uint8_t> &r_rom,
		std::string &r_error);
