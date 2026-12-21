extends RefCounted

# 250 RMS samples per second. Match periodic positive energy changes.
static func estimate(rms: PackedFloat32Array) -> Dictionary:
	var length := mini(15000,rms.size())
	if length < 500: return {}
	var flux := PackedFloat32Array()
	flux.resize(length)
	var maximum := 0.0
	for i in range(3,length):
		flux[i] = maxf(0,rms[i]-rms[i-3])
		maximum = maxf(maximum,flux[i])
	if maximum < 0.0001: return {}
	var lag := 0
	var best := 0.0
	for delay in range(63,201):
		var weight := 0.0
		for i in range(delay,length):
			weight += flux[i]*flux[i-delay]
		if weight > best:
			best = weight
			lag = delay
	if lag==0: return {}
	var candidates := []
	var threshold := maximum*0.21
	for i in range(3,length-1):
		if flux[i] < threshold or flux[i]<flux[i-1] or flux[i]<flux[i+1]: continue
		if not candidates.is_empty() and i*4-candidates.back()<150: continue
		candidates.append(i*4)
		if candidates.size()==8: break
	return {"bpm":15000.0/lag,"onsets":candidates}

# Score a pulse train against actual attacks within the chosen audio range.
# Neighbouring bins tolerate timing jitter; several beats refine the period.
static func section(bins: PackedInt32Array, weights: PackedFloat32Array, start: float, end: float, hint: float) -> float:
	var base := roundi(start*250)
	var length := roundi(end*250)-base
	if length<500: return 0.0
	var from := bins.bsearch(base)
	var to := bins.bsearch(base+length)
	if to-from<4: return 0.0
	var curve := PackedFloat32Array()
	curve.resize(length+12)
	var total := 0.0
	for i in range(from,to):
		total += weights[i]*weights[i]
		for d in range(-5,6):
			var pos := bins[i]-base+d+6
			curve[pos] = maxf(curve[pos],weights[i]*(1.0-absf(d)/6.0))
	var correlations := PackedFloat32Array()
	correlations.resize(mini(1010,length))
	for lag in range(54,correlations.size()):
		var score := 0.0
		for i in range(from,to):
			var at := bins[i]-base+lag
			if at>=length: break
			score += weights[i]*curve[at+6]
		correlations[lag] = score
	var best := 0.0
	var period := 0.0
	for step in range(240,1001):
		var candidate := step*0.25
		var score := 0.0
		for n in range(1,5):
			var lag := roundi(candidate*n)
			if lag>=correlations.size(): break
			score += correlations[lag]/n
		score *= 1.0+0.18*exp(-absf(log(candidate*hint/15000.0))*3.0)
		if score>best:
			best = score
			period = candidate
	if best < total*0.32 or not period: return 0.0
	# Refine between bins using long pairs of attacks. Ignore subdivisions
	# and off-beat outliers instead of snapping every match to 4 ms.
	var sum := 0.0
	var mass := 0.0
	for i in range(from,to):
		for j in range(i+1,to):
			var distance := bins[j]-bins[i]
			if distance>period*16+5: break
			var n := roundi(distance/period)
			if n<2 or absf(distance-n*period)>5: continue
			var weight := weights[i]*weights[j]*n
			sum += weight*distance/n
			mass += weight
	if mass>0: period = sum/mass
	return snappedf(15000.0/period,0.01)

static func sections(bins: PackedInt32Array, weights: PackedFloat32Array, length: float, hint: float) -> Array:
	var result := []
	for sec in range(0,ceili(length),8):
		var end := minf(length,sec+8.0)
		var bpm := section(bins,weights,sec,end,hint)
		if bpm>0: result.append({"time":float(sec),"end":end,"bpm":bpm})
	return result

