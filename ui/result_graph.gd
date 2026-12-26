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
	var labels := [">55","28–55","14–28","±14","14–28","28–55",">55"]
	draw_string(font,Vector2(0,10),"FAST",HORIZONTAL_ALIGNMENT_LEFT,90,12,Color("7dd0da"))
	draw_string(font,Vector2(size.x-90,10),"SLOW",HORIZONTAL_ALIGNMENT_RIGHT,90,12,Color("fab782"))
	draw_line(Vector2(0,60),Vector2(size.x,60),Color("50605d"))
	for i in 7:
		var tint := Color("7dd0da") if i<3 else ACCENT if i==3 else Color("fab782")
		var h: float = 30.0*counts[i]/peak
		var x := i*width
		if counts[i]:
			draw_rect(Rect2(x+5,60-h,width-10,maxf(1,h)),tint)
		draw_string(font,Vector2(x,56-h),str(counts[i]),HORIZONTAL_ALIGNMENT_CENTER,width,12,Color.WHITE if counts[i] else MUTED)
		draw_string(font,Vector2(x,76),labels[i],HORIZONTAL_ALIGNMENT_CENTER,width,12,tint)
	draw_string(font,Vector2(0,10),"TIMING  /  ms",HORIZONTAL_ALIGNMENT_CENTER,size.x,12,MUTED)
	draw_string(font,Vector2(0,101),"ACCURACY   /   LAST 10",HORIZONTAL_ALIGNMENT_LEFT,-1,12,MUTED)
	if recent.is_empty():
		draw_string(font,Vector2(0,131),"No ranked plays yet",HORIZONTAL_ALIGNMENT_LEFT,-1,14,MUTED)
		return
	var pos := Vector2.ZERO
	var floor_rate := maxf(0,floorf(float(recent.min()))-1.0)
	draw_line(Vector2(0,147),Vector2(size.x,147),Color("40514f"))
	for i in recent.size():
		var pt := Vector2(4+(size.x-8.0)*i/9,147-35*(recent[i]-floor_rate)/(100.0-floor_rate))
		if i>0: draw_line(pos,pt,Color("96bbaf"),2,true)
		draw_circle(pt,4 if i==recent.size()-1 else 2.5,ACCENT if i==recent.size()-1 else MUTED)
		pos = pt
	draw_string(font,Vector2(0,101),"%.2f%%" % recent.back(),HORIZONTAL_ALIGNMENT_RIGHT,size.x,13,ACCENT)

