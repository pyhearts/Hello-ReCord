extends Control

const RunStats = preload("res://core/run_stats.gd")

signal resume_requested
signal restart_requested
signal select_requested

@onready var resume_button: Button = $Card/Actions/Resume
@onready var restart_button: Button = $Card/Actions/Restart
@onready var select_button: Button = $Card/Actions/TrackSelect
@onready var card_y: float = $Card.position.y
var transition: Tween

func _ready() -> void:
	resume_button.pressed.connect(resume_requested.emit)
	restart_button.pressed.connect(restart_requested.emit)
	select_button.pressed.connect(select_requested.emit)

func present(mark: int, cover: Texture2D, song: String, info: String,
		points: int, peak: int, counts: Array, hp: float, new_record := false) -> void:
	$Card/Cover.texture = cover
	$Card/Song.text = song
	$Card/Info.text = info
	var is_result := mark != RunStats.NONE
	var status := "PAUSED"
	var failed := mark == RunStats.FAILED
	if is_result:
		status = "FAILED" if failed else "CLEAR"
	$Card/Header.text = status
	$Card/Health.text = "HP  %.1f" % hp
	$Card/Record.visible = new_record
	$Card/Record.scale = Vector2.ONE
	$Card/Record.modulate.a = 1.0
	$Card/Line.color = Color("ff9383") if failed else Color("d0fa72")
	$Card/Header.add_theme_color_override("font_color", $Card/Line.color)
	$Card/Value0.text = str(peak)
	for i in counts.size():
		$Card.get_node("Value" + str(i+1)).text = str(counts[i])
	resume_button.visible = not is_result
	$Card/Inspect.visible = is_result
	$Card/Practice.visible = is_result
	$Card/Trend.mouse_filter = Control.MOUSE_FILTER_STOP if is_result else Control.MOUSE_FILTER_IGNORE
	$Card/Cover.size.y = 276 if is_result else 326
	$Card/Cover.size.x = $Card/Cover.size.y
	$Card/Cover.position.x = 67 if is_result else 42
	restart_button.get_node("Key").text = "ENTER" if is_result else "R"
	select_button.get_node("Key").text = "ESC" if is_result else "Q"
	show()
	var first := restart_button if is_result else resume_button
	first.grab_focus()
	if transition:
		transition.kill()
	transition = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	transition.tween_property(self, "modulate:a", 1.0, 0.19).from(0.0)
	transition.tween_property($Card, "position:y", card_y, 0.25).from(card_y + 32)
	for button in $Card/Actions.get_children():
		transition.tween_property(button, "modulate:a", 1.0, 0.14).from(0.0).set_delay(0.04 * button.get_index())
	if is_result:
		transition.tween_method(_display_points, 0, points, 0.64)
		if new_record:
			transition.tween_property($Card/Record,"modulate:a",1.0,0.19).from(0.0).set_delay(0.38)
			transition.tween_property($Card/Record,"scale",Vector2.ONE,0.32).from(Vector2.ONE*0.82).set_delay(0.38).set_trans(Tween.TRANS_BACK)
	else:
		_display_points(points)

func _display_points(points: int) -> void:
	var digits := "%07d" % points
	$Card/Points.text = digits.left(1) + "," + digits.substr(1, 3) + "," + digits.right(3)

func stats(accuracy: float, fast: int, slow: int, mean: float, diff: int,
		scores: PackedInt32Array, bins: PackedInt32Array, mark: int, has_best: bool):
	var final := mark != RunStats.NONE
	var rank := "S+" if accuracy >= 99.5 else "S" if accuracy >= 98 else "A" if accuracy >= 95 else "B" if accuracy >= 90 else "C" if accuracy >= 80 else "D"
	$Card/Rank.text = rank if final else ""
	$Card/Delta.text = "VS BEST    %+d" % diff if final and has_best else ""
	$Card/Delta.modulate = Color("d0fa72") if diff > 0 else Color("ff9988") if diff < 0 else Color("a7b4ae")
	var achievement: String = RunStats.MARKS[mark] if mark >= RunStats.FULL_COMBO else ""
	$Card/ResultStats.text = "ACCURACY   %.2f%%      %s" % [accuracy,achievement]
	$Card/Fast.text = "FAST  %d" % fast
	$Card/Slow.text = "SLOW  %d" % slow
	$Card/Fast.modulate = Color("7ddfea") if fast > slow else Color("a7b4ae")
	$Card/Slow.modulate = Color("ffbb87") if slow > fast else Color("a7b4ae")
	$Card/TimingStats.text = "AVG  %+.1f ms" % mean
	for i in bins.size():
		var bar := $Card/Trend.get_child(i) as ColorRect
		var fraction := scores[i] / (bins[i] * 100.0) if bins[i] else 0.0
		bar.size.y = 2.0 + 12.0 * fraction
		bar.position.y = 15.0 - bar.size.y
		bar.color = Color("344744") if not bins[i] else Color("ff9383").lerp(Color("d0fa72"),pow(fraction,4))
