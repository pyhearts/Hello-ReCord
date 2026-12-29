extends SceneTree

const Store = preload("res://song_store.gd")
const Rules = preload("res://core/judgement.gd")
const RunStats = preload("res://core/run_stats.gd")
const Tempo = preload("res://core/tempo_map.gd")
var failures := 0

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func _initialize():
	_run.call_deferred()

func check_health():
	var stats := RunStats.new(100)
	var note := {"lane": 0, "time": 1.0, "end": 1.0, "raw": 1.0}
	check(stats.hp == 100, "Start at full HP")
	stats.add(note,0,100,0)
	check(stats.hp == 100, "HP capped at 100")
	for i in 6: stats.add(note,3,40,120)
	check(stats.hp == 70 and RunStats.mark([1,0,0,6,0],stats.hp) == RunStats.FULL_COMBO,
		"The 70 marker is independent of clearing")
	check(RunStats.mark([0,0,0,0,1],0.1) == RunStats.CLEAR,"Any positive HP clears")
	for i in 7: stats.add(note,4,0,0)
	check(stats.hp == 0 and RunStats.mark([1,0,0,6,7],stats.hp) == RunStats.FAILED,"Zero HP fails")
	stats.add(note,0,100,0)
	check(stats.hp == 0, "Depleted HP cannot recover")
	for count in [21,100,352,2000]:
		stats = RunStats.new(count)
		stats.add(note,3,40,120)
		check(stats.hp == 95, "GOOD costs 5 HP on %d notes" % count)
		stats.add(note,4,0,0)
		check(stats.hp == 85, "MISS costs 10 HP on %d notes" % count)
		for grade in 3:
			var before := stats.hp
			stats.add(note,grade,Rules.WEIGHTS[grade],0)
			check(stats.hp-before == (1 if grade == 0 else 0),"Only PERFECT+ restores 1 HP on %d notes, grade %d" % [count,grade])
	# The opening chord in Freedom Dive combines one tap and two FX notes.
	var group := [note, {"lane":4,"time":1.0,"end":1.0,"raw":1.0},
		{"lane":5,"time":1.0,"end":1.0,"raw":1.0}]
	for order in [[3,0,1],[0,1,3],[1,3,0]]:
		stats = RunStats.new(21,group)
		for i in 3:
			stats.add(group[i],order[i],Rules.WEIGHTS[order[i]],0)
			if i<2: check(stats.hp==100,"No partial HP during chord")
		check(stats.hp==96,"Chord HP ignores input order even at maximum HP")
	var protected := RunStats.new(3,group,RunStats.HP_STEPS,true)
	for n in group: protected.add(n,4,0,0)
	check(protected.hp==90 and protected.lane_miss[4]==1 and protected.lane_miss[5]==1,
		"Mouse FX misses count but only the regular chord member costs HP")
	protected.add({"lane":4,"time":2.0,"end":2.0,"raw":2.0},3,40,120)
	check(protected.hp==85,"Mouse FX still applies GOOD damage")
	protected.add({"lane":5,"time":3.0,"end":3.0,"raw":3.0},0,100,0)
	check(protected.hp==86,"Mouse FX still earns PERFECT+ recovery")
	stats = RunStats.new(3)
	stats.add(note,4,0,0,0)
	for i in 2: stats.add({"lane":i,"time":6.0,"end":6.0,"raw":6.0},4,0,0,1)
	check(stats.practice_target(PackedInt32Array([0,0]),PackedInt32Array([1,2]))==6.0,"Practice prioritizes repeated misses")

func check_practice_holds(game):
	game.data = {"title":"Boundaries","bpm":120,"chart_version":2,
		"charts":[[],[],[],[[288,0,432,0],[768,2,768,0],[1296,1,1392,0]]]}
	game.level = 3
	game.auto = true
	game.start()
	game.music.stop()
	game.state = game.RESULT
	game._practice_section(8.0)
	check(game.run_first==2.0 and game.run_last==16.0,"Expand both practice boundaries for crossing holds")
	check(game.notes.size()==3 and game.notes.back().end==14.5,"Practice keeps full tails")
	game.practice = false

