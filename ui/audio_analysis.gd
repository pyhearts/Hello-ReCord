extends RefCounted

const BINS_PER_SECOND := 250
const BLOCK_BINS := 25
var thread := Thread.new()
var cancel := Semaphore.new()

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
	var peaks := PackedFloat32Array()
	var rms := PackedFloat32Array()
	var bins := ceili(length * BINS_PER_SECOND)
	var maximum := 0.0
	var max_peak := 0.0
	decoder.start(0.0)
	for base in range(0, bins, BLOCK_BINS):
		if cancel.try_wait() or not decoder.is_playing(): break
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
				var power := frames[i].length_squared() * 0.5
				peak = maxf(peak, power)
				sum += power
			peaks.append(sqrt(peak))
			max_peak = maxf(max_peak, peaks[-1])
			rms.append(sqrt(sum / (last - first)))
			maximum = maxf(maximum, rms[-1])
	decoder.stop()
	return {"peaks":peaks, "rms":rms, "peak":max_peak, "onset":_detect(rms, maximum)}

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
