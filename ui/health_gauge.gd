extends Control

const RunStats = preload("res://core/run_stats.gd")
const HIGH_HP := 70.0
const LIME := Color("d0fa72")
const DAMAGE_TIME := 0.24
const FILL_RATE := 24.0

@onready var strip: ShaderMaterial = $Strip.material
var hp := float(RunStats.MAX_HP)
var _fill := float(RunStats.MAX_HP)
var _trail := 0.0
var _remaining := 0.0

func _ready() -> void:
	var target := HIGH_HP / RunStats.MAX_HP
	$Threshold.position.y = $Strip.position.y + $Strip.size.y * (1.0 - target)
	strip.set_shader_parameter("target", target)
	reset()

func reset() -> void:
	_remaining = 0.0
	_trail = 0.0
	hp = RunStats.MAX_HP
	_fill = hp
	strip.set_shader_parameter("surface", 1.0)
	strip.set_shader_parameter("trail", 0.0)
	_refresh()

func display(value: float) -> void:
	if value == hp: return
	if value < hp:
		_fill = minf(_fill, value)
		strip.set_shader_parameter("surface", _fill / RunStats.MAX_HP)
		_trail = maxf(hp, _trail)
		_remaining = DAMAGE_TIME
		strip.set_shader_parameter("trail", _trail / RunStats.MAX_HP)
	hp = value
	_refresh()

func _refresh() -> void:
	var high := hp > HIGH_HP
	strip.set_shader_parameter("level", hp / RunStats.MAX_HP)
	$Threshold/Check.visible = high
	$Threshold/Arrow.visible = not high
	$Threshold/Badge.color = LIME if high else Color("46594f")
	$Heart.color = LIME if high else Color("ff9476")

# Driven by the play clock so pausing and counting down freeze the gauge.
func advance(delta: float) -> void:
	if _remaining > 0.0:
		_remaining = maxf(0.0, _remaining - delta)
		_trail = lerpf(hp, _trail, _remaining / (_remaining + delta)) if _remaining > 0 else hp
		strip.set_shader_parameter("trail", _trail / RunStats.MAX_HP)
	if _fill == hp: return

	# Follow successive gains without restarting a tween on each note.
	_fill = lerpf(_fill, hp, 1.0 - exp(-FILL_RATE * delta))
	if hp - _fill < 0.001: _fill = hp
	strip.set_shader_parameter("surface", _fill / RunStats.MAX_HP)
