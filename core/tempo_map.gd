extends RefCounted

# 192 ticks to a 4/4 measure. Both directions use the same segment boundaries.
var ticks := PackedInt64Array([0])
var times := PackedFloat64Array()
var steps := PackedFloat64Array()
var bpms := PackedFloat64Array()
var scroll_times := PackedFloat64Array()
var scroll_rates := PackedFloat64Array()
var scroll_starts := PackedFloat64Array()
var changes_count := 0

func _init(bpm: float, start: float, changes: Array = [], scroll_changes: Array = []):
	times.append(start)
	steps.append(1.25 / bpm)
	bpms.append(bpm)
	var offset := 0.0
	changes_count = changes.size()
	for change in changes:
		var at := int(change.tick)
		var next := float(change.get("offset_ms",offset))
		var delta := (next-offset)/1000.0
		var target := seconds(at)+delta
		if delta != 0:
			# Join continuously just before the boundary. A negative jump
			# needs enough ticks to keep the inverse strictly increasing.
			var span := mini(at-ticks[-1],maxi(1,ceili(-1.5*delta/steps[-1])))
			var first := at-span
			if first>ticks[-1]:
				times.append(seconds(first))
				ticks.append(first)
				steps.append(steps[-1])
				bpms.append(bpms[-1])
			target = maxf(target,times[-1]+0.000001*span)
			steps[-1] = (target-times[-1])/span
		offset = next
		times.append(target)
		ticks.append(at)
		steps.append(1.25 / float(change.bpm))
		bpms.append(change.bpm)

	# Only the distance map includes difficulty-specific scroll multipliers.
	# Merge coincident changes once, leaving judgement times and offsets intact.
	var multiplier := 1.0
	var point := 0
	for i in ticks.size():
		if point < scroll_changes.size() and scroll_changes[point].tick == ticks[i]:
			multiplier = scroll_changes[point].rate
			point += 1
		_append_scroll(times[i], bpms[i] / bpm * multiplier)
		while point < scroll_changes.size() and (i+1 == ticks.size() or scroll_changes[point].tick < ticks[i+1]):
			multiplier = scroll_changes[point].rate
			_append_scroll(seconds(scroll_changes[point].tick), bpms[i] / bpm * multiplier)
			point += 1

func _append_scroll(time: float, rate: float):
	var distance := time if scroll_times.is_empty() else scroll_starts[-1] + (time-scroll_times[-1])*scroll_rates[-1]
	scroll_times.append(time)
	scroll_starts.append(distance)
	scroll_rates.append(rate)

func segment_at(time: float) -> int:
	return maxi(0, times.bsearch(time,false) - 1)

func scroll_segment_at(time: float) -> int:
	return maxi(0, scroll_times.bsearch(time,false) - 1)

func scroll_at(time: float) -> float:
	if scroll_times.size()==1: return time
	var i := scroll_segment_at(time)
	return scroll_starts[i] + (time-scroll_times[i])*scroll_rates[i]

func time_at_scroll(distance: float) -> float:
	if scroll_times.size()==1: return distance
	var i := maxi(0,scroll_starts.bsearch(distance,false)-1)
	return scroll_times[i] + (distance-scroll_starts[i])/scroll_rates[i]

func seconds(tick: float) -> float:
	var i := maxi(0, ticks.bsearch(floori(tick),false) - 1)
	return times[i] + (tick - ticks[i]) * steps[i]

func tick_at(time: float) -> float:
	var i := segment_at(time)
	return ticks[i] + (time - times[i]) / steps[i]

static func valid(changes, bpm := 120.0) -> bool:
	if not is_finite(bpm) or bpm<1 or bpm>999: return false
	if not changes is Array or changes.size()>63: return false
	var previous := 0
	var offset := 0.0
	for point in changes:
		if not point is Dictionary: return false
		if typeof(point.get("tick")) not in [TYPE_FLOAT,TYPE_INT] or typeof(point.get("bpm")) not in [TYPE_FLOAT,TYPE_INT]: return false
		if not is_finite(point.tick) or not is_finite(point.bpm): return false
		if point.tick <= previous or point.tick > 2147483647 or int(point.tick) != point.tick: return false
		if point.bpm < 1 or point.bpm > 999: return false
		var next = point.get("offset_ms",offset)
		if typeof(next) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(next): return false
		if (point.tick-previous)*(1250.0/bpm-0.001)+next-offset <= 0: return false
		offset = next
		bpm = point.bpm
		previous = int(point.tick)
	return true

