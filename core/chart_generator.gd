extends RefCounted

# Work on a private decoder. Retain only frame descriptors between previews.
const Tempo = preload("res://core/tempo_map.gd")
const N := 512
const HOP := N / 4
const BAR := 192
const BEAT := BAR / 4
var thread := Thread.new()
var cancel := Semaphore.new()
var progress := 0
var window := PackedFloat32Array()
var reverse := PackedInt32Array()
var roots := PackedVector2Array()
var spectrum := PackedVector2Array()
var previous := PackedFloat32Array()
var voices := PackedVector4Array()

func begin(stream: AudioStream) -> Error:
	var decoder := stream.instantiate_playback()
	if not decoder: return ERR_UNAVAILABLE
	return thread.start(_analyze.bind(decoder, stream.get_length(), int(AudioServer.get_mix_rate())))

func stop():
	if thread.is_started():
		cancel.post()
		thread.wait_to_finish()

func _prepare():
	window.resize(N)
	reverse.resize(N)
	roots.resize(N / 2)
	spectrum.resize(N)
	previous.resize(N / 2)
	for i in N:
		window[i] = 0.5 - 0.5 * cos(TAU * i / N)
		reverse[i] = (reverse[i >> 1] >> 1) | ((i & 1) * (N / 2))
		if i < N / 2: roots[i] = Vector2.from_angle(-TAU * i / N)

# Hann-windowed FFT. Each frame stores level, positive spectral change,
# estimated MIDI pitch and the share of power in the bass band.
func _frame(samples: PackedFloat32Array, start: int, hz: float) -> Vector4:
	for i in N:
		spectrum[reverse[i]] = Vector2(samples[start+i] * window[i],0)
	var half := 1
	while half < N:
		var step := N / (half * 2)
		for base in range(0,N,half*2):
			for j in half:
				var a := spectrum[base+j]
				var b := spectrum[base+j+half]
				var w := roots[j*step]
				var product := Vector2(w.x*b.x-w.y*b.y, w.y*b.x+w.x*b.y)
				spectrum[base+j] = a + product
				spectrum[base+j+half] = a - product
		half *= 2
	var power := 0.0
	var bass := 0.0
	var flux := 0.0
	var peak := 0
	var loudest := 0.0
	for k in range(2,N/2):
		var p := spectrum[k].length_squared()
		power += p
		var amplitude := sqrt(p)
		flux += maxf(0,amplitude - previous[k])
		previous[k] = amplitude
		if k*hz < 135: bass += p
		if k*hz >= 100 and k*hz <= 1800 and p > loudest:
			loudest = p
			peak = k
	var pitches := Vector4.ZERO
	if peak > 0 and loudest > power * 0.025:
		pitches.x = _pitch(peak,hz)
		# Track independent local peaks, ignoring weak harmonics of a louder tone.
		var gate := sqrt(maxf(loudest*0.09,power*0.025))
		var levels := Vector4(previous[peak],0,0,0)
		for k in range(ceili(100/hz),mini(N/2-1,floori(1800/hz)+1)):
			var level := previous[k]
			if level < gate or level <= levels.w or absi(k-peak)<2: continue
			if level < previous[k-1] or level <= previous[k+1]: continue
			var pitch := _pitch(k,hz)
			var interval := absi(int(pitch-pitches.x))
			if interval < 2 or (interval in [12,19,24,28,31] and level < levels.x*0.55): continue
			var slot := 3
			while slot > 1 and level > levels[slot-1]:
				levels[slot] = levels[slot-1]
				pitches[slot] = pitches[slot-1]
				slot -= 1
			levels[slot] = level
			pitches[slot] = pitch
	voices.append(pitches)
	return Vector4(sqrt(power),flux,pitches.x,bass/maxf(power,0.000001))

