extends Control

var limit := 10

func colors(early: Color, late: Color):
	$Fast.add_theme_color_override("font_color",early)
	$Slow.add_theme_color_override("font_color",late)
	$Early.color = Color(early,0.62)
	$Late.color = Color(late,0.62)

var opacity := 0.70
const IDLE_ALPHA := 0.34
var animation: Tween
var history: Array[Dictionary] = []

func clear() -> void:
	history.clear()
	modulate.a = IDLE_ALPHA * opacity / 0.7
	if animation:
		animation.kill()
	$Marker.hide()
	$Offset.text = "—"
	$Fast.modulate.a = 0.65
	$Slow.modulate.a = 0.65
	_refresh_history()

func show_offset(seconds: float, hit_window: float, color: Color) -> void:
	var ms := snappedf(seconds * 1000.0,0.1)
	var ratio := clampf(seconds / hit_window, -1.0, 1.0)
	var x := (ratio + 1.0) * size.x * 0.5
	_record(x, color)
	$Marker.position.x = roundf(x - $Marker.size.x * 0.5)
	$Marker.show()
	$Marker.modulate = color
	$Offset.text = "%+.1f ms" % ms if ms != 0 else "0.0 ms"
	$Fast.modulate.a = 1.0 if ms < 0 else 0.55
	$Slow.modulate.a = 1.0 if ms > 0 else 0.55
	_highlight(true)

func show_miss(color: Color) -> void:
	# A missed note has no measured timing offset.
	_record(-1.0, color)
	$Marker.hide()
	$Offset.text = "MISS"
	$Fast.modulate.a = 0.65
	$Slow.modulate.a = 0.65
	_highlight(false)

func represent(grade: int, error: float, window: float, color: Color):
	if grade == 4:
		$Marker.hide()
		$Offset.text = "MISS"
		$Fast.modulate.a = 0.65
		$Slow.modulate.a = 0.65
	else:
		$Marker.show()
		$Marker.position.x = (1.0+clampf(error/window,-1,1))*size.x/2-$Marker.size.x/2
		var ms := snappedf(error * 1000.0,0.1)
		$Offset.text = "%+.1f ms" % ms if ms != 0 else "0.0 ms"
		$Fast.modulate.a = 1 if error < 0 else 0.55
		$Slow.modulate.a = 1 if error > 0 else 0.55
		$Marker.modulate = color

func _highlight(show_marker: bool) -> void:
	if animation: animation.kill()
	modulate.a = opacity
	animation = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if show_marker:
		animation.tween_property($Marker, "scale:y", 1.0, 0.11).from(1.18)
	animation.tween_property(self, "modulate:a", IDLE_ALPHA * opacity / 0.7, 0.32).set_delay(0.55)

func _record(x: float, color: Color) -> void:
	history.append({"x": x, "color": color})
	if history.size() > limit:
		history.pop_front()
	_refresh_history()

func _refresh_history() -> void:
	var total := 0.0
	var hits := 0
	for sample in history:
		if sample.x >= 0:
			total += sample.x
			hits += 1
	$Mean.visible = hits >= 2
	$Mean.position.x = total/maxi(1,hits)-1.5
	var capacity := $Grades.get_child_count()
	for i in capacity:
		var tick := $History.get_child(i) as ColorRect
		var grade := $Grades.get_child(i) as ColorRect
		grade.visible = i>=capacity-limit
		var index := i - (capacity - history.size())
		tick.hide()
		if index < 0:
			grade.color = Color(1, 1, 1, 0.12)
			continue
		var sample := history[index]
		var strength := float(i + 1) / capacity
		grade.color = Color(sample.color, 0.16 + 0.50 * strength)
		if i < capacity - 1 and sample.x >= 0.0:
			tick.position.x = sample.x - tick.size.x * 0.5
			tick.color = Color(sample.color, 0.10 + 0.38 * strength)
			tick.show()
