extends Control
signal jump(time: float)
var length := 0.0
var head := 0.0
var values := PackedInt32Array()
var fx := PackedInt32Array()
var holds := PackedInt32Array()
var peak := 0
var issues := []
var summary := ""

func analyze(notes: Dictionary, tails: Dictionary, tempo, duration: float):
	length = duration
	issues.clear()
	peak = 0
	values.resize(maxi(1,ceili(length)))
	fx.resize(values.size())
	holds.resize(values.size())
	values.fill(0)
	fx.fill(0)
	holds.fill(0)
	var last := [-10.0,-10.0,-10.0,-10.0,-10.0,-10.0]
	var total := 0
	var previous := 0.0
	var sorted := notes.keys()
	sorted.sort()
	for tick in sorted:
		var time: float = tempo.seconds(tick)
		var index := clampi(floori(time),0,values.size()-1)
		if time-previous >= 12.0: warn_at(previous,"Gap  %.1f s" % (time-previous))
		if notes[tick].size() >= 5: warn_at(time,"Dense chord  ×%d" % notes[tick].size())
		previous = maxf(previous,time)
		for lane in notes[tick]:
			var end: float = tempo.seconds(tails.get(Vector2i(tick,lane),tick))
			if end>=length: warn_at(time,"Outside audio")
			elif end>time and end-time<0.1: warn_at(time,"Short hold  %d ms" % roundi((end-time)*1000))
			if time-last[lane]<0.075: warn_at(time,"Rapid repeat  /  lane %d" % (lane+1))
			last[lane] = time
			previous = maxf(previous,end)
			total += 1
			values[index] += 1
			if lane >= 4: fx[index] += 1
			if end>time: holds[index] += 1
			peak = maxi(peak,values[index])
	if length-previous>=15.0: warn_at(previous,"Uncharted tail  %.1f s" % (length-previous))
	summary = "PEAK  %d    AVG  %.1f NPS    /    %d flags" % [peak,total/maxf(0.001,duration),issues.size()]
	queue_redraw()

func warn_at(time: float, reason: String):
	issues.append({"at":time,"text":"%02d:%05.2f    %s" % [int(time/60),fmod(time,60),reason]})

func _gui_input(event):
	if values.is_empty(): return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var time := clampf(event.position.x/size.x,0,1)*length
		var i := clampi(floori(time),0,values.size()-1)
		tooltip_text = "%d:%02d    %d NPS    %d FX    %d LN\n%s" % [i/60,i%60,values[i],fx[i],holds[i],summary]
		var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT)!=0
		if drag or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed):
			jump.emit(time)
			accept_event()

func _draw():
	draw_rect(Rect2(Vector2.ZERO,size),Color("14201f"))
	if length<=0: return
	for i in range(1,10):
		draw_line(Vector2(size.x*i/10,0),Vector2(size.x*i/10,size.y),Color(1,1,1,0.1))
	var w := size.x/values.size()
	for i in values.size():
		var h := (size.y-2)*values[i]/maxi(1,peak)
		draw_rect(Rect2(i*w,size.y-h,maxf(w-0.5,1),h),Color("96bbaf"))
		if fx[i]>0: draw_rect(Rect2(i*w,size.y-h,maxf(w-0.5,1),2),Color("d0fa72"))
		if holds[i]>0: draw_rect(Rect2(i*w,size.y-2,maxf(w-0.5,1),2),Color("64d9ff"))
	draw_rect(Rect2(head/length*size.x,0,2,size.y),Color.WHITE)

