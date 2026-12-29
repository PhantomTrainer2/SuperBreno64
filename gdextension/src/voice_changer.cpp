#include "voice_changer.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <complex>
#include <cstring>
#include <utility>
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

// The spectrum of a voice, every FRAME_HOP. Without the harmonics, which belong to the pitch
constexpr int FRAME = 1024;
constexpr int FRAME_HOP = RATE / 200;
constexpr int BINS = FRAME / 2 + 1;
constexpr int SHAPES = 32;
constexpr int COMPARED = 26; // Up to 5 kHz: above that, the recordings of the N64 differ too much
constexpr double SHAPES_FROM = 150.0;
constexpr double SHAPES_TO = 9000.0;
constexpr int NEIGHBOURS = 6;

using Complex = std::complex<double>;
using Spectrum = std::array<float, BINS>; // In dB
using Shape = std::array<float, SHAPES>; // In dB, around the level of the frame

struct Frame {
	Spectrum spectrum;
	Shape shape;
	float level;
	double loudness;
	double tone;
	bool voiced;
};

// How one voice usually sounds, without pitch [0] and with it [1]
struct Habits {
	std::array<Shape, 2> mean{}, spread{};
};

void transform(std::array<Complex, FRAME> &r_values, bool p_back) {
	for (int i = 1, j = 0; i < FRAME; i++) {
		int bit = FRAME >> 1;
		for (; j & bit; bit >>= 1) {
			j ^= bit;
		}
		j ^= bit;
		if (i < j) {
			std::swap(r_values[i], r_values[j]);
		}
	}
	for (int size = 2; size <= FRAME; size <<= 1) {
		const Complex turn = std::polar(1.0, (p_back ? 2.0 : -2.0) * PI / size);
		for (int i = 0; i < FRAME; i += size) {
			Complex w = 1.0;
			for (int j = i; j < i + size / 2; j++) {
				const Complex odd = r_values[j + size / 2] * w;
				r_values[j + size / 2] = r_values[j] - odd;
				r_values[j] += odd;
				w *= turn;
			}
		}
	}
}

double mix(double p_from, double p_to, double p_amount) {
	return p_from + (p_to - p_from) * p_amount;
}

float at_bin(const Spectrum &p_spectrum, double p_bin) {
	const int i = std::clamp(int(p_bin), 0, BINS - 2);
	return float(mix(p_spectrum[i], p_spectrum[i + 1], std::clamp(p_bin - i, 0.0, 1.0)));
}

double shape_edge(double p_index) {
	return SHAPES_FROM * std::pow(SHAPES_TO / SHAPES_FROM, p_index / SHAPES);
}

std::vector<Frame> listen(const Wave &p_wave, double p_tract) {
	const std::vector<double> tones = track(p_wave);
	std::vector<Frame> frames(p_wave.size() / FRAME_HOP + 1);
	for (size_t step = 0; step < frames.size(); step++) {
		Frame &frame = frames[step];
		const double tone = tones[std::min(step, tones.size() - 1)];
		frame.tone = tone;
		frame.voiced = tone > 0.0;
		const double pitch = frame.voiced ? tone : 220.0;
		const int half = std::clamp(int(1.5 * RATE / pitch), 160, FRAME / 2 - 1);
		std::array<Complex, FRAME> values{};
		double energy = 0.0;
		for (int i = 0; i < 2 * half; i++) {
			const ptrdiff_t from = ptrdiff_t(step * FRAME_HOP) - half + i;
			if (from >= 0 && from < ptrdiff_t(p_wave.size())) {
				const double value = p_wave[from] * (0.5 - 0.5 * std::cos(2.0 * PI * (i + 0.5) / (2 * half)));
				values[i] = value;
				energy += value * value;
			}
		}
		frame.loudness = 10.0 * std::log10(energy / (2 * half) + 1e-11);
		transform(values, false);
		// The mean over one harmonic
		std::vector<double> sums(FRAME + 1, 0.0);
		for (int i = 0; i < FRAME; i++) {
			sums[i + 1] = sums[i] + std::norm(values[(i + FRAME / 2) % FRAME]) / (2 * half * 0.375) + 1e-11;
		}
		const double width = pitch * FRAME / RATE;
		const auto sum_to = [&](double p_at) {
			const int i = std::clamp(int(p_at), 0, FRAME - 1);
			return mix(sums[i], sums[i + 1], std::clamp(p_at - i, 0.0, 1.0));
		};
		for (int bin = 0; bin < BINS; bin++) {
			// Around half the rate there is nothing to hear
			const double center = std::min(bin + FRAME / 2 + 0.5, FRAME - width / 2);
			frame.spectrum[bin] = float(10.0 * std::log10((sum_to(center + width / 2) - sum_to(center - width / 2)) / width));
		}
		double level = 0.0;
		for (int i = 0; i < SHAPES; i++) {
			double sum = 0.0;
			for (int part = 0; part < 5; part++) {
				sum += at_bin(frame.spectrum, shape_edge(i + part / 4.0) / p_tract * FRAME / RATE);
			}
			frame.shape[i] = float(sum / 5.0);
			level += i < COMPARED ? sum / 5.0 / COMPARED : 0.0;
		}
		frame.level = float(level);
		for (float &value : frame.shape) {
			value -= frame.level;
		}
	}
	return frames;
}

