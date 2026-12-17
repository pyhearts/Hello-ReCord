extends ColorRect

signal applied
const DEFAULT = [KEY_S,KEY_D,KEY_L,KEY_SEMICOLON,KEY_SPACE,KEY_ALT]
var keys := DEFAULT.duplicate()
var waiting := -1
@onready var volume: HSlider = $Card/Volume
@onready var offset: HSlider = $Card/Offset
@onready var speed: HSlider = $Card/Speed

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

func persist(config: ConfigFile):
	for control in sliders:
		config.set_value("display",str(control.name),control.value)
	for key in ["Early","Late"]: config.set_value("display",key,$Display.get_node(key).color)
	config.set_value("display","layout",layout_mode_index())
	config.set_value("display","skin",skin.selected)
	config.set_value("display","numbers",$Display/OffsetText.button_pressed)

@onready var navigation := [volume,offset,speed,$Card/Key0,$Card/Key1,$Card/Key2,$Card/Key3,
	$Card/Key4,$Card/Key5,$Card/Reset,visual,indicator,indicator_y,judge_y,cover,lift,dim,fx,
	$Display/Layout,skin,$Display/Early,$Display/Late,$Display/History,$Display/OffsetText,$Card/Done]

func begin_navigation():
	volume.grab_focus()

func setup(config: ConfigFile):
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
	for control in sliders:
		var unit := "" if control == $Display/History else " ms" if control == visual else "%" if control in [indicator,fx,dim] else " px"
		$Display.get_node(str(control.name)+"Value").text = str(int(control.value))+unit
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
		if focus is HSlider and event.keycode in [KEY_LEFT,KEY_RIGHT]:
			focus.value += focus.step*(10 if event.shift_pressed else 1)*(1 if event.keycode==KEY_RIGHT else -1)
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
