extends RefCounted

# One input stream and an authoritative judgement stream share the audio clock.
# Outcomes remain exact even when playback skips frames or a hold spans a pause.
const DIR := "user://replays/"
const VERSION := 4
const LEGACY_HP_STEPS := [2.0, 1.0, 0.5, -5.0, -10.0]
const RunStats = preload("res://core/run_stats.gd")
enum { KEY_UP_EVENT, KEY_DOWN_EVENT, HOLD, RESULT }
var _version := VERSION
var events: Array = []
var cursor := 0
var layout: Array = []
var offset := 0.0
var visual := 0.0
var speed := 2.5
var mode := 0
var mouse_fx := false

func add(at: float, kind: int, index: int, grade := 0, error := 0.0):
	if not events.is_empty(): at = maxf(at,events.back()[0])
	events.append([at,kind,index,grade,error])

static func rows(config: ConfigFile, key: String) -> Array:
	var scores: Array = config.get_value("leaderboard",key,[]).duplicate()
	var best: int = config.get_value("scores",key,0)
	if best > 0 and (scores.is_empty() or scores[0].score < best):
		scores.push_front({"score":best,"id":"","date":"","combo":-1})
	return scores

func save_run(config: ConfigFile, key: String, score: int, combo: int) -> bool:
	var scores := rows(config,key)
	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var ok := false
	if DirAccess.make_dir_recursive_absolute(DIR) == OK:
		var path := DIR+id+".hrc"
		var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
		if file:
			var payload := var_to_bytes([VERSION,key,layout,offset,visual,speed,mode,events,mouse_fx])
			ok = file.store_buffer(payload)
			file.flush()
			ok = ok and file.get_error() == OK
			file.close()
			ok = ok and DirAccess.rename_absolute(path+".tmp",path)==OK
	var item := {"score":score,"id":id if ok else "","date":Time.get_datetime_string_from_system(false,true),"combo":combo}
	var i := 0
	while i<scores.size() and scores[i].score>score: i+=1
	scores.insert(i,item)
	config.set_value("leaderboard",key,scores)
	return ok

static func exists(id: String) -> bool:
	return id.length()==32 and id.is_valid_hex_number(false) and FileAccess.file_exists(DIR+id+".hrc")

func load_run(key: String, id: String) -> bool:
	if not exists(id): return false
	var file := FileAccess.open(DIR+id+".hrc",FileAccess.READ)
	if not file or file.get_length()>67108864: return false
	var data = bytes_to_var(file.get_buffer(file.get_length()))
	if not data is Array or data.size()<8 or data[0] not in [1,2,3,VERSION] or data[1]!=key: return false
	if data[0]==VERSION:
		if data.size()!=9 or data[8] is not bool: return false
	elif data.size()!=8: return false
	if not data[2] is Array or data[2].size()!=6: return false
	for lane in 6:
		if not lane in data[2] or not data[2][lane] is int: return false
	# Older recordings store offsets as integer milliseconds.
	for i in [3,4]:
		if typeof(data[i]) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(data[i]) or absf(data[i])>200: return false
	if not data[6] is int or data[6]<0 or data[6]>2: return false
	if not data[5] is float or not is_finite(data[5]) or data[5]<0.59 or data[5]>5.01: return false
	if not data[7] is Array: return false
	_version=data[0]
	layout=data[2]
	offset=data[3]
	visual=data[4]
	speed=data[5]
	mode=data[6]
	events=data[7]
	mouse_fx = _version >= 4 and data[8]
	return true

func new_stats(notes: Array) -> RunStats:
	# Validation and playback must agree on which hit ends a failed run.
	return RunStats.new(notes.size(),notes,LEGACY_HP_STEPS if _version < 3 else RunStats.HP_STEPS,mouse_fx)

func valid_for(notes: Array, end: float) -> bool:
	var done := {}
	var starts := {}
	var previous := -5.0
	for e in events:
		if not e is Array or e.size()!=5: return false
		if not e[0] is float or not is_finite(e[0]) or e[0]<previous or e[0]>end+10: return false
		previous=e[0]
		for i in [1,2,3]:
			if not e[i] is int: return false
		if not e[4] is float or not is_finite(e[4]) or absf(e[4])>0.16: return false
		if e[1]<0 or e[1]>RESULT or e[2]<0 or e[3]<0 or e[3]>4: return false
		if e[1]<=KEY_DOWN_EVENT:
			if e[2]>=6: return false
			continue
		if e[2]>=notes.size() or done.has(e[2]): return false
		if e[0]<notes[e[2]].time-0.151: return false
		if e[1]==HOLD:
			if starts.has(e[2]) or notes[e[2]].end<=notes[e[2]].time: return false
			starts[e[2]]=true
		else: done[e[2]]=true
	if done.size()==notes.size(): return true
	# A short recording must reach zero HP on its last judgement.
	# Keep accepting complete recordings made before early failure existed.
	if events.is_empty() or events.back()[1] != RESULT: return false
	var stats := new_stats(notes)
	for e in events:
		# Version 1 used lower damage and could last past today's lethal hit.
		if stats.hp <= 0: return _version == 1
		if e[1] == RESULT: stats.apply_health(notes[e[2]],e[3],starts.has(e[2]))
	return stats.hp == 0
