extends Control

const Store = preload("res://song_store.gd")
enum { PICK, DIFFICULTY, SPEED, OPTIONS, KEYS, RETURN, PLAY }
const SHORTCUTS := [KEY_DOWN,KEY_LEFT,KEY_MINUS,KEY_F2,KEY_ESCAPE,KEY_UP,KEY_ENTER]
const CAPS := ["↓","←","−","F2","Esc","↑","Enter"]
const ACTIONS := ["아래 곡 선택","NORMAL 선택","속도 낮추기","설정 열기","선곡 화면으로","튜토리얼 선택","노트 연습 시작"]
const LIME := Color("d0fa72")
const INK := Color("132120")
const MUTED := Color("bbcbc6")
const PAPER := Color("f7f8ec")

@export var body: Font
@export var bold: Font
@onready var game = get_parent()
var stage := PICK
var original_list: Array
var original_track: int
var demo_speed: float
var panel: Rect2
var focus: Rect2
var result: Rect2
var target: Rect2
var action: Rect2
var skip: Rect2
var cancel: Rect2
var title: String
var hint: String
var tick := 0.0
var retry := 0.0

func begin() -> bool:
	# Even a search with only the lesson needs a song with two playable charts.
	original_list = game.catalog
	original_track = game.track
	var example = original_list[(original_track+1)%original_list.size()]
	if original_list.size() < 3 or not _can_practise(example):
		var choices: Array = game.all_songs.filter(_can_practise)
		if choices.is_empty(): return false
		game.catalog = [original_list[original_track]] + choices
		game.track = 0
	game.scroll_pos = game.track
	game.scroll_goal = game.track
	game.scroll_velocity = 0
	game._layout_rows(true)
	if get_viewport().gui_get_focus_owner():
		get_viewport().gui_release_focus()
	show()
	demo_speed = maxf(1.1,game.speed)
	_show_step(PICK)
	return true

func _can_practise(song: Dictionary) -> bool:
	return Store.count(song.chart,0)>0 and Store.count(song.chart,1)>0 and not song.chart.has("tutorial")

func _finish(play: bool):
	game.settings.hide()
	hide()
	game.catalog = original_list
	game.track = original_track
	original_list = []
	game.select_track()
	if play: game.start()

func _advance():
	match stage:
		PICK:
			game.move_track(1)
			game.level = 1
			game.refresh_settings()
		DIFFICULTY:
			game.level = 0
			game.refresh_settings()
			game.get_node("Menu/Speed").text = "%.1f×" % demo_speed
		SPEED:
			demo_speed -= 0.1
			game.get_node("Menu/Speed").text = "%.1f×" % demo_speed
		OPTIONS: game.settings.show()
		KEYS: game.settings.hide()
		RETURN: game.move_track(-1)
		PLAY:
			_finish(true)
			return
	_show_step(stage+1)

func _show_step(index: int):
	stage = index
	tick = 0
	retry = 0
	panel = Rect2(54,112,476,300)
	var rows: Rect2 = game.song_window.get_global_rect()
	var center_y: float = rows.position.y + game.CENTER_ROW * game.row_spacing
	var chosen := Rect2(rows.position.x,center_y,rows.size.x,game.rows[0].size.y)
	result = Rect2()
	match stage:
		PICK, RETURN:
			var down := stage == PICK
			var y: float = center_y + (game.row_spacing if down or game.catalog.size()==2 else -game.row_spacing)
			target = Rect2(rows.position.x + game.row_indent, y, game.rows[0].size.x,game.rows[0].size.y)
			focus = Rect2(rows.position.x, minf(center_y,y),rows.size.x,game.row_spacing+target.size.y)
			if down:
				title = "아래 곡을 골라 보세요"
				hint = "가운데 연두색 줄이 지금 고른 곡이에요.\n아래 방향키를 누르면 다음 곡이 가운데로 와요."
			else:
				title = "튜토리얼로 돌아가요"
				hint = "이번에는 위 방향키를 눌러 보세요.\n튜토리얼이 다시 가운데로 와요."
		DIFFICULTY:
			result = chosen
			title = "쉬운 난이도로 바꿔 보세요"
			hint = "곡이 바뀌었어요. 이제 왼쪽 아래를 보세요.\n왼쪽 방향키로 HARD보다 쉬운 NORMAL을 골라요."
			target = game.tabs[0].get_global_rect()
			focus = target.merge(game.tabs[3].get_global_rect()).grow(4)
		SPEED:
			result = game.tabs[0].get_global_rect()
			title = "노트 속도를 낮춰 보세요"
			hint = "− 키를 누르면 노트가 더 천천히 내려와요.\n+ 키로 높일 수도 있어요. 노래 속도는 그대로예요."
			target = game.get_node("Menu/RateBox").get_global_rect()
			focus = target.merge(game.get_node("Menu/Speed").get_global_rect()).grow(8)
		OPTIONS:
			result = focus
			panel.position = Vector2(742,106)
			title = "설정을 열어 보세요"
			hint = "속도가 %.1f배로 내려갔어요. 연습값은 저장되지 않아요.\n이번엔 오른쪽 위 Settings에서 내 키를 확인해요." % demo_speed
			target = game.get_node("Menu/Options").get_global_rect()
			focus = target
		KEYS:
			panel.position = Vector2(726,206)
			title = "내가 쓸 키를 확인하세요"
			hint = "왼쪽에 보이는 앞 네 칸이 일반 노트 키예요.\n" + ("마우스 FX가 켜져 있어 넓은 노트는 마우스로 쳐요." if game.settings.mouse_fx.button_pressed else "마지막 두 칸은 넓은 노트를 치는 FX 키예요.")
			target = game.settings.get_node("Card/Done").get_global_rect()
			focus = game.settings.get_node("Card").get_global_rect()
		PLAY:
			result = chosen
			panel.position = Vector2(54,200)
			title = "이제 연주할 차례예요"
			hint = "가운데에 튜토리얼이 보이시나요?\nEnter를 누르거나 오른쪽 아래 START를 눌러요."
			target = game.get_node("Menu/Start").get_global_rect().grow(-6)
			focus = target
	action = Rect2(panel.position + Vector2(24,181),Vector2(428,60))
	cancel = Rect2(panel.position + Vector2(22,249),Vector2(148,42))
	skip = Rect2(panel.position + Vector2(267,249),Vector2(187,42))
	queue_redraw()

