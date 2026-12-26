extends SceneTree

const Replay = preload("res://core/replay.gd")
var failures := 0
var g

func _initialize():
	_run.call_deferred()

func check(ok: bool, detail: String):
	if not ok:
		failures+=1
		push_error(detail)

func step(seconds: float):
	g._process(seconds-g.clock)

func key(code: Key, ctrl:=false, echo:=false):
	var event:=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.ctrl_pressed=ctrl
	event.pressed=true
	event.echo=echo
	root.push_input(event,true)
	event=event.duplicate()
	event.pressed=false
	event.echo=false
	root.push_input(event,true)

func test_shortcut(first: Key, second: Key):
	var event := InputEventKey.new()
	event.ctrl_pressed = true
	event.pressed = true
	event.keycode = first
	event.physical_keycode = first
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	check(g.state == g.MENU,"One letter with Ctrl does not start test mode")
	key(second,true)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	check(g.state == g.EFFECT_TEST and g.effect_test,"Ctrl+T+M opens X preview")

func check_effect_test():
	var normal_strength: float = g.effects.strength
	var previous_auto: bool = g.auto
	var original_beam: Texture2D = g.board.get_node("Beam0").texture
	g.data.tint = "801010"
	g.auto = true
	g.effects.strength = 0
	test_shortcut(KEY_T,KEY_M)
	g.set_lane(0,true)
	g.set_lane(4,true)
	var lights: Array = g.effects.crosses
	var first_accent: Color = lights[0].material.get_shader_parameter("accent")
	check(first_accent.g > first_accent.r and first_accent.g > first_accent.b,"Green hits on a red song")
	var beam_color: Color = g.board.get_node("Beam0").texture.gradient.colors[1]
	check(Color(beam_color,1.0).is_equal_approx(first_accent),"Beam matches the green hit")
	check(lights[0].material.get_shader_parameter("pulse") < 0.0,"Preview starts with a thin tap")
	check(lights[0].visible and lights[4].visible and lights[0].material != lights[4].material,
		"Independent X lights for regular and FX keys even on auto")
	check(g.effects.sparks.is_empty() and not g._recording(),"Free input bypasses sparks and score recording")
	var full: float = lights[0].scale.x
	g.effects._process(0.35)
	check(lights[0].material.get_shader_parameter("pulse") >= 0.0,"Preview widens only when held")
	check(lights[0].visible and lights[0].scale.x >= 0.85 * full,"Hold keeps a full, pulsing star")
	var held_scale: float = lights[0].scale.x
	g.effects._process(0.05)
	check(not is_equal_approx(held_scale,lights[0].scale.x),"Held star pulses after the initial flash")
	g.set_lane(0,false)
	check(g.effects.flashes[0].tail,"Long release triggers a separate X")
	check(lights[0].material.get_shader_parameter("pulse") < 0.0,"Release returns to the thin X")
	g.effects._process(0.18)
	check(is_equal_approx(lights[0].material.get_shader_parameter("age"),0.18)
		and lights[4].material.get_shader_parameter("pulse") >= 0.0,"Afterglow while FX is still held")
	g.effects._process(0.12)
	check(not lights[0].visible and lights[4].visible,"Released X expires independently")
	g.set_lane(1,true)
	g.effects._process(0.06)
	g.set_lane(1,false)
	g.effects._process(0.04)
	check(is_equal_approx(lights[1].material.get_shader_parameter("age"),0.1),"Short taps contract without a second flash")
	g.effects._process(0.17)
	check(not lights[1].visible,"Tap afterglow ends after 260 ms")
	key(KEY_ESCAPE)
	g._stop_analysis()
	check(g.state == g.MENU and not g.effect_test and not g.held[4] and not lights[4].visible,
		"Exiting clears held preview keys")
	check(g.effects.strength == normal_strength,"Restore configured effect strength")
	check(g.board.get_node("Beam0").texture == original_beam,"Restore normal lane tint")
	g.auto = false
	g.data.tint = "101080"
	test_shortcut(KEY_M,KEY_T)
	var next_accent: Color = lights[0].material.get_shader_parameter("accent")
	check(next_accent == first_accent and lights[5].material.get_shader_parameter("accent") == first_accent,
		"Normal and FX lights stay green after selecting a blue song")
	# Flush pending menu preferences before comparing saved play data.
	g._save_preferences()
	var before: String = g.config.encode_to_text()
	key(KEY_ENTER)
	check(g.state == g.PLAY and g.effect_test and not g._recording(),"Selected song uses unranked X mode")
	g.music.stop()
	g.lead_in = 0
	g.audio_done = true
	step(1.0)
	g.set_lane(0,true)
	g.set_lane(4,true)
	check(g.effects.sparks.is_empty() and lights[0].visible and lights[4].visible,"Test song keeps only X effects")
	check(lights[0].material.get_shader_parameter("pulse") < 0.0 and lights[4].material.get_shader_parameter("pulse") >= 0.0,
		"Chart tap and hold use different widths immediately on the same chord")
	g.set_lane(0,false)
	g.set_lane(4,false)
	step(g.end_clock + 1.0)
	g._process(0.5)
	check(g.state == g.RESULT and g.config.encode_to_text() == before,"Test song never writes results")
	key(KEY_ESCAPE)
	g._stop_analysis()
	check(g.state == g.MENU and g._recording() and g.note_area.visible and not g.effects.x_mode,"Normal gameplay restored")
	g.data.erase("tint")
	g.auto = previous_auto