func check_gauge(gauge):
	var marker = gauge.get_node("Threshold")
	var marker_y: float = marker.position.y
	check(gauge.hp == 100 and gauge.strip.get_shader_parameter("surface") == 1.0,"Gauge starts full")
	gauge.display(25.0)
	gauge.display(50.0)
	gauge.advance(1.0/60.0)
	var first: float = gauge.strip.get_shader_parameter("surface")
	check(first > 0.25 and first < 0.5 and gauge.hp == 50.0,"Health gains animate without delaying HP")
	gauge.advance(1.0/60.0)
	var second: float = gauge.strip.get_shader_parameter("surface")
	check(second > first and second < 0.5,"Fill advances smoothly")
	gauge.reset()
	gauge.display(25.0)
	gauge.display(50.0)
	gauge.advance(1.0/30.0)
	check(is_equal_approx(second, gauge.strip.get_shader_parameter("surface")),"Fill is frame-rate independent")
	gauge.advance(0.6)
	for frame in 120:
		gauge.advance(1.0/60.0)
		check(gauge.strip.get_shader_parameter("surface") == 0.5,"Settled gauge remains stationary")
	gauge.display(49.0)
	check(is_equal_approx(gauge.strip.get_shader_parameter("surface"),0.49),"Damage lowers the fill immediately")
	gauge.display(69.9)
	gauge.advance(0.6)
	check(gauge.strip.get_shader_parameter("surface") < 0.7,"Fill stays below the threshold at 69.9")
	gauge.display(70.0)
	gauge.advance(0.6)
	check(is_equal_approx(gauge.strip.get_shader_parameter("surface"),0.7),"Exactly 70 stays on the marker")
	check(marker.get_node("Arrow").visible and not marker.get_node("Check").visible, "70 shows the lower HP color")
	gauge.display(70.1)
	check(marker.get_node("Check").visible and not marker.get_node("Arrow").visible, "Above 70 lights the check")
	gauge.advance(0.6)
	check(gauge.strip.get_shader_parameter("surface") > 0.7 and marker.position.y == marker_y,
		"Passing fill stays above the fixed threshold")
	gauge.display(65.0)
	check(marker.get_node("Arrow").visible and is_equal_approx(gauge.strip.get_shader_parameter("level"),0.65),
		"Damage updates the live bar and marker immediately")
	check(gauge.strip.get_shader_parameter("trail") > 0.65, "Lost health briefly remains visible")
	gauge.advance(0.3)
	check(is_equal_approx(gauge.strip.get_shader_parameter("trail"),0.65), "Damage trail expires")
	gauge.display(100.0)
	gauge.display(80.0)
	gauge.reset()
	gauge.advance(0.1)
	check(gauge.strip.get_shader_parameter("surface") == 1.0 and gauge.strip.get_shader_parameter("trail") == 0.0,
		"Restart refills the gauge and clears damage")

func check_fx_edges(game):
	var bars: Array[Rect2] = []
	for lane in 6:
		var note := {"lane":lane,"time":1.0,"end":2.0}
		game.spawn(note)
		var rect: Rect2 = note.bar.get_rect()
		bars.append(rect)
		var hold_x: float = rect.position.x + note.body.get_rect().get_center().x
		check(hold_x + game.note_area.position.x == game.key_nodes[lane].get_rect().get_center().x,"Hold stays centered")
	for side in 2:
		var fx := bars[4+side]
		check(fx.position.x < bars[side*2].position.x and fx.end.x > bars[side*2+1].end.x,"FX visible beyond both regular notes")
		check(fx.position.x >= 0 and fx.end.x <= game.note_area.size.x,"Unclipped FX edges")
	check(bars[4].end.x < bars[5].position.x,"Separate left and right FX")
	for note in game.active: game.recycle(note)
	game.active.clear()

func mouse_move(game, direction: Vector2):
	var event := InputEventMouseMotion.new()
	event.relative = direction
	game.clock_tick_us = Time.get_ticks_usec()
	game._input(event)

func fx_touch(game, index: int, down: bool):
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = down
	game.clock_tick_us = Time.get_ticks_usec()
	game._input(event)

func start_fx_input_test(game):
	game.start()
	game.music.stop()
	game.lead_in = 0
	game.audio_done = true
	game.input_time.enabled = false
	game.clock = 1.0
	game._process(0.0)

