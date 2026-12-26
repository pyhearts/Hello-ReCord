extends RefCounted

const CLEAR_HP := 70
# PERFECT+, PERFECT, GREAT, GOOD, MISS. Scale to the playable note count
# so even a short chart can fill the gauge. Long charts keep a minimum step.
const HP_WEIGHTS := [200, 160, 100, -300, -600]
const HP_SCALE_LIMIT := 400
const DAMAGE_CAP := [4.0, 8.0]
const SHORT_GAINS := [150, 125, 90]
const BIN_COUNT := 24
enum { NONE, FAILED, CLEAR, FULL_COMBO, ALL_PERFECT, ALL_PERFECT_PLUS }
var _hp_steps := PackedInt32Array()
var _hp_tenths := 0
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

func _init(note_count: int, notes: Array = []):
	var scale := clampi(note_count, 1, HP_SCALE_LIMIT)
	for grade in HP_WEIGHTS.size():
		var step := float(HP_WEIGHTS[grade]) / scale
		if grade < 3 and scale < 100:
			step = lerpf(SHORT_GAINS[grade], HP_WEIGHTS[grade], scale / 100.0) / scale
		elif grade >= 3:
			step = maxf(step, -DAMAGE_CAP[grade - 3])
		_hp_steps.append(roundi(10.0 * step))
	miss_bins.resize(BIN_COUNT)
	# Holds score at the tail. Accumulate one net change per simultaneous
	# judgement, including FX, so the 0 and 100 clamps run only once.
	for note in notes:
		var key := roundi(note.end * 1e6)
		_groups[key] = _groups.get(key, Vector2i.ZERO) + Vector2i(1, 0)

func _apply_health(note: Dictionary, grade: int):
	var key := roundi(note.end * 1e6)
	var group: Vector2i = _groups.get(key, Vector2i(1, 0))
	group.x -= 1
	if grade == 4 and note.end > note.time and not note.has("grade"):
		# A missed head cannot wait for a distant shared tail.
		_hp_tenths = maxi(0, _hp_tenths + _hp_steps[grade])
	else:
		group.y += _hp_steps[grade]
	if group.x > 0:
		_groups[key] = group
	else:
		_groups.erase(key)
		_hp_tenths = clampi(_hp_tenths + group.y, 0, 1000)

func add(note: Dictionary, grade: int, points: int, ms: float, bin := 0):
	_apply_health(note, grade)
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
	if final_hp <= CLEAR_HP: return FAILED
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

