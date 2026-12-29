extends Control

const KeyNames = preload("res://ui/key_names.gd")
const Store = preload("res://song_store.gd")
const REVIEW_START := 45 * Store.TICKS_PER_BAR
const STEPS := 7 # Six individual buttons, then the complete sequence.
const BUTTONS := ["첫 번째 키","두 번째 키","세 번째 키","네 번째 키","왼쪽 FX","오른쪽 FX"]

var mouse := false
var accent := Color("d0fa72")
var step := -1
var labels: Array[String] = []
var fill := 0.0
var ready_now := false

func begin(use_mouse: bool, settings, strike_y: float, status: String):
	mouse = use_mouse
	accent = Color("91e4fa") if mouse else Color("d0fa72")
	step = -1
	labels.clear()
	for i in 6:
		labels.append("마우스" if mouse and i >= 4 else settings.label(i))
	$Course.text = "TUTORIAL    /    " + ("MOUSE FX" if mouse else "KEYBOARD")
	$Course.modulate = accent
	$Footer.text = ("놓쳐도 괜찮아요. 끝까지 연습해 보세요." if status.is_empty() else status) + "\nESC   일시정지     /     Flower Rocket"
	$Cue.position.y = strike_y - $Cue.size.y * 0.5
	show()

func label_note(bar: ColorRect, lane: int):
	var tag := Label.new()
	tag.name = "GuideKey"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.clip_text = true
	bar.add_child(tag)
	tag.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_font_override("font",$Title.get_theme_font("font"))
	tag.add_theme_color_override("font_color",Color("13201e"))
	tag.text = labels[lane]
	KeyNames.fit(tag,tag.text,17,8)

func advance(now: float, notes: Array, cursor: int, active: Array):
	var note: Dictionary = active.front() if not active.is_empty() else notes[cursor] if cursor < notes.size() else {}
	if note.is_empty():
		_cue("연습을 마쳤어요", "수고하셨어요!",1.0,true)
		return
	var move: bool = mouse and note.lane >= 4
	var key: String = labels[note.lane]
	var hold: bool = note.end > note.time
	var review: bool = note.tick >= REVIEW_START
	var section: int = STEPS-1 if review else note.lane
	if step != section:
		if review:
			_stage(section,"여섯 칸 이어서","이제 조금 더 빨라져요.\n왼쪽부터 네 키를 누른 뒤\n" + ("FX마다 한 번씩 움직이세요." if mouse else "양쪽 FX를 차례로 누르세요."))
		elif move:
			_stage(section,BUTTONS[note.lane],"넓은 노트가 흰 선에 닿으면\n마우스나 터치패드를 움직여요.\n긴 FX도 시작만 맞히면 돼요.")
		else:
			var first := "넓은 노트는 아래쪽 FX 키예요." if note.lane >= 4 else "흰 선에 닿을 때 눌러 보세요."
			_stage(section,BUTTONS[note.lane],first+"\n처음은 짧게, 다음은 길게 눌러\n꼬리 끝이 흰 선에 닿으면 떼요.")
	if note.has("grade"):
		var remaining: float = note.end - now
		var release := remaining <= 0.12
		_cue("자동으로 이어지는 중" if move else "지금 떼세요" if release else "계속 누르세요",
			"손을 쉬어도 돼요" if move else key,1.0 - remaining/(note.end-note.time),release and not move)
		return
	var wait_time: float = note.time - now
	var action := "살짝 움직이기" if move else "길게 누르기" if hold else "한 번 누르기"
	var count := "%d/6" % (note.lane+1) if review else "2/2" if hold else "1/2"
	_cue(("지금  ·  " if wait_time <= 0.08 else "다음  ·  ") + action + "    " + count, key,1.0-wait_time/1.25,wait_time<=0.08)

func _stage(index: int, title: String, hint: String):
	step = index
	$Step.text = "%02d   /   %02d" % [step+1,STEPS]
	$Title.text = title
	$Hint.text = hint

func _cue(action: String, key: String, progress: float, hit: bool):
	fill = clampf(progress,0,1)
	ready_now = hit
	$Cue/Action.text = action
	$Cue/Action.modulate = Color("14201f") if hit else accent
	$Cue/Key.modulate = Color("14201f") if hit else Color.WHITE
	if $Cue/Key.text != key:
		$Cue/Key.text = key
		KeyNames.fit($Cue/Key,key,32)
	queue_redraw()

func _draw():
	var width := (size.x + 6.0) / STEPS
	for i in STEPS:
		draw_rect(Rect2(width*i,103,width-6,5),accent if i<=step else Color(1,1,1,0.2))
	var box: Rect2 = $Cue.get_rect()
	draw_rect(box,accent if ready_now else Color("172827"))
	draw_rect(Rect2(box.position.x,box.end.y-5,box.size.x*fill,5),accent)
	var tip := Vector2(box.end.x+36,box.get_center().y)
	draw_line(tip-Vector2(36,0),tip,accent,3)
	draw_colored_polygon(PackedVector2Array([tip-Vector2(10,8),tip,tip-Vector2(10,-8)]),accent)
