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

