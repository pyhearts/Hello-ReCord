extends RefCounted

# Harmonic/percussive separation on the editor's stereo spectra. Each
# frame spans 32 ms, advances 8 ms and has a bin spacing of 31.25 Hz.
# Only a small sliding window of spectra is retained.
const RADIUS := 10
const HOP := 2
var history: Array[PackedFloat32Array] = []
var levels := PackedVector3Array()
const PartAudio = preload("res://core/part_audio.gd")
var audio: PartAudio
var pitches := PackedVector2Array()
var masks := PackedVector2Array()

func _init():
	masks.resize(64)

func push(frame: PackedFloat32Array):
	if history.is_empty():
		for i in RADIUS: history.append(frame)
	history.append(frame)
	if history.size() == RADIUS*2+1:
		levels.append(_separate())
		history.pop_front()

func _separate() -> Vector3:
	var frame := history[RADIUS]
	var melody := 0.0
	var bass := 0.0
	var drums := 0.0
	var peaks := Vector2.ZERO
	var bins := Vector2i.ZERO
	masks.fill(Vector2.ZERO)
	for k in range(1,frame.size()):
		var amplitude := frame[k]
		if amplitude < 0.00001: continue
		# A horizontal ridge persists over time. A vertical one spreads
		# across neighbouring frequencies, including low drum hits.
		var sustained := _median(history[0][k],history[5][k],amplitude,history[15][k],history[20][k])
		# Do not mirror bass peaks across DC into their own neighbourhood.
		var wide := _median(frame[k-4] if k>=4 else 0.0,frame[k-2] if k>=2 else 0.0,amplitude,
			frame[k+2] if k+2<frame.size() else 0.0,frame[k+4] if k+4<frame.size() else 0.0)
		# Short melodic notes can fall entirely between the 40 ms samples.
		# Keep narrow peaks that also persist in a nearer frame.
		if k>6 and wide<amplitude*0.25:
			var nearby := maxf(history[RADIUS-2][k],history[RADIUS+2][k])
			sustained = maxf(sustained,minf(amplitude,nearby))
		var transient := maxf(wide*1.5, (amplitude-sustained)*0.85)
		if k<=6:
			# A kick can be narrow in frequency but short on both sides.
			var shoulder := maxf(history[5][k],history[15][k])
			transient = maxf(transient,(amplitude-shoulder)*1.5)
		var mask := transient*transient/(transient*transient+sustained*sustained+1e-12)
		var power := amplitude*amplitude
		drums += power*mask
		var tonal := power*(1.0-mask)
		var upper := smoothstep(140.0,220.0,k*31.25)
		bass += tonal*(1.0-upper)
		melody += tonal*upper
		masks[k] = Vector2(upper,1.0-upper)*(1.0-mask)
		if k+1<frame.size() and amplitude>=frame[k-1] and amplitude>frame[k+1]:
			var part := 0 if upper>=0.5 else 1
			if tonal>peaks[part]:
				peaks[part] = tonal
				bins[part] = k
	if audio: audio.synthesize(masks)
	var notes := Vector2.ZERO
	for part in 2:
		var k := bins[part]
		var energy := melody if part==0 else bass
		if k<1 or peaks[part]<maxf(0.000001,energy*0.13+drums*0.035): continue
		var left := log(maxf(frame[k-1],1e-8))
		var right := log(maxf(frame[k+1],1e-8))
		var shift := 0.5*(right-left)/maxf(0.00001,2*log(frame[k])-left-right)
		var hz := 31.25*(k+clampf(shift,-0.5,0.5))
		notes[part] = roundf(69+12*log(hz/440.0)/log(2.0))
	pitches.append(notes)
	return Vector3(sqrt(melody),sqrt(bass),sqrt(drums))

# Median of five using compare/exchange, without allocating an array per bin.
static func _median(a: float, b: float, c: float, d: float, e: float) -> float:
	var low := maxf(minf(a,b),minf(c,d))
	var high := minf(maxf(a,b),maxf(c,d))
	return clampf(e,minf(low,high),maxf(low,high))

func finish(rms: PackedFloat32Array, treble: PackedFloat32Array) -> PackedVector3Array:
	var result := PackedVector3Array()
	if history.is_empty(): return result
	for i in RADIUS: push(history.back())
	history.clear()
	result.resize(rms.size())
	# Interpolate back onto the 4 ms waveform clock. The high-frequency
	# residual adds sharp cymbal attacks above the decimated spectrum.
	var baseline := 0.0
	for i in rms.size():
		var j := i/HOP
		var v := levels[j].lerp(levels[mini(j+1,levels.size()-1)],float(i%HOP)/HOP)
		var hit := maxf(0,treble[i]-baseline)
		baseline = lerpf(baseline,treble[i],0.12)
		v.z = sqrt(v.z*v.z+hit*hit)
		# Limit window smearing into silence on either side of an attack.
		var local := maxf(rms[i],rms[maxi(0,i-1)])
		result[i] = v.limit_length(local*1.6)
	return result