func check_mouse_fx(game):
	var option: CheckButton = game.settings.mouse_fx
	var previous := option.button_pressed
	option.button_pressed = false
	game.level = 3
	game.auto = false
	game.offset_ms = 0
	game.data = {"title":"Mouse FX","bpm":120,"chart_version":2,"charts":[[],[],[],[
		[96,0,96,0],[96,4,96,0],[96,5,96,0],[108,4,108,0],[144,4,144,0],[144,5,144,0],
		[192,4,240,0],[288,5,384,0],[408,4,456,0],[480,4,528,0],[480,5,528,0],
		[576,4,576,0],[576,5,576,0],[624,4,624,0],[624,5,624,0],
		[648,4,648,0],[672,5,672,0],[696,4,696,0],[720,5,720,0],
		[744,4,744,0],[768,4,768,0],[768,5,816,0],[792,4,792,0],
		[864,5,864,0],[876,5,876,0],
		[912,4,912,0],[924,5,924,0],[960,4,984,0],[960,5,1008,0],
		[1056,4,1104,0],[1056,5,1104,0],[1152,4,1164,0]]]}
	start_fx_input_test(game)
	mouse_move(game,Vector2.LEFT)
	fx_touch(game,0,true)
	fx_touch(game,0,false)
	check(game.run.events.is_empty(),"Disabled mouse FX ignores motion and touch")
	game.set_lane(0,true)
	game.set_lane(0,false)
	game.set_lane(4,true)
	game.set_lane(4,false)
	game._process(0.16)
	check(game.counts[0]==2 and game.stats.hp==92,"Mouse FX off applies two recoveries and one FX miss")
	option.button_pressed = true
	start_fx_input_test(game)
	for code in [game.bindings[4],game.bindings[5],KEY_K]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = true
		game._input(event)
		event.pressed = false
		game._input(event)
	check(game.run.events.is_empty() and not game.held[4] and not game.held[5],
		"Mouse FX rejects FX keys and the alternate K binding")
	var saved := ConfigFile.new()
	game.settings.persist(saved)
	check(saved.get_value("play","mouse_fx",false),"Remember mouse FX option")
	mouse_move(game,Vector2.ZERO)
	check(game.run.events.is_empty(),"Zero motion cannot hit FX")
	mouse_move(game,Vector2.UP)
	check(game.counts[0]==2 and game.notes[0] in game.active and not game.notes[1] in game.active and not game.notes[2] in game.active,"One vertical motion hits the FX chord and leaves the normal note")
	game.set_lane(0,true)
	game.set_lane(0,false)
	game._process(0.01)
	mouse_move(game,Vector2.LEFT)
	check(game.counts[0]==3,"One sweep does not hit a later FX early")
	game._process(0.115)
	mouse_move(game,Vector2.RIGHT)
	check(game.counts[0]==4,"Right motion can hit a left FX")
	game._process(0.375)
	fx_touch(game,0,true)
	check(game.counts[0]==6 and game.held[4] and game.held[5],"Touch presses both FX")
	fx_touch(game,0,false)
	game._process(0.5)
	mouse_move(game,Vector2.LEFT)
	check(game.held[4],"Motion starts an FX hold")
	game.pause_game()
	mouse_move(game,Vector2.RIGHT)
	check(not game.held[4] and game.mouse_holds.is_empty(),"Pause clears movement")
	game.resume_game()
	check(game.held[4],"Mouse FX resumes without needing to move again")
	game._process(0.501)
	check(game.counts[0]==7 and not game.held[4],"A single motion sustains a hold through its tail")
	game._process(3.0-game.clock)
	game.set_lane(5,true)
	check(not game.held[5],"Keyboard cannot start an FX hold")
	game._process(0.2)
	game.set_lane(5,false)
	check(game.counts[4]==1 and game.combo==0 and game.stats.hp==100,"Missed FX hold breaks combo without damage")
	game._process(4.25-game.clock)
	mouse_move(game,Vector2.LEFT)
	game.set_lane(4,true)
	game.set_lane(4,false)
	game._process(0.3)
	check(game.held[4],"Keyboard release cannot cancel an automatic FX hold")
	game._process(0.201)
	check(game.counts[0]==8 and game.mouse_holds.is_empty(),"Mouse FX releases automatically at the tail")
	game._process(5.0-game.clock)
	fx_touch(game,0,true)
	fx_touch(game,1,true)
	fx_touch(game,0,false)
	check(game.held[4] and game.held[5],"Second finger keeps both FX down")
	game._process(0.45)
	game.set_lane(4,true)
	fx_touch(game,1,false)
	check(not game.held[4] and not game.held[5],"Keyboard cannot take over a touch hold in mouse mode")
	game.set_lane(4,false)
	check(game.counts[0]==10,"Touch sustains both FX holds")
	game._process(6.0-game.clock)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	game._input(click)
	click.pressed = false
	game._input(click)
	check(game.counts[0]==12 and not game.held[4] and not game.held[5],"Touchpad click taps both lanes")
	game._process(6.5-game.clock)
	click.pressed = true
	game._input(click)
	# Tap-and-drag can keep the left button pressed across directional inputs.
	game._process(0.25)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2.LEFT
	game._input(drag)
	check(game.counts[0]==15,"Left drag works while the tap is still held")
	game._process(0.25)
	drag.relative = Vector2.DOWN
	game._input(drag)
	check(game.counts[0]==16,"Downward drag hits a right FX without lifting the finger")
	game._process(0.25)
	mouse_move(game,Vector2.LEFT)
	check(game.counts[0]==17 and not game.held[4] and not game.held[5],"Unpressed motion recovers a missing button-up")
	click.pressed = false
	game._input(click)
	game._process(0.25)
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2.RIGHT
	game._input(motion)
	check(game.counts[0]==18,"Unscaled horizontal motion works when relative is zero")
	game._process(0.25)
	var swipe := InputEventScreenDrag.new()
	swipe.relative = Vector2.LEFT
	game._input(swipe)
	check(game.counts[0]==19,"Direct drag events support directional FX")
	game._process(0.25)
	click.pressed = true
	game._input(click)
	game._process(0.25)
	drag.relative = Vector2.RIGHT
	game._input(drag)
	drag.relative = Vector2.LEFT
	game._input(drag)
	check(game.counts[0]==21 and game.held[5] and game.counts[4]==1,"Dragging does not break a held FX")
	game._process(0.25)
	click.pressed = false
	game._input(click)
	check(game.counts[0]==22,"Contact hold ends on release after dragging")
	game._process(9.0-game.clock)
	game.fx_warp_target = Vector2(640,360)
	motion.position = Vector2(640,360)
	motion.screen_relative.x = 600.0
	game._input(motion)
	check(game.counts[0]==22,"Pointer recenter cannot trigger the opposite FX")
	game.fx_warp_target = Vector2(640,360)
	motion.position.x = 644.0
	motion.screen_relative.x = -596.0
	game._input(motion)
	check(game.counts[0]==23,"Motion coalesced with a recenter still hits FX")
	game._process(0.06)
	mouse_move(game,Vector2.RIGHT)
	check(game.counts[0]==23,"Continued motion does not consume a distant note")
	game._process(0.05)
	mouse_move(game,Vector2.RIGHT)
	check(game.counts[0]==24,"A sweep ending just before the beat still counts")
	game._process(9.5-game.clock)
	mouse_move(game,Vector2.DOWN)
	check(game.counts[0]==25 and game.counts[3]==0,"A later FX is not part of the chord")
	game._process(0.125)
	mouse_move(game,Vector2.LEFT)
	check(game.counts[0]==26,"Opposite movement hits the next FX")
	game._process(10.0-game.clock)
	mouse_move(game,Vector2.UP)
	check(game.held[4] and game.held[5],"Both FX holds start together")
	game._process(0.3)
	check(not game.held[4] and game.held[5],"Unequal FX tails finish independently while stationary")
	game._process(0.201)
	check(game.counts[0]==28 and not game.held[4] and not game.held[5],"Both FX holds finish at their own tails")
	game._process(11.0-game.clock)
	click.pressed = true
	game._input(click)
	click.pressed = false
	game._input(click)
	game._process(0.25)
	check(game.held[4] and game.held[5],"Touchpad tap auto-holds both FX after button-up")
	game._process(0.251)
	check(game.counts[0]==30 and game.mouse_holds.is_empty(),"Touchpad auto-hold ends without moving")
	# An 80 ms late start leaves only 45 ms of this short hold.
	game._process(12.08-game.clock)
	mouse_move(game,Vector2.ONE)
	game._process(0.05)
	check(game.counts[2]==1 and game.counts[4]==1 and not game.held[4],"Auto-hold preserves the late head grade")
	check(game.run.valid_for(game.notes,game.end_clock),"Mouse FX replay is valid")
	game.pause_game()
	option.button_pressed = previous

