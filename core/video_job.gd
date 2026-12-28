extends RefCounted

# Keep decoding outside the render thread. The worker receives local paths
# and timing data only, and never has to open or modify the chart file.
var pid := -1
var base := ""
var next_poll := 0
var deadline := 0

func start(audio: String, video: String, tempo, length: float) -> String:
	var helper := ProjectSettings.globalize_path("res://core/video_import.py")
	if not OS.has_feature("editor"):
		helper = OS.get_executable_path().get_base_dir().path_join("core/video_import.py")
	if not FileAccess.file_exists(helper): return "Missing core/video_import.py."
	if video.get_extension().to_lower() not in ["mp4","mkv"]:
		return "Choose a local MP4 or MKV file."
	var request := {"audio":ProjectSettings.globalize_path(audio),"video":video,
		"ticks":Array(tempo.ticks),"times":Array(tempo.times),"steps":Array(tempo.steps),"length":length}
	base = ProjectSettings.globalize_path("user://video_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()])
	var file := FileAccess.open(base+".req",FileAccess.WRITE)
	if not file: return "Cannot create video analysis request."
	file.store_string(JSON.stringify(request))
	file.close()
	var python := "python" if OS.get_name()=="Windows" else "python3"
	pid = OS.create_process(python,["-I",helper,base+".req"])
	if pid < 0: return "Python 3.9+ is required. Check your PATH."
	deadline = Time.get_ticks_msec()+600000
	return ""

func poll() -> Dictionary:
	var now := Time.get_ticks_msec()
	if now < next_poll: return {}
	next_poll = now+150
	if now > deadline: return {"error":"Video analysis timed out."}
	if OS.is_process_running(pid):
		if FileAccess.file_exists(base+".progress"):
			var text := FileAccess.get_file_as_string(base+".progress")
			if text.is_valid_int(): return {"progress":int(text)}
		return {}
	if FileAccess.file_exists(base+".json"):
		var result = JSON.parse_string(FileAccess.get_file_as_string(base+".json"))
		if result is Dictionary: return result
	return {"error":"Video analysis stopped. Check Python 3.9+ and FFmpeg."}

func stop():
	if pid >= 0 and OS.is_process_running(pid): OS.kill(pid)
	pid = -1
	if base.is_empty(): return
	for suffix in [".req",".json",".progress"]:
		if FileAccess.file_exists(base+suffix): DirAccess.remove_absolute(base+suffix)
	base = ""

