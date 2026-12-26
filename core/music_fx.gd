extends RefCounted

enum Mode { OFF, TAP_SWEEP, FILTERS }
const BUS := &"MusicFX"
# Tap + Sweep borrows the L/R mode's low-pass slot, leaving holds independent.
const TAP := 0
const SWEEP := 2
const TAP_ATTACK := 0.006
const TAP_RELEASE_AT := 0.025
const TAP_SECONDS := 0.090
const ATTACK := 0.025
const RELEASE := 0.10
const OPEN := [20000.0, 20.0, 20000.0]
const FILTERED := [1350.0, 420.0]

# Frequencies in Hz. Keep the same profile order for existing charts.
const PROFILES := [
	{"tap":2050.0,"low":640.0,"high":3200.0,"attack":0.075,"resonance":1.55},
	{"tap":1780.0,"low":510.0,"high":2800.0,"attack":0.060,"resonance":1.38},
	{"tap":2450.0,"low":670.0,"high":3900.0,"attack":0.047,"resonance":1.64},
	{"tap":1910.0,"low":565.0,"high":3550.0,"attack":0.052,"resonance":1.48},
	{"tap":2240.0,"low":610.0,"high":2950.0,"attack":0.068,"resonance":1.70},
	{"tap":1650.0,"low":475.0,"high":3300.0,"attack":0.072,"resonance":1.43},
]

# A small sample from the audio stays the same when an import is saved
# under a new name. Exported resources may only expose their song folder.
static func song_seed(path: String) -> int:
	var file := FileAccess.open(path,FileAccess.READ) if FileAccess.file_exists(path) else null
	if not file: return path.get_base_dir().get_file().hash()
	file.seek(file.get_length() / 2)
	return hash(file.get_buffer(2048)) ^ file.get_length()

# Plan the full chart before filtering for a practice range or mirroring.
# A chord shares a profile. Misses and seeks cannot change later choices.
static func variants(seed_value: int, pattern: Dictionary, tails: Dictionary) -> Dictionary:
	var ticks := []
	for tick in pattern:
		if 4 in pattern[tick] or 5 in pattern[tick]: ticks.append(tick)
	ticks.sort()
	var result := {}
	var last_tap := -1
	var last_hold := -1
	for tick in ticks:
		var tap := false
		var hold := false
		for lane in pattern[tick]:
			if lane < 4: continue
			if tails.has(Vector2i(tick,lane)): hold = true
			else: tap = true
		var choice := posmod(hash(Vector2i(seed_value,tick)),PROFILES.size())
		while (tap and choice == last_tap) or (hold and choice == last_hold):
			choice = (choice + 1) % PROFILES.size()
		if tap: last_tap = choice
		if hold: last_hold = choice
		result[tick] = choice
	return result

var _bus := -1
var _sweeps := {}
var _tap_sweep := false
var _held := {}

func start(player: AudioStreamPlayer, mode: Mode) -> void:
	stop()
	_tap_sweep = mode == Mode.TAP_SWEEP
	if mode != Mode.OFF:
		_bus = AudioServer.get_bus_index(BUS)
		if _bus >= 0 and AudioServer.get_bus_effect_count(_bus) < OPEN.size():
			_bus = -1
	# The editor already routes its pitch-corrected output through MusicFX.
	if player: player.bus = BUS if _bus >= 0 else &"Master"

func stop() -> void:
	_held.clear()
	for side in _sweeps:
		AudioServer.set_bus_effect_enabled(_bus, side, false)
	_sweeps.clear()
	_bus = -1

func hit(lane: int, hold: bool, now: float, bpm: float, end := INF, variant := 0) -> void:
	if _bus < 0 or lane not in [4,5]: return
	var side := lane - 4
	if _tap_sweep:
		side = SWEEP if hold else TAP
		if hold: _held[lane] = end
	var filter := AudioServer.get_bus_effect(_bus, side) as AudioEffectFilter
	if not filter: return
	# Keep L/R Filters beat-based. Retrigger from the current cutoff on fast runs.
	var duration := TAP_SECONDS if _tap_sweep else clampf(30.0 / bpm, 0.13, 0.35)
	var release_at := TAP_RELEASE_AT if _tap_sweep else duration * 0.25
	var initial := filter.cutoff_hz if _sweeps.has(side) else float(OPEN[side])
	_sweeps[side] = {"filter":filter, "start":now, "initial":initial,
		"release":INF if hold else now + release_at, "fade":RELEASE if hold else duration - release_at,
		"profile":PROFILES[variant]}
	if side == SWEEP: filter.resonance = PROFILES[variant].resonance
	filter.cutoff_hz = initial
	AudioServer.set_bus_effect_enabled(_bus, side, true)

func release(lane: int, now: float) -> void:
	var side := lane - 4
	if _tap_sweep:
		if not _held.erase(lane) or not _held.is_empty(): return
		side = SWEEP
	if _sweeps.has(side) and is_inf(_sweeps[side].release):
		_sweeps[side].release = now
		if side == SWEEP: _sweeps[side].initial = _sweeps[side].filter.cutoff_hz

func advance(now: float) -> void:
	if _sweeps.is_empty(): return
	for side in _sweeps.keys():
		var sweep: Dictionary = _sweeps[side]
		var fade := clampf((now - sweep.release) / sweep.fade, 0.0, 1.0)
		if fade >= 1.0:
			AudioServer.set_bus_effect_enabled(_bus, side, false)
			_sweeps.erase(side)
			continue
		# Sweep in octaves. Freeze the cutoff at key-up for a smooth release.
		var cutoff := log(sweep.initial)
		if side == SWEEP and not _held.is_empty():
			var last := maxf(_held.get(4, -INF), _held.get(5, -INF))
			var length := maxf(0.1, last - sweep.start)
			var elapsed: float = now - sweep.start
			var profile: Dictionary = sweep.profile
			var attack := minf(profile.attack, length * 0.3)
			cutoff = lerpf(cutoff, log(profile.low), smoothstep(0.0,attack,elapsed))
			cutoff = lerpf(cutoff, log(profile.high), smoothstep(attack,length,elapsed))
		elif _tap_sweep and side == TAP:
			cutoff = lerpf(cutoff, log(sweep.profile.tap), smoothstep(0.0,TAP_ATTACK,now - sweep.start))
			fade = smoothstep(0.0,1.0,fade)
		elif side != SWEEP:
			var attack := clampf((minf(now, sweep.release) - sweep.start) / ATTACK, 0.0, 1.0)
			cutoff = lerpf(cutoff, log(FILTERED[side]), attack)
		sweep.filter.cutoff_hz = exp(lerpf(cutoff, log(OPEN[side]), fade))