func check_tempo_scroll(game):
	var previous_speed: float = game.speed
	game.level = 3
	game.speed = 2.5
	game.visual_ms = 20.0
	game.offset_ms = 40.0
	game.data = {"title":"Tempo scroll","bpm":120,"chart_version":2,
		"bpm_changes":[{"tick":192,"bpm":180},{"tick":336,"bpm":60}],
		"charts":[[],[],[],[[180,4,240,0],[216,1,216,0],[384,2,384,1000]]]}
	game.start()
	game.music.stop()
	game.audio_done = true
	game.lead_in = 0
	var pixels: float = game.travel_distance * game.run.speed / game.NOTE_TRAVEL_SECONDS
	var hold: Dictionary = game.notes[0]
	var tap: Dictionary = game.notes[1]
	var slow: Dictionary = game.notes[2]
	# Sample both sides of the 2 s boundary using the visual calibration.
	game.clock = 1.77
	game._process(0.0)
	check(hold.has("bar") and tap.has("bar"),"Notes appear before the speed change")
	if not hold.has("bar") or not tap.has("bar"): return
	var y: float = tap.bar.position.y
	check(absf(hold.body.size.y-0.625*pixels)<0.01,"FX hold spans both tempos")
	game.clock = 1.82
	game._process(0.0)
	check(absf(tap.bar.position.y-y-0.05*pixels)<0.01,"Initial scroll speed")
	game.clock = hold.time
	game.set_lane(4,true)
	check(game.stats.hp == 100, "Hold press does not change HP before release")
	game.clock = 2.02
	game._process(0.0)
	check(absf(game.travel_distance-tap.bar.get_rect().end.y-0.25*pixels)<0.01,"Continuous position at tempo change")
	check(game.get_node("Game/Left/BPM").text.contains("3.75×"),"Effective speed shown")
	check(absf(hold.body.size.y-0.5*pixels)<0.01,"Remaining hold follows new speed")
	y = tap.bar.position.y
	game.clock = 2.07
	game._process(0.0)
	check(absf(tap.bar.position.y-y-0.075*pixels)<0.01,"180 BPM scrolls 1.5 times as fast")
	game.pause_game()
	game.begin_resume()
	game._process(2.9)
	check(absf(tap.bar.position.y-y+0.05*pixels)<0.01,"Countdown crosses tempo boundary continuously")
	game._process(0.11)
	game.set_lane(4,true)
	game.clock = tap.raw+0.02
	game._process(0.0)
	check(absf(tap.bar.get_rect().end.y-game.travel_distance)<0.01,"Visual offset sets the line crossing")
	game.clock = tap.time
	game.set_lane(1,true)
	game.clock = hold.end
	game.set_lane(4,false)
	check(game.stats.hp == 100, "FX hold completion awards HP")
	check(game.counts==[2,0,0,0,0],"Judgements still use the audio clock")
	game.health.advance(0.6)
	game.clock = 3.02
	game._process(0.0)
	check(game.health.strip.get_shader_parameter("surface") == 1.0,"Full gauge stays full at a tempo change")
	check(slow.has("bar"),"Slow section spawns more than one second ahead")
	if slow.has("bar"):
		y = slow.bar.position.y
		game.clock = 3.12
		game._process(0.0)
		check(absf(slow.bar.position.y-y-0.05*pixels)<0.01,"60 BPM halves scroll speed")
		game.clock = 4.021
		game._process(0.0)
		check(game.health.strip.get_shader_parameter("surface") == 1.0,"Full gauge stays still across beats")
		check(absf(slow.bar.get_rect().end.y-game.travel_distance)<0.01,"Fine shift survives slowdown")
	game.offset_ms = 0.0
	game.visual_ms = 0.0
	game.practice = true
	game.practice_from = 10.0
	game.practice_to = 12.0
	game.speed = 0.6
	game.data = {"title":"Slow start","bpm":120,"chart_version":2,
		"bpm_changes":[{"tick":192,"bpm":30}],"charts":[[],[],[],[[384,1,384,0]]]}
	game.start()
	game._process(0.0)
	check(game.lead_in<=3.0 and game.notes[0].bar.get_rect().end.y<0.01,"Slow practice starts above the lane without a long wait")
	game._process(1.5)
	var before_pause: float = game.notes[0].bar.position.y
	game.pause_game()
	game.begin_resume()
	game._process(3.0)
	check(is_equal_approx(game.notes[0].bar.position.y,before_pause),"Resume preserves a slow section's lead-in")
	game.practice = false
	game.speed = previous_speed

