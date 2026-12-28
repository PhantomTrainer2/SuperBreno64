#include "voice_changer.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <vector>

#include <godot_cpp/core/class_db.hpp>

namespace godot {
namespace {

using Wave = std::vector<float>;

constexpr double PI = 3.14159265358979323846;
constexpr int RATE = VoiceChanger::RATE;
// Pitch is searched at half the rate: that is enough and costs a quarter
constexpr int TRACK_RATE = RATE / 2;
constexpr int TRACK_HOP = TRACK_RATE / 200;
constexpr int TRACK_WINDOW = TRACK_RATE * 3 / 100;
constexpr double LOWEST = 75.0;
constexpr double HIGHEST = 850.0;
// Where there is no pitch (an H, an S), short pieces instead of periods
constexpr double NOISE_STEP = 0.004 * RATE;
constexpr double NOISE_HALF = 0.006 * RATE;
constexpr std::array<double, 7> BANDS = { 300, 600, 1100, 1900, 3000, 4600, 6500 };

Wave read(const PackedByteArray &p_samples) {
	Wave wave(p_samples.size() / 2);
	for (size_t i = 0; i < wave.size(); i++) {
		int16_t sample;
		std::memcpy(&sample, p_samples.ptr() + i * 2, 2);
		wave[i] = sample / 32768.0f;
	}
	return wave;
}

PackedByteArray write(const Wave &p_wave) {
	float peak = 1e-6f;
	for (float sample : p_wave) {
		peak = std::max(peak, std::abs(sample));
	}
	PackedByteArray bytes;
	bytes.resize(p_wave.size() * 2);
	uint8_t *out = bytes.ptrw();
	for (size_t i = 0; i < p_wave.size(); i++) {
		const int16_t sample = int16_t(std::lround(p_wave[i] / peak * 30000.0f));
		std::memcpy(out + i * 2, &sample, 2);
	}
	return bytes;
}

float sample_at(const Wave &p_wave, double p_at) {
	const double floor = std::floor(p_at);
	const ptrdiff_t i = ptrdiff_t(floor);
	if (i < 0 || i + 1 >= ptrdiff_t(p_wave.size())) {
		return 0.0f;
	}
	const float amount = float(p_at - floor);
	return p_wave[i] + (p_wave[i + 1] - p_wave[i]) * amount;
}

// Second-order Butterworth, both ways, so that the wave is not delayed
Wave soften(const Wave &p_wave, double p_cutoff, double p_rate) {
	const double k = std::tan(PI * p_cutoff / p_rate);
	const double norm = 1.0 / (1.0 + std::sqrt(2.0) * k + k * k);
	const double b = k * k * norm;
	const double a1 = 2.0 * (k * k - 1.0) * norm;
	const double a2 = (1.0 - std::sqrt(2.0) * k + k * k) * norm;
	Wave wave = p_wave;
	for (int pass = 0; pass < 2; pass++) {
		double z1 = 0.0, z2 = 0.0;
		for (float &sample : wave) {
			const double in = sample;
			const double out = b * in + z1;
			z1 = 2.0 * b * in - a1 * out + z2;
			z2 = b * in - a2 * out;
			sample = float(out);
		}
		std::reverse(wave.begin(), wave.end());
	}
	return wave;
}

// The pitch at every TRACK_HOP, in Hz, or 0 where there is none. Among the candidates of each
// step, takes the path with the smallest jumps: without that the pitch skips octaves.
std::vector<double> track(const Wave &p_wave) {
	const Wave soft = soften(p_wave, TRACK_RATE * 0.4, RATE);
	Wave wave(p_wave.size() / 2 + 2 * TRACK_WINDOW, 0.0f);
	for (size_t i = 0; i < p_wave.size() / 2; i++) {
		wave[i + TRACK_WINDOW / 2] = soft[i * 2];
	}
	struct Candidate {
		double tone, cost;
		int before;
	};
	const int shortest = int(TRACK_RATE / HIGHEST), longest = int(TRACK_RATE / LOWEST);
	const size_t count = p_wave.size() / 2 / TRACK_HOP + 1;
	std::vector<std::vector<Candidate>> steps(count);
	std::vector<double> loudness(count);
	Wave piece(TRACK_WINDOW), window(TRACK_WINDOW);
	for (int i = 0; i < TRACK_WINDOW; i++) {
		window[i] = float(0.5 - 0.5 * std::cos(2.0 * PI * (i + 0.5) / TRACK_WINDOW));
	}
	std::vector<double> shape(longest + 2), scores(longest + 2);
	for (int lag = 0; lag <= longest + 1; lag++) {
		for (int i = 0; i + lag < TRACK_WINDOW; i++) {
			shape[lag] += window[i] * window[i + lag];
		}
	}
	for (size_t step = 0; step < count; step++) {
		const float *from = &wave[std::min(step * TRACK_HOP, wave.size() - TRACK_WINDOW)];
		double mean = 0.0;
		for (int i = 0; i < TRACK_WINDOW; i++) {
			mean += from[i];
		}
		mean /= TRACK_WINDOW;
		for (int i = 0; i < TRACK_WINDOW; i++) {
			piece[i] = float(from[i] - mean) * window[i];
			loudness[step] += (from[i] - mean) * (from[i] - mean);
		}
		loudness[step] = std::sqrt(loudness[step]);
		const auto correlate = [&](int p_lag) {
			float sum = 0.0f;
			for (int i = 0; i + p_lag < TRACK_WINDOW; i++) {
				sum += piece[i] * piece[i + p_lag];
			}
			return sum / std::max(shape[p_lag], shape[0] * 0.02);
		};
		const double whole = std::max(correlate(0), 1e-12);
		for (int lag = shortest - 1; lag <= longest + 1; lag++) {
			scores[lag] = correlate(lag) / whole;
		}
		std::vector<Candidate> &found = steps[step];
		for (int lag = shortest; lag <= longest; lag++) {
			if (scores[lag] > 0.35 && scores[lag] > scores[lag - 1] && scores[lag] >= scores[lag + 1]) {
				const double bend = scores[lag - 1] - 2.0 * scores[lag] + scores[lag + 1];
				const double period = lag + 0.5 * (scores[lag - 1] - scores[lag + 1]) / bend;
				// A doubled period also matches: when in doubt, the shortest
				found.push_back({ TRACK_RATE / period, 0.027 * std::log2(period / shortest) - std::min(scores[lag], 1.0), 0 });
			}
		}
		std::sort(found.begin(), found.end(), [](const Candidate &a, const Candidate &b) { return a.cost < b.cost; });
		if (found.size() > 6) {
			found.resize(6);
		}
		found.push_back({ 0.0, -0.52, 0 });
		if (step == 0) {
			continue;
		}
		for (Candidate &candidate : found) {
			double best = 1e30;
			for (size_t i = 0; i < steps[step - 1].size(); i++) {
				const Candidate &last = steps[step - 1][i];
				double jump = 0.0;
				if ((last.tone == 0.0) != (candidate.tone == 0.0)) {
					jump = 0.25;
				} else if (candidate.tone != 0.0) {
					jump = 0.9 * std::abs(std::log2(candidate.tone / last.tone));
				}
				if (last.cost + jump < best) {
					best = last.cost + jump;
					candidate.before = int(i);
				}
			}
			candidate.cost += best;
		}
	}
	std::vector<double> tones(count);
	int at = int(std::min_element(steps[count - 1].begin(), steps[count - 1].end(),
						 [](const Candidate &a, const Candidate &b) { return a.cost < b.cost; })
			- steps[count - 1].begin());
	const double loudest = *std::max_element(loudness.begin(), loudness.end());
	for (size_t step = count; step-- > 0;) {
		tones[step] = loudness[step] < loudest * 0.02 ? 0.0 : steps[step][at].tone;
		at = steps[step][at].before;
	}
	return tones;
}

struct Mark {
	double at, half;
	bool voiced;
};

// Where each period of the voice starts: at the peaks of the wave without its treble
std::vector<Mark> find_marks(const Wave &p_wave, const std::vector<double> &p_tones) {
	const Wave soft = soften(p_wave, 900.0, RATE);
	const int count = int(p_wave.size());
	std::vector<Mark> marks;
	bool inside = false;
	double at = 0.0;
	while (at < count - 1) {
		const double tone = p_tones[std::min(size_t(at / 2 / TRACK_HOP), p_tones.size() - 1)];
		if (tone == 0.0) {
			marks.push_back({ at, NOISE_HALF, false });
			at += NOISE_STEP;
			inside = false;
			continue;
		}
		const double period = RATE / tone;
		if (!inside) {
			const int first = int(at), last = std::min(int(at + period) + 1, count);
			at = double(std::max_element(soft.begin() + first, soft.begin() + last) - soft.begin());
			inside = true;
		}
		marks.push_back({ at, period, true });
		const int first = std::max(int(at + period * 0.85), 1), last = std::min(int(at + period * 1.15) + 2, count - 1);
		if (last <= first + 1) {
			break;
		}
		const int peak = int(std::max_element(soft.begin() + first, soft.begin() + last) - soft.begin());
		const double bend = soft[peak - 1] - 2.0 * soft[peak] + soft[peak + 1];
		const double shift = bend != 0.0 ? std::clamp(0.5 * (soft[peak - 1] - soft[peak + 1]) / bend, -0.5, 0.5) : 0.0;
		at = std::max(peak + shift, at + period * 0.7);
	}
	return marks;
}

// The loudness around each sample
Wave get_loudness(const Wave &p_wave) {
	const int reach = RATE / 100;
	const int count = int(p_wave.size());
	std::vector<double> sums(count + 1, 0.0);
	for (int i = 0; i < count; i++) {
		sums[i + 1] = sums[i] + double(p_wave[i]) * p_wave[i];
	}
	Wave loudness(count);
	for (int i = 0; i < count; i++) {
		loudness[i] = float(std::sqrt(std::max(sums[std::min(i + reach, count)] - sums[std::max(i - reach, 0)], 0.0) / (2 * reach)));
	}
	return loudness;
}

void color(Wave &r_wave, double p_center, double p_gain) {
	const double a = std::pow(10.0, p_gain / 40.0);
	const double w = 2.0 * PI * p_center / RATE;
	const double alpha = std::sin(w) / 2.0; // Q = 1
	const double norm = 1.0 / (1.0 + alpha / a);
	const double b0 = (1.0 + alpha * a) * norm, b1 = -2.0 * std::cos(w) * norm, b2 = (1.0 - alpha * a) * norm;
	const double a2 = (1.0 - alpha / a) * norm;
	double z1 = 0.0, z2 = 0.0;
	for (float &sample : r_wave) {
		const double in = sample;
		const double out = b0 * in + z1;
		z1 = b1 * in - b1 * out + z2;
		z2 = b2 * in - a2 * out;
		sample = float(out);
	}
}

} // namespace

PackedByteArray VoiceChanger::play(const PackedByteArray &p_samples, double p_rate, double p_from, double p_to) {
	const Wave source = read(p_samples);
	const int count = int(source.size());
	Wave wave;
	double at = 0.0;
	while (at < count - 1) {
		// Windowed sinc interpolation, to avoid hiss
		const int center = int(at);
		double sum = 0.0;
		for (int i = std::max(center - 11, 0); i <= std::min(center + 12, count - 1); i++) {
			const double away = i - at;
			const double window = 0.5 + 0.5 * std::cos(PI * away / 12.5);
			sum += source[i] * window * (std::abs(away) < 1e-9 ? 1.0 : std::sin(PI * away) / (PI * away));
		}
		wave.push_back(float(sum));
		at += p_rate / RATE * std::pow(2.0, (p_from + (p_to - p_from) * at / count) / 12.0);
	}
	return write(wave);
}

PackedByteArray VoiceChanger::change(const PackedByteArray &p_samples, double p_tract, double p_tone, double p_range,
		const PackedFloat32Array &p_timbre) {
	const Wave source = read(p_samples);
	const int count = int(source.size());
	if (count < TRACK_WINDOW * 2 || p_tract <= 0.0) {
		return p_samples;
	}
	const std::vector<double> tones = track(source);
	const std::vector<Mark> marks = find_marks(source, tones);
	Wave wave(count, 0.0f);
	size_t near = 0;
	double at = marks[0].at;
	while (at < count) {
		while (near + 1 < marks.size() && std::abs(marks[near + 1].at - at) <= std::abs(marks[near].at - at)) {
			near++;
		}
		const Mark &mark = marks[near];
		double step = NOISE_STEP, half = mark.half, level = NOISE_STEP / NOISE_HALF;
		if (mark.voiced) {
			// The pitch of the neighbourhood, without the jitter of the measure
			const int middle = std::min(int(at / 2 / TRACK_HOP), int(tones.size()) - 1);
			double sum = 0.0;
			int found = 0;
			for (int i = std::max(middle - 2, 0); i <= std::min(middle + 2, int(tones.size()) - 1); i++) {
				if (tones[i] > 0.0) {
					sum += std::log(tones[i]);
					found++;
				}
			}
			const double tone = found > 0 ? std::exp(sum / found) : RATE / mark.half;
			step = RATE / (p_tone * std::pow(tone / 440.0, p_range));
			half = mark.half / p_tract;
			level = std::min(step / half, 1.6);
		}
		// Two periods of the voice, shrunk or stretched: changes the throat, not the pitch
		for (int i = std::max(int(std::ceil(at - half)), 0); i <= std::min(int(at + half), count - 1); i++) {
			const double away = i - at;
			wave[i] += float(sample_at(source, mark.at + away * p_tract) * (0.5 + 0.5 * std::cos(PI * away / half)) * level);
		}
		at += step;
	}
	const Wave before = get_loudness(source), after = get_loudness(wave);
	const float loudest = *std::max_element(before.begin(), before.end());
	for (int i = 0; i < count; i++) {
		wave[i] *= std::clamp(before[i] / (after[i] + loudest * 0.001f), 0.3f, 3.0f);
	}
	for (int i = 0; i < std::min(int(p_timbre.size()), int(BANDS.size())); i++) {
		color(wave, BANDS[i], p_timbre[i]);
	}
	return write(wave);
}

void VoiceChanger::_bind_methods() {
	ClassDB::bind_static_method("VoiceChanger", D_METHOD("play", "samples", "rate", "from", "to"), &VoiceChanger::play);
	ClassDB::bind_static_method("VoiceChanger", D_METHOD("change", "samples", "tract", "tone", "range", "timbre"), &VoiceChanger::change);
	BIND_CONSTANT(RATE);
}

} // namespace godot
