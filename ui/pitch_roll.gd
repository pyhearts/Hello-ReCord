extends Control

const NAMES := ["C","C#","D","D#","E","F","F#","G","G#","A","A#","B"]
const COLORS := [Color("76e5ff"),Color("daabff")]
const PERIOD := 0.008
var pitches := PackedVector2Array()
var tempo
var origin := 0.0
var scale_y := 1.0

static func note_name(midi: int) -> String:
	return NAMES[midi%12]+str(midi/12-1)

func display(map, zero: float, scale_factor: float):
	tempo = map
	origin = zero
	scale_y = scale_factor
	queue_redraw()

func _x(midi: int) -> float:
	return 8.0+(size.x-16.0)*(midi-24)/72.0

func _draw():
	if not tempo or pitches.is_empty(): return
	var font := get_theme_default_font()
	for midi in range(24,97,12):
		var x := _x(midi)
		draw_line(Vector2(x,0),Vector2(x,size.y),Color(0.8,0.92,1,0.24))
		draw_string(font,Vector2(x-8,15),note_name(midi),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("c0d4d2"))
	var first := maxi(0,floori(tempo.seconds((origin-size.y)/scale_y)/PERIOD))
	var end := mini(pitches.size(),ceili(tempo.seconds(origin/scale_y)/PERIOD)+1)
	for part in 2:
		var i := first
		while i<end:
			var start := i
			var note := int(pitches[i][part])
			i += 1
			while i<end and pitches[i][part]==note: i+=1
			if note<24 or note>96: continue
			var y: float = origin-tempo.tick_at(i*PERIOD)*scale_y
			var bottom: float = origin-tempo.tick_at(start*PERIOD)*scale_y
			if bottom-y<2: continue
			var x := _x(note)
			draw_rect(Rect2(x-2.5,y,5,bottom-y),COLORS[part])
			if bottom-y<15: continue
			var pos := Vector2(x+5 if x<size.x-37 else x-32,(y+bottom)*0.5+4)
			draw_string_outline(font,pos,note_name(note),HORIZONTAL_ALIGNMENT_LEFT,-1,12,3,Color("111f20"))
			draw_string(font,pos,note_name(note),HORIZONTAL_ALIGNMENT_LEFT,-1,12,COLORS[part])
