extends SceneTree

var failures := 0

func _initialize():
	_run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func check_text(control):
	var font: Font = control.get_theme_font("font")
	var size: int = control.get_theme_font_size("font_size")
	for line in control.text.split("\n"):
		check(font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x <= control.size.x,
			"Clipped text at %s: %s" % [control.get_path(),line])

func _run():
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	var s = game.settings
	s.show()
	s.keys = [KEY_BACKSPACE,KEY_PAGEUP,KEY_PAGEDOWN,KEY_CAPSLOCK,KEY_SPACE,KEY_ALT]
	s.indicator.value = 70
	s.judge_y.value = 148
	s.indicator_y.value = 247
	s._update()
	game.level = 3
	game.data = {"title":"Layout","bpm":120,"charts":["","","","[AB]"]}
	game._apply_settings()
	check(not game.get_node("Menu/Mode").get_rect().intersects(game.get_node("Menu/Options").get_rect()),"Auto status clears settings")
	check_text(game.get_node("Menu/Controls"))
	check_text(s.get_node("Card/Help"))
	check(not s.mouse_fx.get_rect().intersects(s.get_node("Card/Help").get_rect()),"Mouse FX clears help text")
	for i in 6: check_text(s.get_node("Card/Key"+str(i)))
	check(s.get_node("Card/Key0").tooltip_text == "BACKSPACE","Full key name on hover")
	var feedback: Rect2 = game.board.get_node("Feedback").get_rect()
	check(game.timing.position.y >= feedback.end.y,"Indicator clears judgement")
	s.indicator_y.grab_focus()
	var arrow := InputEventKey.new()
	arrow.pressed = true
	arrow.keycode = KEY_LEFT
	s.handle(arrow)
	check(s.indicator_y.value + game.timing.size.y <= feedback.position.y,"Keyboard can move above combo")
	arrow.keycode = KEY_RIGHT
	s.handle(arrow)
	check(s.indicator_y.value >= feedback.end.y,"Keyboard can move below judgement")
	var editor = game.get_node("ChartEditor")
	var sheet = editor.get_node("Shortcuts/Sheet")
	check(sheet.get_global_rect().encloses(editor.get_node("Free").get_global_rect()),"Help covers Free button")
	check(sheet.get_node("Extra/Keys1").get_rect().end.y <= sheet.get_node("Extra/Section2").position.y,"Preview clears pattern shortcuts")
	editor.game_keys = s.keys.duplicate()
	for mode in [true,false]:
		editor.use_game_keys = mode
		editor._update_tools()
		check_text(sheet.get_node("EditKeys"))
		check_text(editor.get_node("StudioPanel/Sheet/RecHelp"))
		check(sheet.get_node("EditKeys").text.count("\n")==sheet.get_node("EditActions").text.count("\n"),"Shortcut rows match")
	var detail = game.get_node("PauseMenu/Card/Detail")
	check(detail.get_node("Graph").position.y >= detail.get_node("Breakdown").get_rect().end.y + 12,"Results leave room above graph")
	game.prefs_dirty = false
	game.queue_free()
	await process_frame
	print("Layout test failures: ", failures)
	quit(int(failures>0))
