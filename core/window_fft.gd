extends RefCounted

# Reusable Hann window and radix-2 FFT. Callers fill the bit-reversed
# input in place, so analysing a long song needs no per-frame allocations.
var window := PackedFloat32Array()
var reverse := PackedInt32Array()
var roots := PackedVector2Array()
var spectrum := PackedVector2Array()

func _init(n: int):
	window.resize(n)
	reverse.resize(n)
	roots.resize(n / 2)
	spectrum.resize(n)
	for i in n:
		window[i] = 0.5 - 0.5 * cos(TAU * i / n)
		reverse[i] = (reverse[i >> 1] >> 1) | ((i & 1) * (n / 2))
		if i < n / 2: roots[i] = Vector2.from_angle(-TAU * i / n)

func transform():
	var n := spectrum.size()
	var half := 1
	while half < n:
		var step := n / (half * 2)
		for base in range(0,n,half*2):
			for j in half:
				var a := spectrum[base+j]
				var b := spectrum[base+j+half]
				var w := roots[j*step]
				var product := Vector2(w.x*b.x-w.y*b.y, w.y*b.x+w.x*b.y)
				spectrum[base+j] = a + product
				spectrum[base+j+half] = a - product
		half *= 2