func check_difficulty_scroll():
	var chart := {"title":"Scroll","bpm":120,"chart_version":2,
		"bpm_changes":[{"tick":192,"bpm":180}],
		"scroll_changes":[[],[],[{"tick":96,"rate":0.25},{"tick":192,"rate":0.5},{"tick":240,"rate":1}],[]],
		"charts":[[],[],[[48,0,288,0]],[[48,0,288,0]]]}
	check(Store.valid(chart),"Scroll multipliers are stored per difficulty")
	var mx := Tempo.new(120,0,chart.bpm_changes,Store.scroll_changes(chart,2))
	var sc := Tempo.new(120,0,chart.bpm_changes,Store.scroll_changes(chart,3))
	check(mx.scroll_rates == PackedFloat64Array([1.0,0.25,0.75,1.5]),"Combine BPM and scroll changes at the same tick")
	check(sc.scroll_rates == PackedFloat64Array([1.0,1.5]),"Other difficulties retain their original speed")
	for tick in [48,96,144,192,240,288]:
		var time := mx.seconds(tick)
		check(time == sc.seconds(tick),"Scroll changes preserve note and hold timing")
		check(absf(mx.time_at_scroll(mx.scroll_at(time))-time)<0.000001,"Variable speed spawn time round trip")
	check(is_equal_approx(mx.scroll_at(2.0),1.25),"Continuous distance through slow section")
	chart.scroll_changes[2][0].rate = 0
	check(not Store.valid(chart),"Reject non-invertible scroll speeds")

