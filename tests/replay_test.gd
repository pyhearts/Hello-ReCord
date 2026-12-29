extends SceneTree

const Replay = preload("res://core/replay.gd")
const MusicFX = preload("res://core/music_fx.gd")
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
	check(g.music.bus == &"Master" and not AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(&"MusicFX"),0),
		"FX notes leave the song dry when disabled")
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

func check_fx_styles():
	var bus := AudioServer.get_bus_index(&"MusicFX")
	var tap := AudioServer.get_bus_effect(bus,MusicFX.TAP) as AudioEffectFilter
	g.offset_ms = 0
	g.auto = false
	g.settings.fx_audio.select(MusicFX.Mode.OFF)
	g.settings.fx_visual.select(0)
	key(KEY_F2)
	for i in 11: key(KEY_DOWN)
	check(g.settings.fx_audio.has_focus(),"Keyboard navigation reaches FX audio")
	key(KEY_RIGHT)
	key(KEY_DOWN)
	key(KEY_RIGHT)
	key(KEY_ESCAPE)
	check(g.settings.fx_audio.selected == MusicFX.Mode.TAP_SWEEP and g.settings.fx_visual.selected == 1,
		"Select independent audio and visual styles")
	check(g.settings.fx_visual.get_item_text(1) == "Wave","Wave-only setting keeps its saved index")
	var saved := ConfigFile.new()
	g.settings.persist(saved)
	check(saved.get_value("play","fx_audio_mode") == MusicFX.Mode.TAP_SWEEP and saved.get_value("display","fx_wave"),
		"Both FX styles saved")
	for mode in [MusicFX.Mode.OFF,MusicFX.Mode.TAP_SWEEP]:
		g.settings.fx_audio.select(mode)
		g.start()
		g.music.stop()
		g.lead_in = 0
		g.audio_done = true
		step(1.0)
		g.set_lane(4,true)
		check(not g.effects.flashes.has(4) and g.effects.sparks.is_empty(),"No FX hold flash or sparks in Wave")
		check(g.effects.waves.size()==1 and g.key_nodes[4].scale.y<1.0 and g.key_nodes[5].scale.y==1.0,
			"FX hold head sends one wave and compresses only the hit key")
		step(1.08)
		g.effects._process(0.33)
		check(not g.effects.crosses[4].visible and g.effects.waves.is_empty(),"No sustained light or repeated waves on holds")
		if mode == MusicFX.Mode.OFF:
			check(g.music.bus == &"Master" and not AudioServer.is_bus_effect_enabled(bus,2),"Visuals work without audio")
		else:
			check(AudioServer.is_bus_effect_enabled(bus,2) and AudioServer.get_bus_effect(bus,2).cutoff_hz < 700,
				"Sweep cuts treble on attack")
			g.music_fx.hit(5,false,g.clock,120)
			step(1.095)
			check(AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP) and tap.cutoff_hz > AudioServer.get_bus_effect(bus,2).cutoff_hz,
				"Tap stays lighter than the initial hold sweep")
			step(1.18)
			check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP) and AudioServer.is_bus_effect_enabled(bus,2),
				"Tap expires while the hold continues")
			step(1.4)
			check(AudioServer.get_bus_effect(bus,2).cutoff_hz > 900,"Held filter opens gradually")
			g.music_fx.hit(5,true,g.clock,120,2.0)
		g.set_lane(4,false)
		check(not g.effects.flashes.has(4) and g.effects.waves.is_empty(),"No FX release effect in Wave")
		step(1.55)
		if mode != MusicFX.Mode.OFF:
			check(AudioServer.is_bus_effect_enabled(bus,2),"Second FX hold keeps filter engaged")
			g.music_fx.release(5,g.clock)
		step(1.8)
		g.effects._process(0.3)
		check(not AudioServer.is_bus_effect_enabled(bus,2) and not g.effects.crosses[4].visible,
			"Last release clears filter and glow")
		step(3.0)
		g.set_lane(5,true)
		g.set_lane(5,false)
		check(g.effects.waves.size()==1 and not g.effects.crosses[5].visible and not g.effects.flashes.has(5)
			and g.effects.sparks.is_empty() and g.key_nodes[5].scale.y<1.0,"FX tap has a wave and key response without sparks")
		g.effects._process(0.03)
		var chord_time: float = g.notes.back().time
		g.effects.flash(4,Rect2(),g.strike_y,Color.WHITE,0,100,chord_time,false)
		check(g.effects.waves.size()==1 and g.effects.waves[0].chord and not g.effects.flashes.has(4)
			and g.effects.combo_time==0,"Offset inputs on one chord reinforce a single wave")
		g.effects.flash(5,Rect2(),g.strike_y,Color.WHITE,2,101,chord_time+0.05,false)
		check(g.effects.waves.size()==2 and g.effects.waves[1].power<g.effects.waves[0].power,
			"A distinct, less accurate hit gets its own softer wave")
		check(AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP) == (mode != MusicFX.Mode.OFF),
			"Only enabled audio filters a tap")
		if mode == MusicFX.Mode.TAP_SWEEP:
			step(3.015)
			var peak := tap.cutoff_hz
			check(peak >= 1600 and peak <= 2500,"Tap reaches a moderate cutoff immediately after impact")
			step(3.055)
			check(tap.cutoff_hz > peak and tap.cutoff_hz < 20000,"Tap releases gradually")
			step(3.095)
			check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Tap restores dry music within 95 ms")
			g.music_fx.hit(4,false,g.clock,120)
		g.effects._process(0.45)
		check(g.effects.waves.is_empty() and not g.effects.crosses[5].visible,"Wave expires without a light")
		g._update_key_visuals(0.4)
		check(g.key_nodes[5].scale.y==1.0,"FX key returns to its original shape")
		g.effects.flash(5,Rect2(),g.strike_y,Color.WHITE,4,0,3.5,false)
		check(g.effects.waves.is_empty(),"A miss produces no wave")
	g.menu()
	g._stop_analysis()
	check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Leaving play clears tap filter")
	g.settings.fx_visual.select(0)
	g.settings.fx_audio.select(MusicFX.Mode.FILTERS)