// Only what can be heard
std::vector<Frame> keep_loud(std::vector<Frame> p_frames) {
	double loudest = -1e9;
	for (const Frame &frame : p_frames) {
		loudest = std::max(loudest, frame.loudness);
	}
	p_frames.erase(std::remove_if(p_frames.begin(), p_frames.end(),
						   [&](const Frame &p_frame) { return p_frame.loudness < loudest - 28.0; }),
			p_frames.end());
	return p_frames;
}

Habits get_habits(const std::vector<Frame> &p_frames) {
	Habits habits;
	for (int voiced = 0; voiced < 2; voiced++) {
		for (int i = 0; i < SHAPES; i++) {
			double sum = 0.0, squares = 0.0;
			int count = 0;
			for (const Frame &frame : p_frames) {
				if (frame.voiced == bool(voiced)) {
					sum += frame.shape[i];
					squares += double(frame.shape[i]) * frame.shape[i];
					count++;
				}
			}
			const double mean = count > 0 ? sum / count : 0.0;
			habits.mean[voiced][i] = float(mean);
			habits.spread[voiced][i] = float(count > 1 ? std::max(std::sqrt(std::max(squares / count - mean * mean, 0.0)), 0.5) : 1.0);
		}
	}
	return habits;
}

Shape compare_shape(const Frame &p_frame, const Habits &p_habits) {
	Shape shape;
	for (int i = 0; i < SHAPES; i++) {
		shape[i] = (p_frame.shape[i] - p_habits.mean[p_frame.voiced][i]) / p_habits.spread[p_frame.voiced][i];
	}
	return shape;
}

// Hanning-weighted mean of each frame with the ones around it
std::vector<Spectrum> smooth(const std::vector<Spectrum> &p_spectra, int p_reach) {
	std::vector<Spectrum> result(p_spectra.size());
	const int count = int(p_spectra.size());
	for (int at = 0; at < count; at++) {
		Spectrum sum{};
		float total = 0.0f;
		for (int i = -p_reach; i <= p_reach; i++) {
			const float weight = float(0.5 + 0.5 * std::cos(PI * i / (p_reach + 1)));
			const Spectrum &other = p_spectra[std::clamp(at + i, 0, count - 1)];
			for (int bin = 0; bin < BINS; bin++) {
				sum[bin] += other[bin] * weight;
			}
			total += weight;
		}
		for (float &value : sum) {
			value /= total;
		}
		result[at] = sum;
	}
	return result;
}

// Turns each frame up and down by p_gains, in dB
Wave filter(const Wave &p_wave, const std::vector<Spectrum> &p_gains) {
	const int count = int(p_wave.size());
	constexpr int REACH = 2 * FRAME_HOP;
	Wave result(count, 0.0f);
	for (size_t step = 0; step < p_gains.size(); step++) {
		const int center = int(step) * FRAME_HOP;
		std::array<Complex, FRAME> values{};
		for (int i = std::max(-REACH, -center); i < REACH && center + i < count; i++) {
			values[FRAME / 2 + i] = p_wave[center + i] * (0.5 + 0.5 * std::cos(PI * i / REACH));
		}
		transform(values, false);
		for (int bin = 0; bin < BINS; bin++) {
			const double gain = std::pow(10.0, p_gains[step][bin] / 20.0);
			values[bin] *= gain;
			if (bin > 0 && bin < FRAME / 2) {
				values[FRAME - bin] *= gain;
			}
		}
		transform(values, true);
		for (int i = std::max(-FRAME / 2, -center); i < FRAME / 2 && center + i < count; i++) {
			result[center + i] += float(values[FRAME / 2 + i].real() / FRAME / 2.0);
		}
	}
	return result;
}

