extends RefCounted

const MusicFX = preload("res://core/music_fx.gd")
const Tempo = preload("res://core/tempo_map.gd")

var fx := MusicFX.new()
var events: Array[Dictionary] = []
var _times := PackedFloat64Array()
var cursor := 0

# Build from the live chart, including unsaved edits and sub-tick shifts.
# Unlike the metronome this queue runs on song seconds, not rounded ticks.
func prepare(enabled: bool, seed_value: int, notes: Dictionary, tails: Dictionary, shifts: Dictionary, tempo: Tempo):
	stop()
	events.clear()
	_times.clear()
	if not enabled: return
	var variants := MusicFX.variants(seed_value,notes,tails)
	for tick in variants:
		for lane in notes[tick]:
			if lane < 4: continue
			var key := Vector2i(tick,lane)
			var shift := float(shifts.get(key,0)) / 1e6
			var head := tempo.seconds(tick) + shift
			var end := tempo.seconds(tails.get(key,tick)) + shift
			events.append({"time":head,"lane":lane,"end":end,"variant":variants[tick],
				"bpm":tempo.bpms[tempo.segment_at(head)]})
			if end > head: events.append({"time":end,"lane":lane})
	events.sort_custom(func(a,b):
		if a.time == b.time: return not a.has("end") and b.has("end")
		return a.time < b.time)
	# Index connected sweeps so scrubbing can skip unrelated earlier notes.
	var first := -1
	var until := -INF
	for i in events.size():
		var event := events[i]
		_times.append(event.time)
		if event.time >= until: first = -1
		if event.has("end"):
			if first < 0: first = i
			var tap: bool = event.end == event.time
			until = maxf(until,event.end + (MusicFX.TAP_SECONDS if tap else MusicFX.RELEASE))
		event.restore_from = first
		event.restore_until = until

func stop():
	fx.stop()
	cursor = 0

func begin(at: float):
	if events.is_empty(): return
	fx.start(null,MusicFX.Mode.TAP_SWEEP)
	cursor = _times.bsearch(at - 0.000001)
	# Resume both envelopes at the seek position, including their release.
	if cursor > 0 and events[cursor-1].restore_until > at:
		for i in range(events[cursor-1].restore_from,cursor):
			_apply(events[i])
	advance(at)

func _apply(event: Dictionary):
	fx.advance(event.time)
	if event.has("end"):
		fx.hit(event.lane,event.end > event.time,event.time,event.bpm,event.end,event.variant)
	else:
		fx.release(event.lane,event.time)

func advance(now: float):
	if events.is_empty(): return
	while cursor < events.size() and _times[cursor] <= now + 0.000001:
		_apply(events[cursor])
		cursor += 1
	fx.advance(now)