func check_fx_preview(editor):
	var preview = editor.fx_preview
	var bus := AudioServer.get_bus_index(MusicFX.BUS)
	var filter := AudioServer.get_bus_effect(bus,MusicFX.SWEEP) as AudioEffectFilter
	var tap := AudioServer.get_bus_effect(bus,MusicFX.TAP) as AudioEffectFilter
	check(editor.tap_sweep and editor.player.bus == &"Editor"
		and AudioServer.get_bus_send(AudioServer.get_bus_index("Editor")) == MusicFX.BUS,
		"Editor sends pitch-corrected audio through the FX bus")
	editor._stop_audition()
	editor.seek(1.0)
	editor.toggle_play()
	preview.advance(1.32)
	var cutoff := filter.cutoff_hz
	check(AudioServer.is_bus_effect_enabled(bus,MusicFX.SWEEP) and cutoff < 2500.0,"Editor applies FX hold")
	editor.seek(1.32)
	check(is_equal_approx(filter.cutoff_hz,cutoff),"Seeking restores the hold phase")
	preview.advance(1.80)
	var fading := filter.cutoff_hz
	editor.seek(1.80)
	check(fading > cutoff and is_equal_approx(filter.cutoff_hz,fading),"Seek restores the release fade")
	editor.seek(1.32)
	editor._change_rate()
	check(is_equal_approx(filter.cutoff_hz,cutoff),"Rate change keeps the same sweep")
	editor.seek(2.9)
	check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.SWEEP)
		and not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Seek skips old notes")
	preview.advance(3.015)
	check(AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP) and tap.cutoff_hz >= 1600 and tap.cutoff_hz <= 2500,
		"Editor applies a moderate tap filter")
	preview.advance(3.05)
	var tap_fade := tap.cutoff_hz
	editor.seek(3.05)
	check(AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP) and is_equal_approx(tap.cutoff_hz,tap_fade),
		"Seeking into a tap restores the correct filter phase")
	editor.toggle_play()
	check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Stopping clears FX audio")
	editor.get_node("Scrub").button_pressed = true
	editor._audition(1.32)
	check(is_equal_approx(filter.cutoff_hz,cutoff),"Step audition uses the same filter")
	editor._stop_audition()
	check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.SWEEP),"Step audition cleanup")
	# Unsaved, off-grid FX edits must use the same sequence as a test run.
	editor.patterns[3][72] = [4]
	editor.shifts[3][Vector2i(72,4)] = 2000
	editor._refresh()
	var at: float = editor.tempo.seconds(72)
	editor.seek(at)
	editor.toggle_play()
	check(not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Shifted tap waits for its fine offset")
	preview.advance(at + 0.002)
	check(AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),"Shifted tap triggers on its chart time")
	var plan := {}
	for event in preview.events:
		if event.has("variant"): plan[roundi(editor.tempo.tick_at(event.time))] = event.variant
	editor.seek(0.0)
	editor._test()
	check(g.testing and g.fx_variants == plan and not AudioServer.is_bus_effect_enabled(bus,MusicFX.TAP),
		"F5 uses the editor's full FX plan")
	g.start()
	check(g.fx_variants == plan,"Restart reproduces the same FX plan")
	g._return_to_editor()
	editor.tap_sweep = false
	editor._refresh()
	editor.seek(1.32)
	editor.toggle_play()
	check(preview.events.is_empty() and not AudioServer.is_bus_effect_enabled(bus,MusicFX.SWEEP),
		"Disabled editor playback stays dry")
	editor.toggle_play()

