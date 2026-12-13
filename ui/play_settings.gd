extends ColorRect

signal applied
const DEFAULT = [KEY_S,KEY_D,KEY_L,KEY_SEMICOLON,KEY_SPACE,KEY_ALT]
var keys := DEFAULT.duplicate()
var waiting := -1
@onready var volume: HSlider = $Card/Volume
@onready var offset: HSlider = $Card/Offset
@onready var speed: HSlider = $Card/Speed

func setup(config: ConfigFile):
	var saved = config.get_value("play","keys",DEFAULT)
	if saved is Array and saved.size() == 6: keys = saved.duplicate()
	offset.value = config.get_value("play","offset",0)
	volume.value = config.get_value("play","volume",100)
	speed.value = roundi(config.get_value("play","speed",2.5)*10)
	for slider in [speed,offset,volume]:
		slider.value_changed.connect(func(_value): _update())
	for i in 6:
		$Card.get_node("Key"+str(i)).pressed.connect(_listen.bind(i))
	$Card/Reset.pressed.connect(func():
		keys = DEFAULT.duplicate()
		_listen(-1))
	$Card/Done.pressed.connect(close)
	_update()

func _update():
	$Card/VolumeValue.text = "%d%%" % int(volume.value)
	$Card/OffsetValue.text = "%+d ms" % int(offset.value)
	$Card/SpeedValue.text = "%.1f×" % (speed.value / 10.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001,volume.value / 100.0)))
	AudioServer.set_bus_mute(0,volume.value == 0)
	for i in 6:
		var button: Button = $Card.get_node("Key"+str(i))
		button.text = "..." if waiting == i else label(i)
		button.tooltip_text = label(i)

func label(i: int) -> String:
	var code: int = keys[i]
	if code >= 33 and code <= 126: return String.chr(code).to_upper()
	return OS.get_keycode_string(code).to_upper()

func _listen(i: int):
	waiting = i
	$Card/Message.text = "Press a key or Esc to cancel." if i >= 0 else "Select a lane, then press a key."
	_update()

func handle(event: InputEventKey):
	if event.echo or not event.pressed: return
	if event.keycode == KEY_ESCAPE:
		if waiting == -1: close()
		else: _listen(-1)
		return
	if waiting < 0: return
	var key := event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key in [KEY_CTRL,KEY_META,KEY_TAB,KEY_NONE] or (key == KEY_ALT and waiting != 5):
		$Card/Message.text = "Choose another key. Alt is reserved for FX R."
		return
	if key in keys and keys[waiting] != key:
		$Card/Message.text = "Already assigned. Choose a different key."
		return
	keys[waiting] = key
	_listen(-1)

func close():
	_listen(-1)
	hide()
	applied.emit()