func _pitch(k: int, hz: float) -> float:
	var left := previous[k-1]
	var right := previous[k+1]
	var shift := 0.5 * (right-left) / maxf(0.000001,2*previous[k]-left-right)
	var frequency := hz * (k + clampf(shift,-0.5,0.5))
	return roundf(69.0 + 12.0 * log(frequency / 440.0) / log(2.0))

func _analyze(decoder: AudioStreamPlayback, length: float, rate: int) -> Dictionary:
	_prepare()
	var factor := maxi(1,roundi(rate / 6000.0))
	var period := float(HOP * factor) / rate
	var samples := PackedFloat32Array()
	samples.resize(N/2)
	var frames := PackedVector4Array()
	var maximum := 0.0
	var total := ceili(length * rate)
	var block := factor * HOP * 12
	decoder.start(0)
	for base in range(0,total,block):
		if cancel.try_wait():
			decoder.stop()
			return {}
		var count := mini(block, total-base)
		var audio := decoder.mix_audio(1.0,count)
		if audio.is_empty(): break
		# Box filter before decimation. Avoid cancellation of opposite stereo channels.
		var sum := Vector2.ZERO
		for i in audio.size():
			sum += audio[i]
			if (i+1) % factor == 0:
				var mono := sum.x + sum.y
				if absf(mono) < 0.25 * absf(sum.x): mono = sum.x
				samples.append(mono / (2.0*factor))
				sum = Vector2.ZERO
		if base+count >= total: samples.resize(samples.size()+N/2)
		var start := 0
		while start+N <= samples.size():
			var frame := _frame(samples,start,float(rate)/(factor*N))
			maximum = maxf(maximum,frame.x)
			frames.append(frame)
			start += HOP
		samples = samples.slice(start)
		progress = int(100.0*(base+count)/total)
	decoder.stop()
	return {"frames":frames, "voices":voices, "period":period, "peak":maximum, "length":length}

# Compare straight and triplet subdivisions in real time, including tempo changes.
# Favor a simpler rhythm when the placement difference is within one analysis hop.
const DIVISIONS := [4,8,12,16,24,32,48,64]
const COST_MS := [0.0,2.0,7.0,6.0,13.0,15.0,22.0,25.0]

static func _quantize(time: float, tempo: Tempo) -> int:
	var raw := tempo.tick_at(time)
	var best := 0
	var cost := INF
	for index in DIVISIONS.size():
		var step: int = BAR / DIVISIONS[index]
		var tick := roundi(raw / step) * step
		var error: float = 1000.0 * absf(tempo.seconds(tick)-time) + COST_MS[index]
		if error < cost:
			best = tick
			cost = error
	return best

static func _contains_pitch(chord: Vector4, pitch: float) -> bool:
	for k in 4:
		if absf(chord[k]-pitch)<=1: return true
	return false

# A quieter voice can enter while the dominant pitch remains unchanged.
# Require persistence in two frames to suppress transient spectral leakage.
static func _entries(voices: PackedVector4Array, i: int) -> Array:
	var result := []
	if i+1 >= voices.size(): return result
	var current := voices[i]
	for k in 4:
		var note := current[k]
		if note <= 0 or note in result: continue
		if not _contains_pitch(voices[i+1],note): continue
		if i>0 and _contains_pitch(voices[i-1],note): continue
		if i>1 and _contains_pitch(voices[i-2],note): continue
		result.append(note)
	return result

# The FFT can see a new tone in the leading edge of the window before
# the attack peaks. Attach it to that peak without merging distinct attacks.
static func _attack_frame(frames: PackedVector4Array, i: int) -> int:
	var peak := i
	for j in range(i+1,mini(i+3,frames.size())):
		if frames[j].y <= frames[peak].y: break
		peak = j
	if peak == i and i > 0 and frames[i-1].y > frames[i].y: peak -= 1
	return peak