func check_fx_sequence():
	var notes := {}
	var holds := {}
	for i in range(47,-1,-1):
		var lane := 4 + i % 2
		notes[i*24] = [lane]
		if i % 3 == 0: holds[Vector2i(i*24,lane)] = i*24+16
	var plan := MusicFX.variants(123,notes,holds)
	notes.sort()
	check(plan == MusicFX.variants(123,notes,holds),"Insertion order does not change FX")
	check(plan != MusicFX.variants(456,notes,holds),"Different songs can use different FX orders")
	var previous := [-1,-1]
	for i in 48:
		var kind := int(i % 3 == 0)
		check(plan[i*24] != previous[kind],"Consecutive effects of the same kind vary")
		previous[kind] = plan[i*24]

func check_mouse_fx_replay():
	g.auto = false
	g.level = 3
	g.offset_ms = 0
	g.settings.mouse_fx.button_pressed = true
	g.data = {"title":"Mouse FX health","bpm":120,"offset_ms":1000,"charts":["","","","[AB]0".repeat(12)]}
	g.catalog[g.track].chart = g.data
	g.catalog[g.track].erase("revisions")
	var chart_key: String = g.record_key()
	g.start()
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	g.input_time.enabled = false
	step(g.notes[2].time+0.16)
	check(g.counts[4]==3 and g.stats.hp==90,"Two missed FX taps and one normal miss cost 10 HP")
	step(g.notes.back().time+0.16)
	check(g.state==g.RESULT and g.stats.hp==0 and g.counts[4]==30,"Only ten normal misses end the mouse run")
	var rows := Replay.rows(g.config,chart_key)
	g.menu()
	g._stop_analysis()
	g.settings.mouse_fx.button_pressed = false
	check(not rows.is_empty(),"Mouse FX run saved")
	if rows.is_empty(): return
	g._watch(rows[0].id)
	check(g.replaying and g.run.mouse_fx,"Load mouse FX rules after disabling the option")
	if not g.replaying: return
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	step(g.notes.back().time+0.16)
	check(g.state==g.RESULT and g.counts[4]==30 and g.stats.hp==0,"Replay retains the original HP rules")
	# Version 3 had no mouse flag and deducted HP for every miss.
	var legacy_id := "3".repeat(32)
	var file := FileAccess.open(Replay.DIR+legacy_id+".hrc",FileAccess.WRITE)
	# Three groups of three misses, then both members of the lethal FX chord.
	file.store_buffer(var_to_bytes([3,chart_key,g.run.layout,0,0,2.5,0,g.run.events.slice(0,11)]))
	file.close()
	g.menu()
	g._stop_analysis()
	g.settings.mouse_fx.button_pressed = true
	g._watch(legacy_id)
	g.settings.mouse_fx.button_pressed = false
	check(g.replaying and not g.run.mouse_fx,"Version 3 ignores current mouse settings")
	if not g.replaying: return
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	step(g.notes.back().time+0.16)
	check(g.state==g.RESULT and g.counts[4]==11 and g.stats.hp==0,"Old FX misses still cost HP on playback")
	g.menu()
	g._stop_analysis()

