extends RefCounted

const MAX_HP := 100
# PERFECT+, PERFECT, GREAT, GOOD, MISS. Fixed HP changes on every chart.
const HP_STEPS := [1.0, 0.0, 0.0, -5.0, -10.0]
const BIN_COUNT := 24
enum { NONE, FAILED, CLEAR, FULL_COMBO, ALL_PERFECT, ALL_PERFECT_PLUS }
var _hp_steps := PackedInt32Array()
var _mouse_fx := false
var _hp_tenths := MAX_HP * 10
var _groups := {}
var miss_bins := PackedInt32Array()
var worst_in_bin := {}
var hp: float:
	get: return _hp_tenths / 10.0

var lane_points := [0,0,0,0,0,0]
var lane_total := [0,0,0,0,0,0]
var lane_miss := [0,0,0,0,0,0]
var spread := 0.0
var histogram := [0,0,0,0,0,0,0]
var ln := 0
var held_ok := 0
var worst_time := -1.0
var worst_grade := -1
var min_error := -1.0

func _init(_note_count: int, notes: Array = [], hp_steps: Array = HP_STEPS, mouse_fx := false):
	_mouse_fx = mouse_fx
	for step in hp_steps: _hp_steps.append(roundi(10.0 * step))
	miss_bins.resize(BIN_COUNT)
	# Holds score at the tail. Accumulate one net change per simultaneous
	# judgement, including FX, so the 0 and 100 clamps run only once.
	for note in notes:
		var key := roundi(note.end * 1e6)
		_groups[key] = _groups.get(key, Vector2i.ZERO) + Vector2i(1, 0)

func apply_health(note: Dictionary, grade: int, hold_started: bool):
	if _hp_tenths == 0: return
	var key := roundi(note.end * 1e6)
	var group: Vector2i = _groups.get(key, Vector2i(1, 0))
	group.x -= 1
	# A protected miss still completes its part of a simultaneous judgement.
	var change := 0 if _mouse_fx and grade == 4 and note.lane >= 4 else _hp_steps[grade]
	if grade == 4 and note.end > note.time and not hold_started:
		# A missed head cannot wait for a distant shared tail.
		_hp_tenths = maxi(0, _hp_tenths + change)
	else:
		group.y += change
	if group.x > 0:
		_groups[key] = group
	else:
		_groups.erase(key)
		if _hp_tenths > 0:
			_hp_tenths = clampi(_hp_tenths + group.y, 0, MAX_HP * 10)

func add(note: Dictionary, grade: int, points: int, ms: float, bin := 0):
	apply_health(note, grade, note.has("grade"))
	if grade == 4: miss_bins[bin] += 1
	if not worst_in_bin.has(bin) or grade > worst_in_bin[bin].grade:
		worst_in_bin[bin] = {"grade":grade, "at":note.raw}
	var lane: int = note.lane
	lane_total[lane] += 1
	lane_points[lane] += points
	if note.end > note.time:
		ln += 1
		held_ok += int(grade < 4)
	if grade == 4:
		lane_miss[lane] += 1
	else:
		spread += ms * ms
		var slot := 0 if absf(ms) <= 14 else 1 if absf(ms) <= 28 else 2 if absf(ms) <= 55 else 3
		histogram[3 + slot * signi(roundi(ms))] += 1
	if grade > worst_grade or (grade == worst_grade and absf(ms) > min_error):
		worst_time = note.raw
		worst_grade = grade
		min_error = absf(ms)

func practice_target(scores: PackedInt32Array, counts: PackedInt32Array) -> float:
	var best := -1
	var lowest := INF
	for i in counts.size():
		if not counts[i]: continue
		var rate := float(scores[i]) / counts[i]
		if best < 0 or miss_bins[i] > miss_bins[best] or (miss_bins[i] == miss_bins[best] and rate < lowest):
			best = i
			lowest = rate
	if best < 0 or lowest == 100.0: return worst_time
	return worst_in_bin[best].at

func detail(hits: int, mean: float, names: Array) -> String:
	var deviation := sqrt(maxf(0, spread / maxi(1,hits) - mean*mean))
	var lines := PackedStringArray(["TIMING     SD  %.1f ms      •      LN  %d / %d" % [deviation,held_ok,ln],""])
	for i in 6:
		if lane_total[i]:
			lines.append("%s     %.2f%%     /     %d MISS" % [names[i],float(lane_points[i])/lane_total[i],lane_miss[i]])
	var total: int = lane_total[4]+lane_total[5]
	if total: lines.append("FX    %.2f%%" % [float(lane_points[4]+lane_points[5])/total])
	return "\n".join(lines)

static func mark(counts: Array, final_hp: float) -> int:
	if final_hp <= 0.0: return FAILED
	if counts[4]: return CLEAR
	if counts[2] + counts[3]: return FULL_COMBO
	return ALL_PERFECT if counts[1] else ALL_PERFECT_PLUS

const MARKS := ["PERSONAL BEST","PLAYED","CLEAR","FULL COMBO","ALL PERFECT","ALL PERFECT+"]

static func record(config: ConfigFile, key: String, result: int, acc: float, peak: int):
	config.set_value("marks",key,maxi(result,config.get_value("marks",key,0)))
	config.set_value("plays",key,config.get_value("plays",key,0)+1)
	config.set_value("combo",key,maxi(peak,config.get_value("combo",key,0)))
	var recent: Array = config.get_value("recent",key,[])
	recent.append(acc)
	if recent.size()>10: recent.pop_front()
	config.set_value("recent",key,recent)

