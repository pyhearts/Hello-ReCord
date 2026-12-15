extends RefCounted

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

func add(note: Dictionary, grade: int, points: int, ms: float):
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

func detail(hits: int, mean: float, names: Array) -> String:
	var deviation := sqrt(maxf(0, spread / maxi(1,hits) - mean*mean))
	var lines := PackedStringArray(["TIMING     SD  %.1f ms      •      LN  %d / %d" % [deviation,held_ok,ln],""])
	for i in 6:
		if lane_total[i]:
			lines.append("%s     %.2f%%     /     %d MISS" % [names[i],float(lane_points[i])/lane_total[i],lane_miss[i]])
	var total: int = lane_total[4]+lane_total[5]
	if total: lines.append("FX    %.2f%%" % [float(lane_points[4]+lane_points[5])/total])
	return "\n".join(lines)

static func mark(counts: Array, acc: float) -> int:
	if counts[4]: return 2 if acc >= 80 else 1
	if counts[2] + counts[3]: return 3
	return 4 if counts[1] else 5

const MARKS := ["PERSONAL BEST","PLAYED","CLEAR","FULL COMBO","ALL PERFECT","ALL PERFECT+"]

static func record(config: ConfigFile, key: String, result: int, acc: float, peak: int):
	config.set_value("marks",key,maxi(result,config.get_value("marks",key,0)))
	config.set_value("plays",key,config.get_value("plays",key,0)+1)
	config.set_value("combo",key,maxi(peak,config.get_value("combo",key,0)))
	var recent: Array = config.get_value("recent",key,[])
	recent.append(acc)
	if recent.size()>10: recent.pop_front()
	config.set_value("recent",key,recent)