func check_depleted_replay():
	g.auto = false
	g.level = 3
	g.preferred_level = 3
	g.offset_ms = 0
	g.data = {"title":"Survival","bpm":120,"offset_ms":1000,"charts":["","","","0".repeat(20)]}
	g.catalog[g.track].chart = g.data
	g.catalog[g.track].erase("revisions")
	var chart_key: String = g.record_key()
	g.start()
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	g.input_time.enabled = false
	step(g.notes[8].time + 0.16)
	check(g.state == g.PLAY and g.stats.hp == 10,"Nine misses leave 10 HP")
	check(not g.run.valid_for(g.notes,g.end_clock),"Reject a partial replay with HP remaining")
	step(g.notes[15].time + 0.16)
	check(g.state == g.RESULT and g.stats.hp == 0 and g.counts[4] == 10,
		"Stop exactly at the lethal miss even when a frame spans multiple notes")
	check(g.get_node("PauseMenu/Card/Header").text == "FAILED" and not g.music.playing,
		"HP depletion ends the song with a failure")
	var rows := Replay.rows(g.config,chart_key)
	check(rows.size() == 1 and Replay.exists(rows[0].id),"Early failure saved once")
	if rows.is_empty(): return
	g.menu()
	g._stop_analysis()
	g._watch(rows[0].id)
	check(g.replaying and g.state == g.PLAY and g.health.hp == 100,"Early replay starts at full HP")
	if not g.replaying: return
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	step(g.notes[16].time)
	check(g.state == g.RESULT and g.stats.hp == 0 and g.counts[4] == 10,"Replay stops at the same miss")
	check(g.config.get_value("plays",chart_key) == 1,"Replaying a failure does not record another attempt")
	# On this chart the old 8 HP penalty allowed three more misses.
	for i in range(10,13):
		g.run.add(g.notes[i].time + 0.16,Replay.RESULT,i,4)
	check(not g.run.valid_for(g.notes,g.end_clock),"New runs cannot continue after depletion")
	var legacy_id := "1".repeat(32)
	var file := FileAccess.open(Replay.DIR+legacy_id+".hrc",FileAccess.WRITE)
	file.store_buffer(var_to_bytes([1,chart_key,g.run.layout,0,0,2.5,0,g.run.events]))
	file.close()
	g.menu()
	g._stop_analysis()
	g._watch(legacy_id)
	check(g.replaying and g.state == g.PLAY,"Open a version 1 failure")
	if not g.replaying: return
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	step(g.notes[16].time)
	check(g.state == g.RESULT and g.counts[4] == 13,"Play through the last recorded legacy miss")
	# Version 2 recovered 1 HP on PERFECT, surviving the tenth miss.
	var previous := Replay.new()
	for i in 12:
		previous.add(g.notes[i].time + 0.16,Replay.RESULT,i,1 if i == 1 else 4)
	check(not previous.valid_for(g.notes,g.end_clock),"PERFECT cannot extend a new run")
	file = FileAccess.open(Replay.DIR+legacy_id+".hrc",FileAccess.WRITE)
	file.store_buffer(var_to_bytes([2,chart_key,g.run.layout,0,0,2.5,0,previous.events]))
	file.close()
	g.menu()
	g._stop_analysis()
	g._watch(legacy_id)
	check(g.replaying and g.state == g.PLAY,"Open a version 2 failure")
	if not g.replaying: return
	g.music.stop()
	g.audio_done = true
	g.lead_in = 0
	step(g.notes[10].time + 0.16)
	check(g.stats.hp == 1 and g.state == g.PLAY,"Preserve previous recovery in version 2 recordings")
	step(g.notes[12].time)
	check(g.state == g.RESULT and g.counts[4] == 11,"Version 2 stops on its recorded miss")

