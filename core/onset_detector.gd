extends RefCounted

# The editor already decodes in 4 ms bins. Reduce each to 16 stereo
# samples, keeping the discarded high-frequency energy for hats and clicks.
const SAMPLES := 16
const N := 128
const Layers = preload("res://core/wave_layers.gd")
const HOP := Layers.HOP
var layers := Layers.new()
var instruments := PackedVector3Array()
var fft := preload("res://core/window_fft.gd").new(N)
var previous := PackedFloat32Array()
var buffer := PackedVector2Array()
var treble := PackedFloat32Array()
var changes := PackedFloat32Array()

func _init():
	previous.resize(N / 2)
	buffer.resize(N / 2)

func push(frames: PackedVector2Array, first: int, last: int, power: float):
	var start := first
	var high := power
	for j in range(1,SAMPLES+1):
		var end := first + (last-first)*j/SAMPLES
		var sum := Vector2.ZERO
		var middle := (start+end)/2
		for i in range(start,middle): sum += frames[i]
		var left := sum
		for i in range(middle,end): sum += frames[i]
		if layers.audio:
			var mono := Vector2(0.6,0.4)
			layers.audio.source[treble.size()*SAMPLES+j-1] = Vector2(
				left.dot(mono)/maxi(1,middle-start),(sum-left).dot(mono)/maxi(1,end-middle))
		var sample := sum / maxi(1,end-start)
		buffer.append(sample)
		high -= 0.5 * sample.length_squared() * (end-start)
		start = end
	treble.append(sqrt(maxf(0,high/(last-first))))
	if buffer.size() >= N: _frame()

func _frame():
	for i in N:
		fft.spectrum[fft.reverse[i]] = buffer[i] * fft.window[i]
	fft.transform()
	# Mirrored bin powers sum both channels, even with opposite phase.
	# Positive differences preserve new tones underneath a loud sustained one.
	var flux := 0.0
	for k in range(1,N/2):
		var power := fft.spectrum[k].length_squared() + fft.spectrum[N-k].length_squared()
		var level := sqrt(power) / (N*0.5)
		var rise := maxf(0,level-previous[k])
		flux += rise*rise / (level+0.006)
		previous[k] = level
	changes.append(flux)
	if layers.audio: layers.audio.capture(fft.spectrum)
	layers.push(previous.duplicate())
	buffer = buffer.slice(SAMPLES*HOP)

# Return unquantized 4 ms indices and relative strengths. The guide must
# move against the grid as the chart author adjusts BPM and offset.
func finish(rms: PackedFloat32Array) -> Dictionary:
	var times := PackedInt32Array()
	var strengths := PackedFloat32Array()
	var result := {"bins":times,"strengths":strengths}
	if rms.is_empty(): return result
	buffer.resize(buffer.size()+N/2)
	while buffer.size() >= N: _frame()
	instruments = layers.finish(rms,treble)
	var maximum := 0.0
	for level in rms: maximum = maxf(maximum,level)
	var gate := maxf(0.0001,maximum*0.012)
	# Bass oscillations make individual RMS windows jump even at constant
	# volume. Prefer a rise above the last 24 ms, including treble attacks.
	var edges := PackedFloat32Array()
	for i in rms.size():
		var low := 0.0
		var high := 0.0
		for j in range(maxi(0,i-6),i):
			low = maxf(low,rms[j])
			high = maxf(high,treble[j])
		edges.append(maxf(0,rms[i]-low) + 2.0*maxf(0,treble[i]-high))
	var positions := PackedInt32Array()
	for j in changes.size():
		var center := mini(j*HOP,rms.size()-1)
		var at := center
		for i in range(maxi(0,center-1),mini(rms.size(),center+2)):
			if edges[i] > edges[at]+gate: at = i
		changes[j] += 0.5*edges[at]
		positions.append(at)
	# Compare each peak to the surrounding half-second, not the song's
	# loudest section. Merge neighbouring peaks from a single attack.
	var last_score := 0.0
	for j in changes.size():
		var v := changes[j]
		if j>0 and v <= changes[j-1]: continue
		if j+1<changes.size() and v < changes[j+1]: continue
		var at := positions[j]
		if rms[at] < gate: continue
		# A sudden release spreads energy into adjacent FFT bins too.
		if at>=4 and at+4<rms.size() and rms[at+4]<rms[at-4]*0.2 and rms[at+3]<rms[at-3]*0.2: continue
		var local := changes.slice(maxi(0,j-31),mini(changes.size(),j+32))
		local.sort()
		var floor_level := local[local.size()/2]
		var spread := local[local.size()*3/4]-floor_level
		var score := (v-floor_level) / maxf(maximum*0.06,spread*1.6)
		if score < 1.0: continue
		if not times.is_empty() and at-times[-1] < 12:
			if score <= last_score: continue
			times.resize(times.size()-1)
			strengths.resize(strengths.size()-1)
		times.append(at)
		strengths.append(clampf(score*0.25,0.0,1.0))
		last_score = score
	return result
