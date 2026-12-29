extends ColorRect

signal applied
const KeyNames = preload("res://ui/key_names.gd")
const DEFAULT = [KEY_S,KEY_D,KEY_L,KEY_SEMICOLON,KEY_SPACE,KEY_ALT]
var keys := DEFAULT.duplicate()
var waiting := -1
var output_profile := ""
@onready var output: HSlider = $Card/Output
@onready var volume: HSlider = $Card/Volume
@onready var offset: HSlider = $Card/Offset
@onready var speed: HSlider = $Card/Speed
const MusicFX = preload("res://core/music_fx.gd")
@onready var fx_audio: OptionButton = $Card/FXAudio
@onready var fx_visual: OptionButton = $Card/FXVisual
@onready var mouse_fx: CheckButton = $Card/MouseFX

@onready var visual = $Display/Visual
@onready var indicator = $Display/Indicator
@onready var indicator_y = $Display/IndicatorY
@onready var judge_y = $Display/JudgeY
@onready var cover = $Display/Cover
@onready var lift = $Display/Lift
@onready var dim = $Display/Dim
@onready var fx = $Display/Fx
@onready var skin = $Display/Skin
@onready var sliders := [visual,indicator,indicator_y,judge_y,cover,lift,dim,fx,$Display/History]

func layout_mode_index() -> int:
	return $Display/Layout.selected

func refresh_output(config: ConfigFile):
	var profile := preload("res://core/input_time.gd").device_key()
	if profile == output_profile: return
	output_profile = profile
	var local := ConfigFile.new()
	if FileAccess.file_exists("res://timing.local.cfg"): local.load("res://timing.local.cfg")
	var measured: float = local.get_value("audio_sync",profile,0.0)
	output.value = config.get_value("audio_sync",profile,measured)
	output.tooltip_text = "Extra output delay for %s at %d Hz. Positive values delay notes and judgement." % [AudioServer.output_device,AudioServer.get_mix_rate()]

func persist(config: ConfigFile):
	config.set_value("play","mouse_fx",mouse_fx.button_pressed)
	config.set_value("play","fx_audio_mode",fx_audio.selected)
	config.set_value("display","fx_wave",fx_visual.selected == 1)
	config.set_value("audio_sync",output_profile,output.value)
	for control in sliders:
		config.set_value("display",str(control.name),control.value)
	for key in ["Early","Late"]: config.set_value("display",key,$Display.get_node(key).color)
	config.set_value("display","layout",layout_mode_index())
	config.set_value("display","skin",skin.selected)
	config.set_value("display","numbers",$Display/OffsetText.button_pressed)

@onready var navigation := [volume,offset,speed,output,$Card/Key0,$Card/Key1,$Card/Key2,$Card/Key3,
	$Card/Key4,$Card/Key5,$Card/Reset,fx_audio,fx_visual,mouse_fx,visual,indicator,indicator_y,judge_y,cover,lift,dim,fx,
	$Display/Layout,skin,$Display/Early,$Display/Late,$Display/History,$Display/OffsetText,$Card/Done]

func begin_navigation():
	volume.grab_focus()

func setup(config: ConfigFile):
	mouse_fx.button_pressed = config.get_value("play","mouse_fx",false)
	for item in ["Off","Tap + Sweep","L/R Filters"]: fx_audio.add_item(item)
	var previous := MusicFX.Mode.FILTERS if config.get_value("play","fx_audio",false) else MusicFX.Mode.OFF
	fx_audio.select(clampi(config.get_value("play","fx_audio_mode",previous),0,fx_audio.item_count-1))
	for item in ["Classic","Wave"]: fx_visual.add_item(item)
	fx_visual.select(int(config.get_value("display","fx_wave",false)))
	for control in navigation: control.focus_mode=Control.FOCUS_ALL
	for key in ["Early","Late"]:
		var picker: ColorPickerButton = $Display.get_node(key)
		picker.color = config.get_value("display",key,picker.color)
	for item in ["Standard","Mirror","Random"]: $Display/Layout.add_item(item)
	for item in ["ReCord","Glacier","Neon"]: skin.add_item(item)
	$Display/Layout.select(clampi(config.get_value("display","layout",0),0,2))
	skin.select(clampi(config.get_value("display","skin",0),0,2))
	$Display/OffsetText.button_pressed = config.get_value("display","numbers",true)
	for control in sliders:
		var default_value = config.get_value("play","offset",0) if control == visual else control.value
		control.value = config.get_value("display",str(control.name),default_value)
		control.value_changed.connect(func(_v): _update())
	var saved = config.get_value("play","keys",DEFAULT)
	if saved is Array and saved.size() == 6: keys = saved.duplicate()
	offset.value = config.get_value("play","offset",0)
	volume.value = config.get_value("play","volume",100)
	speed.value = roundi(config.get_value("play","speed",2.5)*10)
	refresh_output(config)
	for slider in [speed,offset,volume,output]:
		slider.value_changed.connect(func(_value): _update())
	for i in 6:
		$Card.get_node("Key"+str(i)).pressed.connect(_listen.bind(i))
	$Card/Reset.pressed.connect(func():
		keys = DEFAULT.duplicate()
		_listen(-1))
	$Card/Done.pressed.connect(close)
	indicator_y.tooltip_text = "The timing indicator snaps above or below the combo and judgement."
	_update()

