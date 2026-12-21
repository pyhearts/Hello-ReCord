extends RefCounted

# Local mono practice tracks. One inverse FFT reconstructs two real signals
# (melody and bass) using the same soft masks as the displayed waveforms.
const N := 128
const STEP := 32
var fft := preload("res://core/window_fft.gd").new(N)
var spectra: Array[PackedVector2Array] = []
var overlap := PackedVector2Array()
var source := PackedVector2Array()
var tracks: Array[PackedByteArray] = []
var pos := -N/2
var previous := Vector2.ZERO

func _init(bins: int):
	overlap.resize(N)
	source.resize(bins*16)
	for channel in 3:
		var pcm := PackedByteArray()
		pcm.resize(bins*32 if channel==1 else bins*64)
		tracks.append(pcm)

func capture(spectrum: PackedVector2Array):
	spectra.append(spectrum.duplicate())

func synthesize(masks: PackedVector2Array):
	var frame: PackedVector2Array = spectra.pop_front()
	fft.spectrum[0] = Vector2.ZERO
	fft.spectrum[fft.reverse[N/2]] = Vector2.ZERO
	for k in range(1,N/2):
		var a := frame[k]
		var b := frame[N-k]
		# Unpack stereo. A slightly asymmetric downmix keeps antiphase
		# material audible. Reverse the bins for inverse transformation.
		var re := 0.3*(a.x+b.x)+0.2*(a.y+b.y)
		var im := 0.3*(a.y-b.y)+0.2*(b.x-a.x)
		var m := masks[k]
		fft.spectrum[fft.reverse[N-k]] = Vector2(re*m.x-im*m.y,im*m.x+re*m.y)
		fft.spectrum[fft.reverse[k]] = Vector2(re*m.x+im*m.y,re*m.y-im*m.x)
	fft.transform()
	# Four Hann windows overlap. Their squared sum is 1.5.
	for i in N:
		overlap[i] += fft.spectrum[i]*(fft.window[i]/(N*1.5))
	_write(STEP)
	overlap = overlap.slice(STEP)
	overlap.resize(N)

func _write(count: int):
	for i in count:
		var index := pos+i
		if index<0 or index>=source.size(): continue
		var v := overlap[i]
		tracks[1].encode_s16(index*2,clampi(roundi(v.y*32767),-32768,32767))
		# Keep the original high-frequency detail for percussion. Interpolate
		# both tonal tracks from their 4 kHz centers onto the 8 kHz source.
		for side in 2:
			var adjacent := overlap[i+1] if side else previous
			var tone := v.lerp(adjacent,0.25)
			var offset := index*4+side*2
			tracks[0].encode_s16(offset,clampi(roundi(tone.x*32767),-32768,32767))
			var residual := source[index][side]-tone.x-tone.y
			tracks[2].encode_s16(offset,clampi(roundi(residual*32767),-32768,32767))
		previous = v
	pos += count

func finish() -> Array:
	_write(mini(source.size()-pos,N-1))
	return tracks
