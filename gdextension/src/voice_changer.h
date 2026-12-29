#pragma once

#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

namespace godot {

// Changes who says a line and keeps its rhythm and syllables: only the size of the throat, the
// pitch and the timbre change. Can run outside the main thread.
class VoiceChanger : public Object {
	GDCLASS(VoiceChanger, Object)

public:
	static constexpr int RATE = 32000;

	// A line, in 16-bit mono samples, with its pitch sliding from one semitone to another, as the
	// game plays it. Comes out at RATE.
	static PackedByteArray play(const PackedByteArray &p_samples, double p_rate, double p_from, double p_to);

	// p_tract: how many times the resonances go up (above 1 for a smaller throat). 440 Hz becomes
	// p_tone, and intervals are multiplied by p_range. p_timbre: gain in dB around each one of
	// the BANDS. Goes in and comes out at RATE.
	static PackedByteArray change(const PackedByteArray &p_samples, double p_tract, double p_tone, double p_range,
			const PackedFloat32Array &p_timbre);

	// Gives lines the timbre of a speaker, from recordings of them saying other things: at each
	// moment, that of the recorded moments that sound most alike. p_tract as in change();
	// p_likeness: from 0, only the usual balance of the speaker, to 1, only what was recorded.
	// Arrays of samples at RATE, and gives back as many lines as it got.
	static Array imitate(const Array &p_lines, const Array &p_speaker, double p_tract, double p_likeness);

protected:
	static void _bind_methods();
};

} // namespace godot
