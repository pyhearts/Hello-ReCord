extends RefCounted

# Estimate the intercept of audio time = monotonic time * rate + intercept.
# Average intercepts, never positions (which would add half a second of lag).
const WINDOW_US := 1000000
var latency_us := 0
var rate := 1.0
var _origin_us := 0
var _anchor_us := 0
var _ticks := PackedInt64Array()
var _errors := PackedInt64Array()
var _head := 0
var _sum := 0
var _count := 0
var _previous_us := 0
var _previous_pos := -INF

func _init():
	reset(Time.get_ticks_usec(), 0.0, 0)

func reset(now_us: int, position: float, delay_us: int, playback_rate := 1.0):
	_origin_us = now_us
	latency_us = delay_us
	rate = playback_rate
	_anchor_us = roundi(position * 1e6 - delay_us * rate)
	_previous_us = now_us
	_previous_pos = -INF
	_ticks.resize(2048)
	_errors.resize(2048)
	_head = 0
	_count = 0
	_sum = 0

func begin(position: float, correction_ms: float, playback_rate := 1.0):
	var delay_us := roundi(AudioServer.get_output_latency() * 1e6 + correction_ms * 1000)
	reset(Time.get_ticks_usec(), position, delay_us, playback_rate)

func at_us(tick: int) -> int:
	return _anchor_us + roundi((tick - _origin_us) * rate)

func at(tick: int) -> float:
	return at_us(tick) / 1e6

func _drop():
	_sum -= _errors[_head]
	_head = (_head + 1) % _ticks.size()
	_count -= 1

func observe(now_us: int, position: float, since_mix: float):
	# A player may still report the pre-seek position before its first mix.
	if position == _previous_pos and now_us - _previous_us > 50000: return
	if position != _previous_pos:
		_previous_pos = position
		_previous_us = now_us
	var sample := roundi(position * 1e6 + (since_mix * 1e6 - latency_us - (now_us - _origin_us)) * rate)
	if now_us - _origin_us < 20000: return
	if absi(sample - _anchor_us) > 50000 and now_us - _origin_us < 100000: return
	while _count and (_count == _ticks.size() or now_us - _ticks[_head] >= WINDOW_US):
		_drop()
	var index := (_head + _count) % _ticks.size()
	_ticks[index] = now_us
	_errors[index] = sample
	_sum += sample
	_count += 1
	_anchor_us = roundi(float(_sum) / _count)

func update(player: AudioStreamPlayer) -> float:
	var position := player.get_playback_position()
	var since_mix := AudioServer.get_time_since_last_mix()
	var now := Time.get_ticks_usec()
	# Ignore the rare torn read across a mix boundary.
	if player.get_playback_position() == position:
		observe(now, position, since_mix)
	return at(now)
