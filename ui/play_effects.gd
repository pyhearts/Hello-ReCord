extends Node2D

const SPARK = preload("res://ui/spark.tscn")
const MAX_SPARKS := 112
const PARTICLES := [8, 5, 3, 1, 0]
var sparks: Array = []
var free_sparks: Array = []
const X_HIT = preload("res://ui/x_hit.tscn")
const X_SECONDS := 0.260
const WAVE_SECONDS := 0.38
const PINK := Color("ff44cd")
@onready var wave_layer: Node2D = $"../../FXWaves"
var waves: Array[Vector2] = []
var wave_mode := false
const PREVIEW_HOLD_SECONDS := 0.100
var x_mode := false
var previewing := false
var crosses: Array[ColorRect] = []
var flashes := {}
var strength := 1.0
var combo_time := 0.0
var sustain := {}
var beat := 0.0
const POWER := [1.0, 0.78, 0.52, 0.36, 0.75]

func _ready():
	wave_layer.draw.connect(_draw_waves)

func reset():
	wave_mode = false
	waves.clear()
	wave_layer.queue_redraw()
	for cross_light in crosses: cross_light.hide()
	for item in sparks:
		item.node.hide()
		free_sparks.append(item.node)
	sparks.clear()
	flashes.clear()
	sustain.clear()
	combo_time = 0.0
	queue_redraw()

func prepare_crosses(accent: Color):
	while crosses.size() < 6:
		var light: ColorRect = X_HIT.instantiate()
		add_child(light)
		light.hide()
		light.material.set_shader_parameter("lane_seed",float(crosses.size()))
		crosses.append(light)
	for light in crosses:
		light.material.set_shader_parameter("accent",accent)
		light.material.set_shader_parameter("wave_style",wave_mode)

func set_wave_mode(enabled: bool):
	wave_mode = enabled
	if enabled: prepare_crosses(PINK)

# The expanding ring sits behind the panels, notes and health gauge.
func _draw_waves():
	for wave in waves:
		var t := wave.x / WAVE_SECONDS
		var center := Vector2(0, wave.y + 350.0)
		var radius := 344.0 + 430.0 * (1.0 - pow(1.0 - t,1.6))
		var alpha := strength * (1.0 - smoothstep(0.06,1.0,t))
		wave_layer.draw_arc(center,radius,PI,TAU,112,Color(PINK,0.18*alpha),12.0,true)
		wave_layer.draw_arc(center,radius,PI,TAU,112,Color("ffe0fb",alpha),4.0-2.0*t,true)

func preview_is_tap(lane: int) -> bool:
	return previewing and flashes.has(lane) and (1.0 - flashes[lane].life) * X_SECONDS < PREVIEW_HOLD_SECONDS

func _update_cross(lane: int):
	var light := crosses[lane]
	var hit: Dictionary = flashes.get(lane,{})
	var size_factor := 0.90 if wave_mode else 1.08 if lane >= 4 else 1.0
	var pos: Vector2
	var age := 0.0
	var pulse := -1.0
	var power: float
	if sustain.has(lane) and not preview_is_tap(lane):
		pos = sustain[lane]
		pulse = fposmod(beat * 10.0, 1.0)
		var swell := 0.5 + 0.5 * cos(pulse * TAU)
		power = 0.95 + 0.12 * swell
		size_factor *= 0.86 + 0.14 * swell
	elif not hit.is_empty() and not hit.miss:
		pos = hit.at
		age = (1.0 - hit.life) * X_SECONDS
		power = hit.power
		size_factor *= 0.76 + 0.24 * minf(power,1.0)
	else:
		light.hide()
		return
	light.scale = Vector2.ONE * size_factor
	light.position = pos - light.size * (0.5 * size_factor)
	light.modulate.a = minf(1.0, power * strength)
	light.material.set_shader_parameter("age",age)
	light.material.set_shader_parameter("pulse",pulse)
	light.show()

func flash(lane: int, rect: Rect2, y: float, color: Color, grade: int, combo: int, at: float, tail: bool):
	if strength <= 0: return
	var origin := Vector2(rect.get_center().x,y)
	var power: float = POWER[grade]
	var matched := false
	if grade <= 1:
		for other in flashes:
			var f: Dictionary = flashes[other]
			if other != lane and f.precise and absf(f.time-at)<0.000001:
				f.power = maxf(f.power,1.16)
				matched = true
	flashes[lane] = {"at":origin,"size":rect.size.x,"color":color,"life":1.0,
		"precise":grade<=1,"power":1.16 if matched else power,"time":at,
		"miss":grade==4,"tail":tail,"decay":5.0 if grade==4 else 10.0 if grade>=2 else 6.5}
	if combo > 0 and combo % 100 == 0: combo_time = 0.35
	if x_mode or (wave_mode and lane >= 4):
		if grade != 4: flashes[lane].decay = 1.0 / X_SECONDS
		if wave_mode and grade != 4 and not tail and not sustain.has(lane):
			# A two-key chord sends out a single ring.
			if waves.is_empty() or waves.back().x > 0.025:
				waves.append(Vector2(0.0,y))
				wave_layer.queue_redraw()
		_update_cross(lane)
		return
	if grade == 4: return
	for i in (PARTICLES[grade] + int(lane >= 4)*2 + int(matched)*2):
		if sparks.size() >= MAX_SPARKS: break
		var node: ColorRect
		if free_sparks.is_empty():
			node = SPARK.instantiate()
			add_child(node)
		else: node = free_sparks.pop_back()
		node.show()
		node.color = color
		node.modulate.a = strength
		node.position = origin + Vector2(randf_range(-0.38,0.38)*rect.size.x,-5)
		node.rotation = randf_range(-0.45,0.45)
		node.scale.y = randf_range(0.45,1.2)
		var spread := 235.0 if lane >= 4 else 145.0
		sparks.append({"node":node,"life":1.0,"v":Vector2(randf_range(-spread,spread),randf_range(-310,-130)*power)})