static func _attacks(data: Dictionary, tempo: Tempo) -> Array:
	var frames: PackedVector4Array = data.frames
	var voices: PackedVector4Array = data.get("voices",PackedVector4Array())
	var rows := {}
	var mean := 0.0
	var floor_level := maxf(0.002,data.peak * 0.006)
	for i in frames.size():
		var f := frames[i]
		var prev := frames[maxi(0,i-1)]
		var next := frames[mini(frames.size()-1,i+1)]
		mean = lerpf(mean,f.y,0.055)
		if maxf(f.x,next.x) < floor_level: continue
		var change := f.z > 0 and f.z == next.z and prev.z > 0 and f.z != prev.z
		var rise := f.x > prev.x*1.35
		var attack := f.y >= prev.y and f.y > next.y and f.y > f.x*0.065 and (rise or f.y > mean*0.8)
		var entries := _entries(voices,i)
		if not voices.is_empty() and entries.is_empty(): change = false
		if not attack and not change and entries.is_empty(): continue
		# Release edges can spread energy into neighboring bins without a new attack.
		if i > 0 and f.x <= prev.x and next.x < f.x and frames[mini(i+3,frames.size()-1)].x < prev.x*0.45: continue
		var position := i if attack else _attack_frame(frames,i)
		var time: float = position * data.period
		var tick := _quantize(time,tempo)
		if tick < 0 or tempo.seconds(tick) >= data.length - 0.001: continue
		var distance := absf(tempo.seconds(tick)-time)
		var tolerance := minf(0.085,maxf(0.035,0.16*(tempo.seconds(tick+BEAT)-tempo.seconds(tick))))
		var weight := minf(3.0,frames[position].y / maxf(mean,floor_level*0.25))
		weight += 0.65 if change else 0.0
		weight *= 1.0 - 0.42 * minf(1.0,distance/tolerance)
		weight *= 1.22 if tick % BEAT == 0 else 1.0
		var tone := next.z if next.z > 0 else f.z
		if not entries.is_empty(): tone = entries[0]
		var pitches: Array = rows[tick].pitches if rows.has(tick) else []
		for pitch in entries:
			if pitch not in pitches: pitches.append(pitch)
		if rows.has(tick) and rows[tick].weight >= weight: continue
		rows[tick] = {"tick":tick,"i":position,"pitch":tone,"pitches":pitches,"bass":maxf(f.w,next.w),"weight":weight}
	var events := []
	var ticks := rows.keys()
	ticks.sort()
	for tick in ticks:
		events.append(rows[tick])
	return events

static func _hold_end(data: Dictionary, event: Dictionary, tempo: Tempo, stop: int) -> int:
	var head: int = event.tick
	if event.pitch <= 0 or stop <= head: return head
	var minimum := clampf((tempo.seconds(head+BEAT)-tempo.seconds(head))*0.5,0.125,0.235)
	var until := tempo.seconds(stop)
	if until-tempo.seconds(head) < minimum-0.0001: return head
	var frames: PackedVector4Array = data.frames
	var pitches: PackedVector4Array = data.get("voices",PackedVector4Array())
	var gate := maxf(data.peak*0.02,frames[event.i].x*0.26)
	var last: int = event.i
	for i in range(event.i+1,frames.size()):
		if i * data.period > until: break
		var sustained := absf(frames[i].z-event.pitch) <= 1.0 or (i < pitches.size() and _contains_pitch(pitches[i],event.pitch))
		if frames[i].x >= gate and sustained:
			last = i
		elif i-last > 2: break
	var tail := _quantize(last*data.period,tempo)
	if tail > stop:
		tail = head
		for index in DIVISIONS.size():
			var step: int = BAR / DIVISIONS[index]
			tail = maxi(tail,stop - stop % step)
	if tail <= head or tempo.seconds(tail)-tempo.seconds(head) < minimum-0.0001: return head
	return tail

