extends RefCounted

const WINDOW := 0.150
const PERFECT := 0.055
const WEIGHTS := [100,95,70,40,0]

static func grade(error: float) -> int:
	var ms := absf(error) * 1000.0
	if ms <= 28.000001: return 0
	if ms <= 55.000001: return 1
	if ms <= 95.000001: return 2
	return 3 if ms <= 150.000001 else 4

# Protect a playable early note on fast repeated hits. At the next exact
# beat, a missed previous note must not consume an on-time hit.
static func prefer_earlier(distance: float, next_distance: float) -> bool:
	return distance <= next_distance + 0.000001 or (distance <= PERFECT + 0.000001 and next_distance > 0.008)

static func release_ok(note: Dictionary, now: float) -> bool:
	var duration: float = note.end - note.time
	var pressed: float = note.time + note.offset
	var release_window := minf(0.140, duration * 0.5)
	var minimum_hold := minf(0.055, duration * 0.5)
	return (now + 0.000001 >= note.end - release_window
		and minf(now, note.end) - pressed + 0.000001 >= minimum_hold)

static func order(mode: int) -> Array:
	if mode == 1: return [3,2,1,0,5,4]
	var lanes := [0,1,2,3]
	if mode == 2: lanes.shuffle()
	return lanes + [4,5]

