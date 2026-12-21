extends SceneTree

const Store = preload("res://song_store.gd")
const Rules = preload("res://core/judgement.gd")
const Tempo = preload("res://core/tempo_map.gd")
var failures := 0

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func _initialize():
	_run.call_deferred()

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

func _run():
	var records := ConfigFile.new()
	for n in 13:
		var result := preload("res://core/run_stats.gd").mark([1,1,1,0,0],88.0)
		preload("res://core/run_stats.gd").record(records,"A",result,82.0+n,n)
	check(records.get_value("recent","A").size()==10 and records.get_value("plays","A")==13,"Ranked history cap")
	check(records.get_value("combo","A")==12 and records.get_value("marks","A")==3,"Best combo and FC")
	var map := Tempo.new(144,1.5,[{"tick":6144,"bpm":120},{"tick":7680,"bpm":156}])
	for tick in [-80,0,120,6143,6144,6237,7679,7680,12288]:
		check(absf(map.tick_at(map.seconds(tick))-tick)<0.00001,"Tempo round trip %s" % tick)
	check(not Tempo.valid([{"tick":30,"bpm":144},{"tick":10,"bpm":90}]),"Reject unordered BPM")
	check(Rules.prefer_earlier(0.04,0.02757),"Protect first PERFECT")
	check(not Rules.prefer_earlier(0.06757,0.0),"Recover missed jack")
	check(not Rules.release_ok({"time":1.0,"end":1.08333,"offset":0.065},1.066),"Reject one-ms hold")
	check(Rules.release_ok({"time":1.0,"end":1.08333,"offset":0.0},1.070),"Allow tail tolerance")
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	game.settings.offset.value = 0
	game.settings.visual.value = 0
	game._apply_settings()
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
		game.start()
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
		check(game.note_area.get_child_count()<90,"Reusing note nodes")
		for bar in game.note_area.get_children():
			check(bar.size.y==29.0,"Regular and FX notes share the same height")
		check(game.config.encode_to_text()==old_config,"Auto never changes records")
		game._inspect()
		check(game.get_node("PauseMenu/Card/Detail").visible,"Result detail")
		game.get_node("PauseMenu/Card/Detail").hide()
	game._practice_section(35)
	check(game.practice and not game.auto and game.run_first==32 and game.run_last==40,"Practice section")
	game.lead_in = 0
	game.music.stop()
	game.audio_done = true
	for frame in 110: game._process(0.1)
	check(game.state==game.RESULT and game.config.encode_to_text()==old_config,"No practice record")
	game.practice = false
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