func _run():
	# Run in a scratch project with a separate user directory.
	if not OS.get_user_data_dir().begins_with(ProjectSettings.globalize_path("res://")):
		push_error("Use an isolated APPDATA under a scratch project for the replay test.")
		quit(1)
		return
	g=preload("res://main.tscn").instantiate()
	check_fx_sequence()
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
	g.settings.fx_audio.select(MusicFX.Mode.OFF)
	check_effect_test()
	check_fx_styles()
	var bus := AudioServer.get_bus_index(&"MusicFX")
	var key: String=g.record_key()
	g.config.set_value("scores",key,313000)
	g.lane_mode=2
	g.speed=3.7
	g.offset_ms=20
	g.visual_ms=-15
	g.data.tint="801080"
	g.start()
	check(g.music.bus == &"MusicFX" and g.preview.bus != &"MusicFX","Only gameplay music uses the FX bus")
	check(g._recording() and not g.mode_label.text.contains("UNRANKED"),"Song effects do not disable ranked play")
	g.music.stop()
	g.lead_in=0
	g.audio_done=true
	step(1.034)
	var order: Array=g.run.layout.duplicate()
	g.set_lane(order[0],true)
	check(not AudioServer.is_bus_effect_enabled(bus,0),"Regular hits leave filters off")
	g.set_lane(4,true)
	var tap: ColorRect = g.effects.crosses[order[0]]
	var hold: ColorRect = g.effects.crosses[4]
	check(not tap.visible and not hold.visible and not g.effects.sparks.is_empty(),
		"Ranked chord shows sparks without X lights")
	check(g.effects.sustain.has(4) and g.board.get_node("Beam0").texture == g.normal_beam,
		"Ranked hold uses the original glow and lane beam")
	step(1.115)
	check(AudioServer.is_bus_effect_enabled(bus,0) and AudioServer.get_bus_effect(bus,0).cutoff_hz < 1500,
		"Left FX hold cuts high frequencies")
	g.set_lane(order[0],false)
	g.music_fx.hit(5,false,g.clock,120)
	step(1.155)
	check(AudioServer.is_bus_effect_enabled(bus,0) and AudioServer.is_bus_effect_enabled(bus,1)
		and AudioServer.get_bus_effect(bus,1).cutoff_hz > 400,"Both FX filters can overlap")
	step(1.7)
	check(AudioServer.is_bus_effect_enabled(bus,0) and not AudioServer.is_bus_effect_enabled(bus,1),
		"Tap expires independently of held FX")
	g.set_lane(4,false)
	check(not g.effects.sustain.has(4) and g.effects.flashes[4].tail,"Release ends the glow and flashes the tail")
	g.effects._process(0.30)
	check(g.effects.sparks.is_empty() and not g.effects.free_sparks.is_empty(),"Spent sparks return to the pool")
	step(1.82)
	check(not AudioServer.is_bus_effect_enabled(bus,0),"FX hold ends after key release")
	g.set_lane(order[1],true)
	g.set_lane(order[1],false)
	step(2.18)
	step(2.49)
	g.set_lane(order[2],true)
	g.set_lane(order[2],false)
	step(3.023)
	g.set_lane(5,true)
	g.set_lane(5,false)
	check(AudioServer.is_bus_effect_enabled(bus,1),"Right FX tap survives keyup")
	step(7.0)
	check(not AudioServer.is_bus_effect_enabled(bus,1),"No FX left on results")
	check(g.state==g.RESULT,"Manual result")
	var counts: Array=g.counts.duplicate()
	var expected: int=g.score()
	var combo: int=g.peak
	var hp: float=g.stats.hp
	check(g.config.get_value("marks",key)==g.RunStats.mark(counts,hp),"Ranked badge uses final HP")
	check(counts[4]==1 and counts[0]>=3 and combo==3,"Mixed grades, combo and hold")
	var disk := ConfigFile.new()
	check(disk.load("user://records.cfg")==OK,"Load saved scores")
	check(disk.get_value("play","fx_audio_mode") == MusicFX.Mode.FILTERS,"FX audio setting saved")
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
	check(AudioServer.is_bus_effect_enabled(bus,0),"Replay FX survives pause and resume")
	check(g.held[4] and not g.held[order[0]],"Reproduce keyup")
	check(g.get_node("Game/Left/BPM").text.contains("5.55×"),"Tempo changes use the recorded speed")
	g.start()
	check(not AudioServer.is_bus_effect_enabled(bus,0),"Restart clears the previous FX hold")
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
	g.settings.fx_audio.select(MusicFX.Mode.TAP_SWEEP)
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
	check_fx_preview(editor)
	editor._close()
	g._stop_analysis()
	check_mouse_fx_replay()
	check_depleted_replay()
	g.prefs_dirty=false
	g.music.stream=null
	g.preview.stream=null
	g.queue_free()
	await create_timer(0.7).timeout
	print("Replay and UI test failures: ",failures)
	quit(int(failures>0))
