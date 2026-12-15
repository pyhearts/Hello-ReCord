extends RefCounted

# 192 ticks to a 4/4 measure. Both directions use the same segment boundaries.
var ticks := PackedInt64Array([0])
var times := PackedFloat64Array()
var steps := PackedFloat64Array()

func _init(bpm: float, start: float, changes: Array = []):
	times.append(start)
	steps.append(1.25 / bpm)
	for change in changes:
		times.append(seconds(change.tick))
		ticks.append(int(change.tick))
		steps.append(1.25 / float(change.bpm))

func seconds(tick: float) -> float:
	var i := maxi(0, ticks.bsearch(floori(tick),false) - 1)
	return times[i] + (tick - ticks[i]) * steps[i]

func tick_at(time: float) -> float:
	var i := maxi(0, times.bsearch(time,false) - 1)
	return ticks[i] + (time - times[i]) / steps[i]

static func valid(changes) -> bool:
	if not changes is Array or changes.size()>63: return false
	var previous := 0
	for point in changes:
		if not point is Dictionary: return false
		if typeof(point.get("tick")) not in [TYPE_FLOAT,TYPE_INT] or typeof(point.get("bpm")) not in [TYPE_FLOAT,TYPE_INT]: return false
		if not is_finite(point.tick) or not is_finite(point.bpm): return false
		if point.tick <= previous or point.tick > 2147483647 or int(point.tick) != point.tick: return false
		if point.bpm < 1 or point.bpm > 999: return false
		previous = int(point.tick)
	return true