func handle(event: InputEvent):
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.keycode
		if key == SHORTCUTS[stage] or (stage==PLAY and key==KEY_KP_ENTER) or (stage==SPEED and key==KEY_KP_SUBTRACT):
			_advance()
		elif key==KEY_ESCAPE: _finish(false)
		elif key==KEY_TAB: _finish(true)
		else: retry = 1.4
	elif event is InputEventMouseButton and event.pressed:
		var pos: Vector2 = event.position
		if event.button_index == MOUSE_BUTTON_LEFT:
			if target.has_point(pos) or action.has_point(pos): _advance()
			elif skip.has_point(pos) and stage!=PLAY: _finish(true)
			elif cancel.has_point(pos): _finish(false)
			else: retry = 1.4
		elif game.song_window.get_global_rect().has_point(pos):
			if stage==PICK and event.button_index==MOUSE_BUTTON_WHEEL_DOWN: _advance()
			elif stage==RETURN and event.button_index==MOUSE_BUTTON_WHEEL_UP: _advance()

func _process(delta: float):
	if not visible: return
	tick += delta
	retry = maxf(0,retry-delta)
	var pos := get_local_mouse_position()
	var hot := target.has_point(pos) or action.has_point(pos) or cancel.has_point(pos) or (stage!=PLAY and skip.has_point(pos))
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if hot else CURSOR_ARROW
	queue_redraw()

func _text(at: Vector2, value: String, font_size: int, color: Color, strong := false, width := 428.0, align := HORIZONTAL_ALIGNMENT_LEFT):
	var font := bold if strong else body
	while font_size>12 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>width:
		font_size -= 1
	draw_string(font,at,value,align,width,font_size,color)

func _shade(area: Rect2, lit: Rect2):
	var window := lit.grow(9).intersection(area)
	var shade := Color(0.01,0.045,0.04,0.68)
	draw_rect(Rect2(0,area.position.y,size.x,window.position.y-area.position.y),shade)
	draw_rect(Rect2(0,window.end.y,size.x,area.end.y-window.end.y),shade)
	draw_rect(Rect2(0,window.position.y,window.position.x,window.size.y),shade)
	draw_rect(Rect2(window.end.x,window.position.y,size.x-window.end.x,window.size.y),shade)

func _draw():
	# Leave the result of the last action visible alongside the next target.
	if result.has_area():
		var upper := result if result.position.y < focus.position.y else focus
		var lower := focus if upper == result else result
		var split := (upper.end.y+lower.position.y)*0.5
		_shade(Rect2(0,0,size.x,split),upper)
		_shade(Rect2(0,split,size.x,size.y-split),lower)
	else:
		_shade(Rect2(Vector2.ZERO,size),focus)
	var pulse := 0.5 + 0.5*sin(tick*5)
	draw_rect(target.grow(5),LIME,false,2.5)
	draw_rect(target.grow(8+pulse*3),Color(LIME,0.23),false,3)
	if stage == KEYS:
		var keys: Rect2 = game.settings.get_node("Card/Key0").get_global_rect()
		draw_rect(keys.merge(game.settings.get_node("Card/Key5").get_global_rect()).grow(5),Color("91e4fa"),false,2)
	var p := panel.position
	draw_rect(panel.grow(1),Color("55716b"))
	draw_rect(panel,INK)
	draw_rect(Rect2(p,Vector2(panel.size.x,4)),LIME)
	_text(p+Vector2(24,38),"선곡 연습     %d / %d" % [stage+1,SHORTCUTS.size()],16,LIME,true)
	for i in SHORTCUTS.size():
		draw_rect(Rect2(p+Vector2(274+26*i,27),Vector2(21,6)),LIME if i<=stage else Color("405453"))
	_text(p+Vector2(24,83),title,28,PAPER,true)
	var lines := hint.split("\n")
	for i in lines.size():
		_text(p+Vector2(24,122+29*i),lines[i],17,PAPER)
	var hover := get_local_mouse_position()
	draw_rect(action,LIME.lightened(0.2) if action.has_point(hover) else LIME)
	draw_rect(Rect2(action.position+Vector2(11,9),Vector2(80,42)),INK)
	_text(action.position+Vector2(11,37),CAPS[stage],22,PAPER,true,80,HORIZONTAL_ALIGNMENT_CENTER)
	_text(action.position+Vector2(106,38),"표시된 키를 누르거나 여기를 클릭하세요" if retry>0 else ACTIONS[stage],19,INK,true,307)
	_text(cancel.position+Vector2(2,27),"연습 종료" if stage==KEYS else "Esc    연습 종료",15,PAPER if cancel.has_point(hover) else MUTED)
	if stage!=PLAY:
		_text(skip.position+Vector2(0,27),"Tab    노트 연습으로 건너뛰기",15,PAPER if skip.has_point(hover) else MUTED,false,187,HORIZONTAL_ALIGNMENT_RIGHT)