# Use the song's pitch distribution so a single high overtone cannot push
# the rest of a melody into the first lane. Equal pitches share a rank.
static func _pitch_lanes(events: Array) -> Dictionary:
	var pitches := PackedFloat32Array()
	for event in events:
		if event.pitch > 0: pitches.append(event.pitch)
	pitches.sort()
	var lanes := {}
	if pitches.size()<2 or pitches[0] == pitches[-1]: return lanes
	var i := 0
	while i < pitches.size():
		var end := pitches.bsearch(pitches[i],false)
		var rank := (i+end-1)*0.5/(pitches.size()-1)
		lanes[pitches[i]] = clampi(floori(4.0*rank),0,3)
		i = end
	return lanes

# Freeze tick, lane and hold length once. Changing the percentage only
# removes notes from this layout, never re-quantizes or reassigns them.
static func build(data: Dictionary, tempo: Tempo, holds: bool, fx: bool) -> Dictionary:
	var events := _attacks(data,tempo)
	var lanes := _pitch_lanes(events)
	var notes := {}
	var scores := {}
	var usage := [0,0,0,0]
	var balance := 0
	var streak := 0
	var previous_hand := -1
	var previous_lane := -1
	var previous_time := -1.0
	var last_fx := -2.0
	var fx_lane := 4
	var limit := floori(tempo.tick_at(data.length-0.001))
	for i in events.size():
		var event: Dictionary = events[i]
		var tick: int = event.tick
		var time := tempo.seconds(tick)
		var count := clampi(event.pitches.size(),1,4)
		var score: float = event.weight + (1.5 if tick%BEAT==0 else 0.6 if tick%(BEAT/2)==0 else 0.0)
		if count == 1 and fx and event.bass > 0.34 and event.weight >= 1.45 and time-last_fx >= 1.25 and tick % BEAT == 0:
			var accent := Vector2i(tick,fx_lane)
			notes[accent] = tick
			scores[accent] = score
			fx_lane = 9 - fx_lane
			last_fx = time
			continue
		var tail := tick
		if holds and count == 1:
			var stop := mini(tick + BAR,limit)
			if i+1 < events.size():
				stop = mini(stop,floori(tempo.tick_at(tempo.seconds(events[i+1].tick)-0.02)))
			tail = _hold_end(data,event,tempo,stop)
		var lane: int = lanes.get(event.pitch,[0,2,1,3][i%4])
		var hand := lane / 2
		if count % 2:
			if absi(balance) >= 2:
				hand = 1 if balance > 0 else 0
			elif previous_hand >= 0 and (streak >= 2 or time-previous_time < 0.145):
				hand = 1-previous_hand
			balance += 1 if hand == 0 else -1
		if count == 1:
			streak = streak+1 if hand == previous_hand else 1
			previous_hand = hand
		else:
			streak = 0
			previous_hand = -1
		if lane / 2 != hand: lane = 3-lane
		if usage[lane] > usage[lane ^ 1] + 2: lane ^= 1
		if lane == previous_lane and time-previous_time < 0.28: lane ^= 1
		var other := lane ^ 2
		if usage[other] > usage[other ^ 1]: other ^= 1
		var chord := [lane,other,lane ^ 1,other ^ 1]
		for j in count:
			var key := Vector2i(tick,chord[j])
			usage[key.y] += 1
			scores[key] = score if j == 0 else score*0.3 - j*0.45
		chord.resize(count)
		chord.sort()
		for column in chord: notes[Vector2i(tick,column)] = tail
		previous_time = tempo.seconds(tail)
		previous_lane = lane
	return {"notes":notes,"rank":_rank(scores)}

