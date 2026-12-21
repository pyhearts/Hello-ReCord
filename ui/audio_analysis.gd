extends RefCounted

const Estimate = preload("res://core/beat_estimate.gd")
const Onsets = preload("res://core/onset_detector.gd")
const BINS_PER_SECOND := 250
const BLOCK_BINS := 25
const TARGET_DB := -18.0
const CACHE_PATH := "user://song_levels.cfg"
static var levels: ConfigFile
var thread := Thread.new()
var estimate := false
var progress := 0
var bpm_hint := 120.0
var cancel := Semaphore.new()

# Reuse the level across the menu, gameplay and editor without touching chart data.
static func cached_gain(path: String, stream: AudioStream) -> float:
	if not levels:
		levels = ConfigFile.new()
		levels.load(CACHE_PATH)
	var key := path.sha256_text()
	var stamp := FileAccess.get_modified_time(path)
	if levels.get_value(key, "modified", -1) == stamp and levels.get_value(key, "length_ms", -1) == roundi(stream.get_length() * 1000.0):
		return levels.get_value(key, "gain_db", NAN)
	return NAN

static func save_gain(path: String, stream: AudioStream, gain_db: float):
	if not is_nan(cached_gain(path, stream)): return
	var key := path.sha256_text()
	levels.set_value(key, "modified", FileAccess.get_modified_time(path))
	levels.set_value(key, "length_ms", roundi(stream.get_length() * 1000.0))
	levels.set_value(key, "gain_db", gain_db)
	levels.save(CACHE_PATH)

func begin(stream: AudioStream) -> Error:
	# Use a private decoder, independent of the editor's playback and seek position.
	var decoder := stream.instantiate_playback()
	if not decoder: return ERR_UNAVAILABLE
	return thread.start(_analyze.bind(decoder, stream.get_length(), int(AudioServer.get_mix_rate())))

func stop():
	if thread.is_started():
		cancel.post()
		thread.wait_to_finish()

func _analyze(decoder: AudioStreamPlayback, length: float, rate: int) -> Dictionary:
	var detector := Onsets.new() if estimate else null
	var peaks := PackedFloat32Array()
	var rms := PackedFloat32Array()
	var bins := ceili(length * BINS_PER_SECOND)
	if detector: detector.layers.audio = preload("res://core/part_audio.gd").new(bins)
	var maximum := 0.0
	var max_peak := 0.0
	var channel_peak := 0.0
	decoder.start(0.0)
	for base in range(0, bins, BLOCK_BINS):
		if cancel.try_wait():
			decoder.stop()
			return {}
		if not decoder.is_playing(): break
		if detector: progress = base*99/bins
		var start := base * rate / BINS_PER_SECOND
		var frames := decoder.mix_audio(1.0, (base + BLOCK_BINS) * rate / BINS_PER_SECOND - start)
		if frames.is_empty(): break
		for b in range(base, mini(bins, base + BLOCK_BINS)):
			var first := b * rate / BINS_PER_SECOND - start
			var last := mini(frames.size(), (b + 1) * rate / BINS_PER_SECOND - start)
			if last <= first: break
			var peak := 0.0
			var sum := 0.0
			for i in range(first, last):
				var sample := frames[i]
				var power := sample.length_squared() * 0.5
				channel_peak = maxf(channel_peak, maxf(absf(sample.x), absf(sample.y)))
				peak = maxf(peak, power)
				sum += power
			if detector: detector.push(frames,first,last,sum)
			peaks.append(sqrt(peak))
			max_peak = maxf(max_peak, peaks[-1])
			rms.append(sqrt(sum / (last - first)))
			maximum = maxf(maximum, rms[-1])
	var onset := -1.0
	if not cancel.try_wait():
		var coarse := _detect(rms, maximum)
		if coarse >= 0:
			# Recheck just the onset at sample resolution. The waveform and
			# beat estimator still need only 250 bins per second.
			var first := maxi(0,coarse - 80)
			decoder.stop()
			decoder.start(first / 1000.0)
			var detail := decoder.mix_audio(1.0, ceili(rate * 0.1))
			onset = _refine(detail, rate, first, coarse, maxf(0.0001,maximum * 0.018))
	decoder.stop()
	var attacks := detector.finish(rms) if detector else {}
	if cancel.try_wait(): return {}
	var sections := Estimate.sections(attacks.bins,attacks.strengths,length,bpm_hint) if detector and not cancel.try_wait() else []
	return {"estimate":Estimate.estimate(rms) if estimate and not cancel.try_wait() else {}, "peaks":peaks, "rms":rms, "peak":max_peak, "onset":onset,
		"sections":sections,
		"pitches":detector.layers.pitches if detector else PackedVector2Array(),
		"tracks":detector.layers.audio.finish() if detector else [],
		"attacks":attacks, "layers":detector.instruments if detector else PackedVector3Array(),
		"gain_db":_gain_db(rms, channel_peak)}

# Use one gain per song so the dynamics inside the track stay intact.
# Gate 100 ms blocks first at -70 dB, then at 10 dB below the active mean.
static func _gain_db(rms: PackedFloat32Array, peak: float) -> float:
	var blocks := PackedFloat32Array()
	var total := 0.0
	for base in range(0, rms.size(), BLOCK_BINS):
		var end := mini(base + BLOCK_BINS, rms.size())
		var power := 0.0
		for i in range(base, end):
			power += rms[i] * rms[i]
		power /= end - base
		if power >= 1e-7:
			blocks.append(power)
			total += power
	if blocks.is_empty() or peak <= 0.0: return 0.0
	var gate := 0.1 * total / blocks.size()
	total = 0.0
	var active := 0
	for power in blocks:
		if power >= gate:
			total += power
			active += 1
	var correction := TARGET_DB - linear_to_db(sqrt(total / active))
	return minf(correction, minf(18.0, -1.0 - linear_to_db(peak)))

# Require sustained signal across three 4 ms windows, ignoring isolated clicks.
static func _detect(rms: PackedFloat32Array, maximum: float) -> int:
	if maximum < 0.0001: return -1
	var threshold := maxf(0.0001, maximum * 0.018)
	for i in range(rms.size() - 2):
		if rms[i] < threshold or rms[i+1] < threshold or rms[i+2] < threshold: continue
		var start := i
		while start > maxi(0, i - 4) and rms[start-1] >= threshold * 0.4:
			start -= 1
		return roundi(start * 1000.0 / BINS_PER_SECOND)
	return -1

static func _refine(frames: PackedVector2Array, rate: int, start_ms: int, coarse_ms: int, threshold: float) -> float:
	var first := maxi(0, floori((coarse_ms - start_ms - 4) * rate / 1000.0))
	var last := mini(frames.size(), ceili((coarse_ms - start_ms + 8) * rate / 1000.0))
	var gate := threshold * threshold * 0.32
	for i in range(first,last):
		if frames[i].length_squared() >= gate:
			return snappedf(start_ms + i * 1000.0 / rate, 0.001)
	return float(coarse_ms)
