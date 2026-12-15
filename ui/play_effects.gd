extends Node2D

const SPARK = preload("res://ui/spark.tscn")
const MAX_SPARKS := 112
var sparks: Array = []
var free_sparks: Array = []
var flashes := {}
var strength := 1.0
var combo_time := 0.0
var sustain := {}
var beat := 0.0

func reset():
	for item in sparks:
		item.node.hide()
		free_sparks.append(item.node)
	sparks.clear()
	flashes.clear()
	sustain.clear()
	combo_time = 0.0
	queue_redraw()

func flash(lane: int, rect: Rect2, y: float, color: Color, miss: bool, combo: int):
	if strength <= 0: return
	var origin := Vector2(rect.get_center().x,y)
	flashes[lane] = {"at":origin,"size":rect.size.x,"color":color,"life":1.0}
	if combo > 0 and combo % 100 == 0: combo_time = 0.35
	if miss: return
	for i in (10 if lane >= 4 else 7):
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
		sparks.append({"node":node,"life":1.0,"v":Vector2(randf_range(-150,150),randf_range(-440,-180))})

func _process(dt):
	if flashes.is_empty() and sparks.is_empty() and sustain.is_empty() and combo_time <= 0: return
	beat += dt
	combo_time = maxf(0,combo_time-dt)
	for lane in flashes.keys():
		flashes[lane].life -= dt*6.5
		if flashes[lane].life <= 0: flashes.erase(lane)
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
		for j in 5:
			draw_rect(Rect2(f.at.x-f.size/2,f.at.y-2-j*5,f.size,4+j*5),Color(f.color,0.21*f.life*strength))
		if lane>=4:
			draw_rect(Rect2(0 if lane==4 else 383,0,9,f.at.y),Color(f.color,0.65*f.life*strength))
	for pos in sustain.values():
		for j in 5:
			var phase := fmod(beat*2+j*0.2,1.0)
			draw_circle(pos+Vector2(sin(phase*12+j)*24,-phase*45),2.0,Color(0.85,1,0.65,(1.0-phase)*strength))
	if combo_time > 0:
		draw_arc(Vector2(196,190),64+80*(0.35-combo_time),0,TAU,64,Color(0.8,1,0.5,combo_time*strength),3.0,true)