func _process(dt):
	if not waves.is_empty():
		for i in range(waves.size()-1,-1,-1):
			waves[i].x += dt
			if waves[i].x >= WAVE_SECONDS: waves.remove_at(i)
		wave_layer.queue_redraw()
	if flashes.is_empty() and sparks.is_empty() and sustain.is_empty() and combo_time <= 0: return
	beat += dt
	combo_time = maxf(0,combo_time-dt)
	for lane in flashes.keys():
		flashes[lane].life -= dt*flashes[lane].decay
		if flashes[lane].life <= 0: flashes.erase(lane)
	if x_mode or wave_mode:
		for lane in range(4 if wave_mode else 0,crosses.size()):
			if crosses[lane].visible or sustain.has(lane): _update_cross(lane)
	for i in range(sparks.size()-1,-1,-1):
		var item: Dictionary = sparks[i]
		item.life -= dt*3.8
		if item.life <= 0:
			item.node.hide()
			free_sparks.append(item.node)
			sparks.remove_at(i)
		else:
			item.node.position += item.v * dt * item.life
			item.node.modulate.a = strength * item.life
	queue_redraw()

func _draw():
	for lane in flashes:
		var f: Dictionary = flashes[lane]
		var alpha: float = f.life*f.power*strength
		var left: float = f.at.x-f.size/2
		if f.miss:
			draw_rect(Rect2(left,0,f.size,f.at.y),Color(f.color,0.20*alpha))
		if x_mode: continue
		if wave_mode and lane >= 4:
			if not f.miss:
				var progress: float = 1.0 - f.life
				var spread := Vector2(32.0 + 142.0 * progress,0)
				draw_line(f.at-spread,f.at+spread,Color(PINK,0.35*alpha),9.0*alpha,true)
				draw_line(f.at-spread,f.at+spread,Color(Color.WHITE,alpha),2.0,true)
				if not f.tail and not sustain.has(lane):
					# Fine sparks peel away from the judgement line in both directions.
					for i in 18:
						var speed := 85.0 + fmod(47.0 * i,120.0)
						var dir := Vector2(1 if i%2 else -1,sin(i*2.4)*0.28)
						var tip: Vector2 = f.at + dir * (20.0 + speed * progress)
						draw_line(tip-dir*(3.0+14.0*f.life),tip,Color("ffadf6",alpha),1.2,true)
			continue
		for j in 4:
			var h := 4.0+j*(6.0 if lane>=4 else 4.0)
			draw_rect(Rect2(left,f.at.y+2-h,f.size,h),Color(f.color,0.21*alpha))
		if f.precise or f.tail:
			draw_rect(Rect2(left,f.at.y-2,f.size,3),Color(Color.WHITE,0.88*alpha))
		if f.tail:
			var half: float = f.size*(1.0-f.life)*0.5
			draw_line(f.at-Vector2(half,8),f.at+Vector2(half,8),Color(f.color,alpha),3,true)
		if lane>=4:
			draw_rect(Rect2(0 if lane==4 else 383,0,9,f.at.y),Color(f.color,0.65*alpha))
	if not x_mode:
		for lane in sustain:
			if wave_mode and lane >= 4: continue
			var pos: Vector2 = sustain[lane]
			for j in 3:
				draw_rect(Rect2(pos.x-34,pos.y-3-j*4,68,5+j*4),Color(0.82,1,0.65,0.19*strength))
			for j in 5:
				var phase := fmod(beat*2+j*0.2,1.0)
				draw_circle(pos+Vector2(sin(phase*12+j)*24,-phase*45),2.0,Color(0.85,1,0.65,(1.0-phase)*strength))
	if combo_time > 0:
		var center: Vector2 = get_parent().get_node("Feedback").position + Vector2(192,42)
		for angle in [0.0,PI]:
			draw_arc(center,66+80*(0.35-combo_time),angle-0.5,angle+0.5,24,Color(0.8,1,0.5,combo_time*2*strength),3.0,true)