void follow_loudness(Wave &r_wave, const Wave &p_source, float p_least, float p_most) {
	const Wave before = get_loudness(p_source), after = get_loudness(r_wave);
	const float loudest = *std::max_element(before.begin(), before.end());
	for (size_t i = 0; i < r_wave.size(); i++) {
		r_wave[i] *= std::clamp(before[i] / (after[i] + loudest * 0.001f), p_least, p_most);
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
	follow_loudness(wave, source, 0.3f, 3.0f);
	for (int i = 0; i < std::min(int(p_timbre.size()), int(BANDS.size())); i++) {
		color(wave, BANDS[i], p_timbre[i]);
	}
	return write(wave);
}

Array VoiceChanger::imitate(const Array &p_lines, const Array &p_speaker, double p_tract, double p_likeness) {
	std::vector<Frame> speaker;
	for (int i = 0; i < p_speaker.size(); i++) {
		const std::vector<Frame> loud = keep_loud(listen(read(p_speaker[i]), 1.0));
		speaker.insert(speaker.end(), loud.begin(), loud.end());
	}
	std::vector<Wave> waves;
	std::vector<std::vector<Frame>> lines;
	std::vector<Frame> all;
	for (int i = 0; i < p_lines.size(); i++) {
		waves.push_back(read(p_lines[i]));
		lines.push_back(listen(waves.back(), p_tract));
		const std::vector<Frame> loud = keep_loud(lines.back());
		all.insert(all.end(), loud.begin(), loud.end());
	}
	if (speaker.empty() || all.empty()) {
		return p_lines;
	}
	const Habits hers = get_habits(speaker), theirs = get_habits(all);
	std::vector<Shape> shapes;
	for (const Frame &frame : speaker) {
		shapes.push_back(compare_shape(frame, hers));
	}
	Array result;
	for (size_t line = 0; line < lines.size(); line++) {
		std::vector<Spectrum> own, wanted;
		for (const Frame &frame : lines[line]) {
			// The moments of the speaker that sound most like this one
			const Shape shape = compare_shape(frame, theirs);
			std::vector<std::pair<float, int>> found;
			for (size_t i = 0; i < speaker.size(); i++) {
				if (speaker[i].voiced == frame.voiced) {
					float distance = 0.0f;
					for (int band = 0; band < COMPARED; band++) {
						const float away = shapes[i][band] - shape[band];
						distance += away * away;
					}
					found.push_back({ distance / COMPARED, int(i) });
				}
			}
			const int count = std::min(NEIGHBOURS, int(found.size()));
			std::partial_sort(found.begin(), found.begin() + count, found.end());
			Spectrum target{};
			double total = 0.0;
			for (int i = 0; i < count; i++) {
				const Frame &other = speaker[found[i].second];
				const double weight = 1.0 / (found[i].first + 0.05);
				for (int bin = 0; bin < BINS; bin++) {
					target[bin] += float((other.spectrum[bin] - other.level) * weight);
				}
				total += weight;
			}
			// The rest is the line itself, with the throat and the usual balance of the speaker
			const double amount = count > 0 ? p_likeness : 0.0;
			for (int bin = 0; bin < BINS; bin++) {
				const double band = std::clamp(std::log(std::max(bin, 1) * double(RATE) / FRAME / SHAPES_FROM) / std::log(SHAPES_TO / SHAPES_FROM) * SHAPES - 0.5, 0.0, SHAPES - 1.0);
				const int i = std::min(int(band), SHAPES - 2);
				const double balance = mix(hers.mean[frame.voiced][i] - theirs.mean[frame.voiced][i],
						hers.mean[frame.voiced][i + 1] - theirs.mean[frame.voiced][i + 1], band - i);
				const double rest = at_bin(frame.spectrum, bin / p_tract) - frame.level + balance;
				target[bin] = float(mix(rest, count > 0 ? target[bin] / total : 0.0, amount) + frame.level);
			}
			own.push_back(frame.spectrum);
			wanted.push_back(target);
		}
		own = smooth(own, 1);
		wanted = smooth(wanted, 3);
		for (size_t i = 0; i < own.size(); i++) {
			// Below the pitch there is only the hum of the recordings
			const double lowest = std::max(lines[line][i].tone * 0.7, 140.0) * FRAME / RATE;
			for (int bin = 0; bin < BINS; bin++) {
				wanted[i][bin] = std::clamp(wanted[i][bin] - own[i][bin], -30.0f, bin < lowest ? -12.0f : 15.0f);
			}
		}
		Wave wave = filter(waves[line], wanted);
		if (!wave.empty()) {
			follow_loudness(wave, waves[line], 0.2f, 5.0f);
		}
		result.push_back(write(wave));
	}
	return result;
}

void VoiceChanger::_bind_methods() {
	ClassDB::bind_static_method("VoiceChanger", D_METHOD("play", "samples", "rate", "from", "to"), &VoiceChanger::play);
	ClassDB::bind_static_method("VoiceChanger", D_METHOD("change", "samples", "tract", "tone", "range", "timbre"), &VoiceChanger::change);
	ClassDB::bind_static_method("VoiceChanger", D_METHOD("imitate", "lines", "speaker", "tract", "likeness"), &VoiceChanger::imitate);
	BIND_CONSTANT(RATE);
}

} // namespace godot