func _run():
	check_health()
	check_difficulty_scroll()
	var records := ConfigFile.new()
	for n in 13:
		var result := RunStats.mark([1,1,1,0,0],88.0)
		RunStats.record(records,"A",result,82.0+n,n)
	check(records.get_value("recent","A").size()==10 and records.get_value("plays","A")==13,"Ranked history cap")
	check(records.get_value("combo","A")==12 and records.get_value("marks","A")==3,"Best combo and FC")
	var map := Tempo.new(144,1.5,[{"tick":6144,"bpm":120},{"tick":7680,"bpm":156}])
	for tick in [-80,0,120,6143,6144,6237,7679,7680,12288]:
		check(absf(map.tick_at(map.seconds(tick))-tick)<0.00001,"Tempo round trip %s" % tick)
	check(not Tempo.valid([{"tick":30,"bpm":144},{"tick":10,"bpm":90}]),"Reject unordered BPM")
	for boundary in map.times:
		for delta in [-0.1,0.0,0.1]:
			var t: float = boundary+delta
			check(absf(map.time_at_scroll(map.scroll_at(t))-t)<0.000001,"Scroll distance round trip")
	var offset_only := Tempo.new(230,0.3,[{"tick":4440,"bpm":230,"offset_ms":-20}])
	var change := offset_only.seconds(4440)
	check(absf(offset_only.scroll_at(change)-offset_only.scroll_at(change-0.03)-0.03)<0.000001,"Offset adjustment does not change speed")
	check(Rules.prefer_earlier(0.04,0.02757),"Protect first PERFECT")
	check(not Rules.prefer_earlier(0.06757,0.0),"Recover missed jack")
	check(not Rules.release_ok({"time":1.0,"end":1.08333,"offset":0.065},1.066),"Reject one-ms hold")
	check(Rules.release_ok({"time":1.0,"end":1.08333,"offset":0.0},1.070),"Allow tail tolerance")
	var long_hold := {"time":1.0,"end":2.0,"offset":0.0}
	check(Rules.release_ok(long_hold,1.860),"Allow release 140 ms early")
	check(not Rules.release_ok(long_hold,1.859),"Reject release 141 ms early")
	var short_hold := {"time":1.0,"end":1.2,"offset":0.0}
	check(Rules.release_ok(short_hold,1.100),"Allow release halfway through a short hold")
	check(not Rules.release_ok(short_hold,1.099),"Reject release before halfway")
	short_hold.offset = 0.050
	check(not Rules.release_ok(short_hold,1.100),"Late press still requires minimum hold time")
	check(Rules.release_ok(short_hold,1.105),"Accept 55 ms held after a late press")
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	game.settings.offset.value = 0
	game.settings.visual.value = 0
	game._apply_settings()
	check_gauge(game.health)
	check_fx_edges(game)
	game.prefs_dirty = false
	var idx := -1
	for i in game.catalog.size():
		if game.catalog[i].id=="record_afterglow": idx=i
	# Custom-only installations omit the bundled demo. Exercise the same
	# transport, tempo, practice, tap, FX and hold paths with an in-memory chart.
	if idx < 0:
		if game.catalog.is_empty():
			push_error("Gameplay test needs a song of at least 40 seconds.")
			quit(1)
			return
		idx = 0
		var fixture: Dictionary = game.catalog[idx].duplicate(true)
		fixture.chart = {"title":"Timing test", "bpm":144.0, "offset_ms":1500, "preview_ms":28167,
			"bpm_changes":[{"tick":6144,"bpm":120},{"tick":7680,"bpm":156}],
			"charts":["0--1--2-3","00--11--2233","[03][12]--[03]","[AB]--[03]--[12]"+"-".repeat(152)+"[32]"],
			"holds":[[],[],[],[[0,4,48],[0,5,48]]]}
		fixture.erase("revisions")
		game.all_songs[game.all_songs.find(game.catalog[idx])] = fixture
		game.catalog[idx] = fixture
	game.track = idx
	game.select_track()
	game._stop_analysis()
	game.prefs_dirty = false
	var entry = game.catalog[idx]
	check(Store.valid(entry.chart),"Demo chart valid")
	var copy: Dictionary = entry.chart.duplicate(true)
	copy.bpm_changes[0].bpm += 1
	check(Store.revision(copy,0)!=Store.revision(entry.chart,0),"Tempo changes invalidate record")
	check(absf(game.preview_start-28.167)<0.001,"Preview seek")
	game.auto = true
	var old_config: String = game.config.encode_to_text()
	for level in 4:
		game.level = level
		var expected_length: float = game._menu_duration(game.music.stream.get_length())
		game.start()
		check(is_equal_approx(game.end_clock,expected_length),"Menu duration matches playable chart")
		check(game.stats.hp == 100 and game.health.strip.get_shader_parameter("level") == 1.0, "Restart refills HP gauge")
		game.music.stop()
		game.lead_in = 0
		game.audio_done = true
		game.clock = 0
		for frame in 3800:
			game._process(1.0/30)
			game.effects._process(1.0/30)
			if game.state == game.RESULT: break
		print("Demo ",level," ",game.counts," score ",game.score()," pooled bars ",game.note_area.get_child_count())
		check(game.state==game.RESULT and game.score()==1000000 and game.counts[0]==Store.count(entry.chart,level),"All demo notes resolved")
		check(game.stats.hp == 100 and game.get_node("PauseMenu/Card/Header").text.begins_with("CLEAR"),"Perfect run clears")
		check(game.note_area.get_child_count()<90,"Reusing note nodes")
		for bar in game.note_area.get_children():
			check(is_equal_approx(bar.size.y,29.0),"Regular and FX notes share the same height")
		check(game.config.encode_to_text()==old_config,"Auto never changes records")
		game._inspect()
		check(game.get_node("PauseMenu/Card/Detail").visible,"Result detail")
		game.get_node("PauseMenu/Card/Detail").hide()
	game._practice_section(35)
	check(game.practice and not game.auto and game.run_first<=32 and game.run_last>=40,"Practice includes lead-in and exit")
	for boundary in [game.run_first,game.run_last]:
		var bars: float = game.song_tempo.tick_at(boundary)/Store.TICKS_PER_BAR
		check(is_equal_approx(bars,roundf(bars)),"Practice aligns to measures")
	game.lead_in = 0
	game.music.stop()
	game.audio_done = true
	for frame in 110: game._process(0.1)
	check(game.state==game.RESULT and game.config.encode_to_text()==old_config,"No practice record")
	var expected := "FAILED" if game.stats.hp == 0 else "CLEAR"
	check(game.stats.hp < 100 and game.get_node("PauseMenu/Card/Header").text == expected,"Practice reports remaining HP")
	game.practice = false
	check_mouse_fx(game)
	check_practice_holds(game)
	check_tempo_scroll(game)
	game.data = {"title":"Trial","bpm":222,"offset_ms":1000,"divisions":[8,8,8,16],"charts":["","","","[03]0"]}
	game.level = 3
	game.start()
	game.lead_in = 1
	game.clock = 1.04
	for note in game.notes:
		game.spawn(note)
		game.cursor += 1
	game.set_lane(0,true)
	game.clock = 1.018
	game.set_lane(3,true)
	check(game.counts==[1,1,0,0,0],"Fast jack first note protected")
	check(game.board.get_node("Feedback/Judge").text=="PERFECT","Worst chord grade displayed")
	game.offset_ms = 100
	game.data = {"title":"End","bpm":120,"offset_ms":floori((game.music.stream.get_length()-0.05)*1000),"charts":["","","","0"]}
	game.start()
	game.clock = game.music.stream.get_length()
	game.lead_in = 0
	game.music.stop()
	game.audio_done = true
	game._process(0.05)
	check(game.state==game.PLAY,"Post-audio clock active")
	game.set_lane(0,true)
	check(game.counts[0]==1,"Late offset remains playable after audio")
	game.auto = true
	game._process(0.4)
	game.auto = false
	game.offset_ms = 0
	game.menu()
	game._stop_analysis()
	game.prefs_dirty = false
	game.open_editor()
	var editor = game.get_node("ChartEditor")
	editor._stop_analysis()
	editor._open_studio()
	check(editor.sheet.get_node("Changes").item_count==2,"Tempo panel")
	editor.sheet.get_node("BPM").text = "150"
	editor.sheet.get_node("Tick").text = "192"
	editor._add_tempo()
	editor._apply_studio()
	check(editor.metadata.bpm_changes.size()==3,"Add tempo change")
	editor.undo()
	check(editor.metadata.bpm_changes.size()==2,"Undo tempo change")
	editor.set_level(0)
	editor.seek(editor.tempo.seconds(24))
	editor._record(true)
	editor.player.stop()
	editor._live(3,true)
	editor.play_time = editor.tempo.seconds(96)
	editor._live(3,false)
	editor._record(false)
	check(editor.endings[0].get(Vector2i(24,3),0)==96,"Recorded hold")
	editor.undo()
	check(not editor.endings[0].has(Vector2i(24,3)),"Undo entire recording")
	editor.timeline.free_mode = true
	editor.record_offset_ms = 0
	editor.seek(editor.tempo.seconds(53.25))
	editor._record(true)
	editor.player.stop()
	editor._live(2,true)
	var preview = editor.timeline.get_node("Window/MovePreview")
	check(preview.visible and preview.get_node("Bars").get_child_count()>0,"Key down previews before commit")
	editor._live(2,false)
	check(not editor.patterns[0].has(53),"Live preview does not edit the original chart")
	editor._record(false)
	var recorded := Vector2i(53,2)
	var us: int = editor.shifts[0].get(recorded,0)
	check(not preview.visible and us>0 and absf(editor.tempo.seconds(53)+us/1e6-editor.play_time)<0.000001,"Free recording retains sub-tick timing")
	editor.undo()
	check(not editor.shifts[0].has(recorded) and not editor.patterns[0].has(53),"Free take undoes atomically")
	editor.redo()
	check(editor.shifts[0].get(recorded,0)==us,"Redo restores free recording timing")
	editor.undo()
	editor.dirty = false
	editor._close()
	game._stop_analysis()
	game.prefs_dirty = false
	game.music.stop()
	game.music.stream = null
	game.preview.stream = null
	game.queue_free()
	await create_timer(0.5).timeout
	print("Gameplay test failures: ",failures)
	quit(int(failures>0))

