extends Control

const ACCENT = Color("d0fa72")
const MUTED = Color("a7b4ae")
var counts := []
var recent := []

func display(bins: Array, history: Array):
	counts = bins.duplicate()
	recent = history.duplicate()
	queue_redraw()

func _draw():
	if counts.is_empty(): return
	var font := get_theme_default_font()
	var peak := maxi(1, counts.max())
	var width := size.x/7.0
	var labels := ["<−55","−55","−28","±14","+28","+55",">55"]
	for i in 7:
		var tint := Color("7dd0da") if i<3 else ACCENT if i==3 else Color("fab782")
		var h: float = 42.0*counts[i]/peak
		var x := i*width
		draw_rect(Rect2(x+3,60-h,width-6,maxf(1,h)),tint)
		draw_string(font,Vector2(x,55-h),str(counts[i]),HORIZONTAL_ALIGNMENT_CENTER,width,12,Color.WHITE)
		draw_string(font,Vector2(x,76),labels[i],HORIZONTAL_ALIGNMENT_CENTER,width,12,MUTED)
	draw_string(font,Vector2(0,101),"ACCURACY   /   LAST 10",HORIZONTAL_ALIGNMENT_LEFT,-1,12,MUTED)
	if recent.is_empty():
		draw_string(font,Vector2(0,131),"No ranked plays yet",HORIZONTAL_ALIGNMENT_LEFT,-1,14,MUTED)
		return
	var pos := Vector2.ZERO
	for i in recent.size():
		var pt := Vector2(4+(size.x-8.0)*i/9,147-35*recent[i]/100.0)
		if i>0: draw_line(pos,pt,Color("96bbaf"),2,true)
		draw_circle(pt,3,ACCENT)
		pos = pt
	draw_string(font,Vector2(0,101),"%.2f%%" % recent.back(),HORIZONTAL_ALIGNMENT_RIGHT,size.x,13,ACCENT)