# Leave room for the 41 px indicator and the 140 px animated feedback panel.
func _indicator_position(requested: float, direction := 0) -> float:
	var above: float = judge_y.value - 41.0 - 6.0
	var below: float = judge_y.value + 140.0 + 2.0
	if indicator.value == 0 or requested <= above or requested >= below: return requested
	if above < indicator_y.min_value: return below
	if below > indicator_y.max_value: return above
	# Arrow keys must be able to cross the excluded range in either direction.
	if direction != 0: return below if direction > 0 else above
	return above if requested - above < below - requested else below

func _update():
	indicator_y.set_value_no_signal(_indicator_position(indicator_y.value))
	for control in sliders:
		var unit := "" if control == $Display/History else " ms" if control == visual else "%" if control in [indicator,fx,dim] else " px"
		$Display.get_node(str(control.name)+"Value").text = ("%.1f" % control.value if control == visual else str(int(control.value))) + unit
	$Card/VolumeValue.text = "%d%%" % int(volume.value)
	$Card/OffsetValue.text = "%+.1f ms" % offset.value
	$Card/OutputValue.text = "%+.1f ms" % output.value
	$Card/SpeedValue.text = "%.1f×" % (speed.value / 10.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001,volume.value / 100.0)))
	AudioServer.set_bus_mute(0,volume.value == 0)
	for i in 6:
		var button: Button = $Card.get_node("Key"+str(i))
		button.text = "..." if waiting == i else label(i)
		button.tooltip_text = KeyNames.full(keys[i]).to_upper()
		KeyNames.fit(button, button.text, 15, 8)

func label(i: int) -> String:
	return KeyNames.compact(keys[i]).to_upper()

func _listen(i: int):
	waiting = i
	$Card/Message.text = "Press a key or Esc to cancel." if i >= 0 else "Select a lane, then press a key."
	_update()

func handle(event: InputEventKey) -> bool:
	if not event.pressed: return waiting>=0
	if event.keycode == KEY_ESCAPE:
		if not event.echo:
			if waiting == -1: close()
			else: _listen(-1)
		return true
	if waiting<0:
		var focus := get_viewport().gui_get_focus_owner()
		var index := navigation.find(focus)
		if event.keycode in [KEY_TAB,KEY_UP,KEY_DOWN]:
			var backwards := event.keycode==KEY_UP or (event.keycode==KEY_TAB and event.shift_pressed)
			if index<0: index=0 if backwards else -1
			navigation[posmod(index+(-1 if backwards else 1),navigation.size())].grab_focus()
			return true
		if focus in [fx_audio,fx_visual] and event.keycode in [KEY_LEFT,KEY_RIGHT]:
			focus.select(posmod(focus.selected + (1 if event.keycode == KEY_RIGHT else -1),focus.item_count))
			return true
		if focus is HSlider and event.keycode in [KEY_LEFT,KEY_RIGHT]:
			var step: float = focus.step
			if focus in [offset,visual,output] and not event.ctrl_pressed: step = 1.0
			var direction := 1 if event.keycode == KEY_RIGHT else -1
			var target: float = focus.value + step * (10 if event.shift_pressed else 1) * direction
			focus.value = _indicator_position(target, direction) if focus == indicator_y else target
			return true
		return false
	if event.echo: return true
	var key := event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key in [KEY_CTRL,KEY_META,KEY_TAB,KEY_NONE] or (key == KEY_ALT and waiting != 5):
		$Card/Message.text = "Choose another key. Alt is reserved for FX R."
		return true
	if key in keys and keys[waiting] != key:
		$Card/Message.text = "Already assigned. Choose a different key."
		return true
	keys[waiting] = key
	_listen(-1)
	return true

func close():
	_listen(-1)
	hide()
	applied.emit()