func _run():
	# Run in a scratch project with a separate user directory.
	if not OS.get_user_data_dir().begins_with(ProjectSettings.globalize_path("res://")):
		push_error("Use an isolated APPDATA under a scratch project for the replay test.")
		quit(1)
		return
	g=preload("res://main.tscn").instantiate()
	root.add_child(g)
	g.set_process(false)
	g._stop_analysis()
	key(KEY_F1)
	check(g.get_node("Menu/Keyboard").visible,"Keyboard help")
	key(KEY_ESCAPE)
	key(KEY_F2)
	check(g.settings.visible and g.settings.volume.has_focus(),"Settings focus")
	key(KEY_DOWN)
	var before: float=g.settings.offset.value
	key(KEY_RIGHT)
	check(g.settings.offset.value==before+1,"Keyboard offset step")
	key(KEY_ESCAPE)
	key(KEY_F,true)
	check(g.get_node("Menu/Search").has_focus(),"Search focus")
	key(KEY_ESCAPE)
	var prev: int=g.track
	key(KEY_DOWN,false,true)
	check(g.track==(prev+1)%g.catalog.size(),"Held arrow repeat")
	g._stop_analysis()
	g.config=ConfigFile.new()
	g.level=3
	g.preferred_level=3
	g.data={"title":"Replay test","bpm":120,"offset_ms":1000,"charts":["0","","","[0A]--1-32-B"],"holds":[[],[],[],[[0,4,60]]]}
	# Accelerate and slow down across the FX hold, reaching the original tempo at its tail.
	g.data.bpm_changes=[{"tick":12,"bpm":180},{"tick":36,"bpm":90},{"tick":60,"bpm":120}]
	g.catalog[g.track].chart=g.data
	g.catalog[g.track].erase("revisions")
	check_effect_test()
	var key: String=g.record_key()
	g.config.set_value("scores",key,313000)
	g.lane_mode=2
	g.speed=3.7
	g.offset_ms=20
	g.visual_ms=-15
	g.data.tint="801080"
	g.start()
	check(g._recording() and not g.mode_label.text.contains("UNRANKED"),"Song effects do not disable ranked play")
	g.music.stop()
	g.lead_in=0
	g.audio_done=true
	step(1.034)
	var order: Array=g.run.layout.duplicate()
	g.set_lane(4,true)
	g.set_lane(order[0],true)
	var tap: ColorRect = g.effects.crosses[order[0]]
	var hold: ColorRect = g.effects.crosses[4]
	check(not tap.visible and not hold.visible and not g.effects.sparks.is_empty(),
		"Ranked chord shows sparks without X lights")
	check(g.effects.sustain.has(4) and g.board.get_node("Beam0").texture == g.normal_beam,
		"Ranked hold uses the original glow and lane beam")
	step(1.115)
	g.set_lane(order[0],false)
	step(1.7)
	g.set_lane(4,false)
	check(not g.effects.sustain.has(4) and g.effects.flashes[4].tail,"Release ends the glow and flashes the tail")
	g.effects._process(0.30)
	check(g.effects.sparks.is_empty() and not g.effects.free_sparks.is_empty(),"Spent sparks return to the pool")
	step(1.82)
	g.set_lane(order[1],true)
	g.set_lane(order[1],false)
	step(2.18)
	step(2.49)
	g.set_lane(order[2],true)
	g.set_lane(order[2],false)
	step(3.023)
	g.set_lane(5,true)
	g.set_lane(5,false)
	step(7.0)
	check(g.state==g.RESULT,"Manual result")
	var counts: Array=g.counts.duplicate()
	var expected: int=g.score()
	var combo: int=g.peak
	var hp: float=g.stats.hp
	check(g.config.get_value("marks",key)==g.RunStats.mark(counts,hp),"Ranked badge uses final HP")
	check(counts[4]==1 and counts[0]>=3 and combo==3,"Mixed grades, combo and hold")
	var disk := ConfigFile.new()
	check(disk.load("user://records.cfg")==OK,"Load saved scores")
	g.config=disk
	g.menu()
	g._stop_analysis()
	var board=g.scoreboard
	check(board.items.size()==2 and board.items[1].score==313000,"Retain old best")
	if board.items.size()<2:
		quit(1)
		return
	var id: String=board.items[0].id
	check(Replay.exists(id),"Replay file present")
	check(not Replay.new().load_run("other",id),"Revision mismatch")
	g.lane_mode=0
	g.offset_ms=-45
	g.speed=1.2
	g.auto=true
	await create_timer(0.55).timeout
	var pos: Vector2=board.get_node("Row0").get_global_rect().get_center()
	var motion:=InputEventMouseMotion.new()
	motion.position=pos
	root.push_input(motion,true)
	for down in [true,false]:
		var click:=InputEventMouseButton.new()
		click.button_index=MOUSE_BUTTON_LEFT
		click.position=pos
		click.pressed=down
		root.push_input(click,true)
	check(g.replaying and g.run.layout==order and g.run.speed==3.7,"Click opens recorded random layout")
	if not g.replaying:
		quit(1)
		return
	g.music.stop()
	g.audio_done=true
	g.lead_in=0
	step(1.04)
	check(g.held[4] and g.held[order[0]],"Reproduce keydown")
	check(not hold.visible and not tap.visible and not g.effects.sparks.is_empty(),
		"Replay uses the same sparks as ranked play")
	g.pause_game()
	g.begin_resume()
	g.resume_game()
	step(1.22)
	check(g.held[4] and not g.held[order[0]],"Reproduce keyup")
	check(g.get_node("Game/Left/BPM").text.contains("5.55×"),"Tempo changes use the recorded speed")
	g.start()
	g.music.stop()
	g.audio_done=true
	g.lead_in=0
	for i in 44:
		g._process(0.173)
		if g.state==g.RESULT: break
	check(g.state==g.RESULT and g.score()==expected and g.counts==counts and g.peak==combo,"Exact results at a different frame rate")
	check(g.stats.hp == hp,"Replay reproduces final HP")
	check(g.config.get_value("plays",key)==1 and Replay.rows(g.config,key).size()==2,"Replay is unranked")
	g.menu()
	g._stop_analysis()
	check(g.speed==1.2 and g.auto and not g.replaying,"Restore settings")
	g.run.save_run(g.config,key,123456,0)
	g.run.save_run(g.config,key,212222,0)
	board.refresh(g.config,key)
	key(KEY_TAB)
	key(KEY_RIGHT)
	check(board.page==1 and board.items[3].score==123456,"Sort and keyboard paging")
	key(KEY_ESCAPE)
	g.open_editor()
	var editor=g.get_node("ChartEditor")
	editor._stop_analysis()
	editor.get_node("KeyMode").pressed.emit()
	check(editor.transport_key==KEY_ENTER and editor.edit_keys[4]==KEY_SPACE,"Game key mode")
	editor.get_node("ZoomIn").pressed.emit()
	check(editor.timeline.zoom==1.25,"Toolbar zoom")
	editor.seek(1.0)
	editor._jump_note(1)
	check(absf(editor.play_time-1.75)<0.001,"Next note")
	editor._close()
	g._stop_analysis()
	g.prefs_dirty=false
	g.music.stream=null
	g.preview.stream=null
	g.queue_free()
	await create_timer(0.7).timeout
	print("Replay and UI test failures: ",failures)
	quit(int(failures>0))