# Keep a strong onset in each beat and each bar before adding subdivisions.
# A deterministic tie breaker spreads equal-strength pulses across the song.
static func _rank(scores: Dictionary) -> Dictionary:
	var ticks := []
	var masks := {}
	var balance := 0
	var candidates := scores.keys()
	var strongest := {}
	for key in candidates:
		var beat: int = key.x / BEAT
		if not strongest.has(beat) or scores[key] > scores[strongest[beat]]:
			strongest[beat] = key
		if key.y >= 4: continue
		if not masks.has(key.x): ticks.append(key.x)
		masks[key.x] = masks.get(key.x,0) | (1 << key.y)
		balance += 1 if key.y < 2 else -1
	for key in strongest.values():
		scores[key] += 3.0 if key.x % BAR else 5.0
	for key in candidates: scores[key] += fmod(key.x*0.61803399,1.0)*0.15
	candidates.sort_custom(func(a,b): return scores[a] > scores[b] if scores[a]!=scores[b] else a>b)
	var ranks := {}
	# Each queue holds sorted priority indices. Skip an entire hand when
	# dropping from that side would unbalance the remaining notes.
	var queues := [[],[],[],[]]
	var deferred := {}
	var fx_balance := 0
	for i in candidates.size():
		var key: Vector2i = candidates[i]
		queues[_side(key.y)].append(i)
		if key.y >= 4: fx_balance += 1 if key.y == 4 else -1
	while ranks.size() < candidates.size():
		var side := -1
		var index := -1
		for s in 4:
			if queues[s].is_empty() or queues[s].back() <= index: continue
			var difference := balance if s < 2 else fx_balance
			if absi(difference - (1 if s%2==0 else -1)) > (2 if s<2 else 1): continue
			side = s
			index = queues[s].back()
		if side < 0:
			# A short isolated pattern may have no valid reduction.
			for i in range(candidates.size()-1,-1,-1):
				if not ranks.has(candidates[i]):
					index = i
					break
			var stuck: Vector2i = candidates[index]
			queues[_side(stuck.y)].erase(index)
			if deferred.has(stuck.x): deferred[stuck.x].erase(index)
		else:
			queues[side].pop_back()
		var drop: Vector2i = candidates[index]
		if side >= 0 and drop.y < 4 and not _can_drop(drop,ticks,masks):
			if not deferred.has(drop.x): deferred[drop.x] = []
			deferred[drop.x].append(index)
			continue
		ranks[drop] = candidates.size()-ranks.size()
		if drop.y >= 4:
			fx_balance -= 1 if drop.y == 4 else -1
			continue
		balance -= 1 if drop.y<2 else -1
		masks[drop.x] ^= 1 << drop.y
		var center := ticks.bsearch(drop.x)
		# A blocked chord or run can only change when a nearby row changes.
		for pos in range(maxi(0,center-2),mini(ticks.size(),center+3)):
			var tick: int = ticks[pos]
			if not deferred.has(tick): continue
			for i in deferred[tick]:
				var queue: Array = queues[_side(candidates[i].y)]
				queue.insert(queue.bsearch(i),i)
			deferred.erase(tick)
		if not masks[drop.x]: ticks.remove_at(center)
	return ranks

static func _side(lane: int) -> int:
	return lane / 2 if lane < 4 else lane - 2

# Only the two rows on either side can form a new three-note run.
static func _can_drop(key: Vector2i, ticks: Array, masks: Dictionary) -> bool:
	var remain: int = masks[key.x] ^ (1 << key.y)
	if remain == 3 or remain == 12: return false
	if (remain & 3) and (remain & 12): return true
	var center := ticks.bsearch(key.x)
	var run := 0
	var last := -1
	for i in range(maxi(0,center-2),mini(ticks.size(),center+3)):
		var mask: int = remain if i == center else masks[ticks[i]]
		if mask == 0: continue
		var hand := -1 if (mask & 3) and (mask & 12) else 0 if mask < 4 else 1
		run = run+1 if hand == last and hand >= 0 else 1
		if run > 2: return false
		last = hand
	return true

static func select(plan: Dictionary, percent: int) -> Dictionary:
	var notes: Dictionary = plan.notes
	if notes.is_empty() or percent <= 0: return {}
	var target := maxi(1,roundi(notes.size()*minf(percent,100)/100.0))
	var selected := {}
	for key in notes:
		if plan.rank[key] <= target: selected[key] = notes[key]
	return selected

static func generate(data: Dictionary, tempo: Tempo, percent: int, holds: bool, fx: bool) -> Dictionary:
	return select(build(data,tempo,holds,fx),percent)
