"""Offline 4K gameplay import. Python 3.9+ standard library and FFmpeg."""
import array
import bisect
import json
import math
import os
from pathlib import Path
import re
import shutil
from statistics import median
import subprocess
import sys

FPS = 60
FRAME = 12 * 600
MAX_SECONDS = 900
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


class ImportFailure(Exception):
    pass


def find_ffmpeg():
    # A Python ffmpeg wrapper can shadow the native executable on Windows.
    local = Path.home() / "AppData/Local/Microsoft/WinGet/Packages"
    options = [Path(__file__).with_name("ffmpeg.exe")]
    if os.name == "nt" and local.is_dir():
        options.extend(sorted(local.glob("Gyan.FFmpeg*/**/bin/ffmpeg.exe"), reverse=True))
    options.append(shutil.which("ffmpeg"))
    for path in options:
        if not path or not Path(path).is_file():
            continue
        try:
            result = subprocess.run([str(path), "-version"], stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, timeout=5, creationflags=HIDDEN)
            if result.stdout.startswith(b"ffmpeg version"):
                return str(path)
        except (OSError, subprocess.TimeoutExpired):
            pass
    raise ImportFailure("FFmpeg is required. Install FFmpeg and restart the editor.")


def decode(exe, path, args):
    if not Path(path).is_file():
        raise ImportFailure("Cannot open the selected local file.")
    return subprocess.Popen([exe, "-nostdin", "-v", "error", "-protocol_whitelist", "file,pipe",
                             "-i", path, "-t", str(MAX_SECONDS + 1), *args, "pipe:1"],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, creationflags=HIDDEN)


def fingerprint(exe, path):
    # Four Haar bands per 10 ms frame. Local log contrast removes gain and
    # much of the effect of different mixes, added key sounds and compression.
    with decode(exe, path, ["-vn", "-ac", "1", "-ar", "4000", "-f", "s16le"]) as proc:
        pcm = array.array("h", proc.stdout.read())
        if proc.wait() or len(pcm) < 6 * 4000:
            raise ImportFailure("No usable audio. Use a video with at least 6 seconds of music.")
        if len(pcm) > MAX_SECONDS * 4000:
            raise ImportFailure("Use a song and video under 15 minutes.")
    if sys.byteorder != "little":
        pcm.byteswap()
    frames = []
    for start in range(0, len(pcm)-39, 40):
        lo = mid = high = top = 0
        for i in range(start, start+40, 4):
            a, b, c, d = pcm[i:i+4]
            lo += abs(a+b+c+d)
            mid += abs(a+b-c-d)
            high += abs(a-b-c+d)
            top += abs(a-b+c-d)
        frames.append(tuple(math.log(100+x) for x in (lo, mid, high, top)))
    bands = []
    for band in zip(*frames):
        total = [0.]
        for x in band:
            total.append(total[-1]+x)
        row = []
        for i, x in enumerate(band):
            a, b = max(0, i-25), min(len(band), i+26)
            row.append(max(-1.5, min(1.5, x-(total[b]-total[a])/(b-a))))
        bands.append(row)
    return list(zip(*bands))


def compare(song, clip, lag, indexes):
    cross = aa = bb = 0.
    for i in indexes:
        if 0 <= i+lag < len(clip):
            for a, b in zip(song[i], clip[i+lag]):
                cross += a*b
                aa += a*a
                bb += b*b
    return cross / math.sqrt(aa*bb) if min(aa, bb) > len(indexes)*.002 else 0.


def match(song, clip):
    # Look for one common offset, then require independent sections spread
    # over the song to agree. Never use the file name or BPM for identity.
    size = len(song)
    margin = size // 5
    error = "Song mismatch or uncertain match. Use a full playthrough of the current song."
    if len(clip) < size-margin:
        raise ImportFailure(error)
    anchors = range(margin, size-margin, max(1, size*3//1000))
    offsets = range(-margin, len(clip)-size+margin+1, 4)
    peaks = sorted(((compare(song, clip, lag, anchors), lag) for lag in offsets), reverse=True)
    probes = {lag+d for _, lag in peaks[:8] for d in range(-4, 5)}
    sample = range(0, size, max(1, size//2000))
    scores = sorted(((compare(song, clip, lag, sample), lag) for lag in probes), reverse=True)
    score, lag = scores[0]
    windows = [compare(song, clip, lag, range(i*size//7, (i+1)*size//7)) for i in range(7)]
    if (score < .43 or sum(s >= .32 for s in windows) < 5 or
            any(s > score-.045 and abs(t-lag) > 15 for s, t in scores)):
        raise ImportFailure(error)
    return lag / 100, score

# EZ2ON's centered 4-key highway, expressed in a 1080p reference frame.
# The two clear bands avoid the combo, judgement text and hit effects.
BRIGHT = [re.compile(b"[\x9b-\xff]+"), re.compile(b"[\x5f-\xff]+")]
JUDGE = 817


def edges(stream, lag, duration, progress):
    frame = 0
    hits = [[] for _ in range(8)]
    velocities = []
    previous = None
    last = 0
    while True:
        image = stream.read(FRAME)
        if not image:
            break
        if len(image) != FRAME:
            raise ImportFailure("Incomplete video frame.")
        frame += 1
        if frame % 120 == 0:
            progress(min(90, 25+int(65*max(0, frame/FPS-lag)/duration)))
        if frame/FPS < lag-1 or frame/FPS > lag+duration+.5 or image == previous:
            continue
        previous = image
        samples = []
        edge_count = 0
        for lane, col in enumerate((1, 4, 7, 10)):
            for bright in BRIGHT[int(lane in (1, 2))].finditer(image[col::12]):
                for side, y in enumerate(bright.span()):
                    if not (0 < y < 150 or 324 < y < 600):
                        continue
                    edge_count += 1
                    if edge_count > 96:
                        raise ImportFailure("Too much visual noise. Use a clear, centered 4K highway.")
                    track = hits[2*lane+side]
                    if track and track[-1][0] == last and frame-last <= 4:
                        speed = (y-track[-1][1])/(frame-last)
                        if 3 <= speed < 75:
                            samples.append(speed)
                    track.append((frame, y))
        if samples:
            velocities.append((last, median(samples)))
        last = frame
    return hits, velocities, frame


def normalize_cadence(hits, velocities):
    # Some 30 fps encoders sample a 60 Hz recording in repeating 1/2/3
    # frame strides. Correct this only when the cadence persists throughout.
    groups = [[] for _ in range(6)]
    for f, speed in velocities:
        groups[f % 6].append(speed)
    phases = [i for i, group in enumerate(groups) if len(group) > 50]
    if len(phases) != 3 or phases[2]-phases[0] != 4:
        return velocities
    speeds = [median(groups[i]) for i in phases]
    base = median(speeds)
    if any(abs(a/base-b) > .09 for a, b in zip(sorted(speeds), [.5, 1., 1.5])):
        return velocities
    scale, shift = {}, {}
    offset = 0
    for phase, speed in zip(phases, speeds):
        stride = round(2*speed/base)
        scale[phase] = stride/2
        shift[phase] = offset
        offset += stride-2
    for track in hits:
        track[:] = [(f+shift.get(f%6, 0), y) for f, y in track]
    return [(f+shift.get(f%6, 0), v/scale.get(f%6, 1.)) for f, v in velocities]


def motion(velocities, count):
    if len(velocities) < 30:
        raise ImportFailure("No falling notes found. Use a centered EZ2ON 4K playthrough.")
    base = median(v for _, v in velocities)
    # Allow for the extra samples needed to confirm a change at 30 fps.
    interval = median(b[0]-a[0] for a, b in zip(velocities, velocities[1:]))
    delay = 4 if interval >= 2 else 1
    # Reject single-frame fluctuations. Retain sustained changes in velocity,
    # including fractional speeds and consecutive slow sections.
    changes = [(0, 1.)]
    rates = [1/8, 1/6, 1/4, 1/3, .5, 2/3, .75, 1., 1.25, 1.5, 2., 3., 4.]
    for i in range(3, len(velocities)-3):
        frame = velocities[i][0]
        window = velocities[i-3:i+4]
        if window[-1][0] - window[0][0] > 24:
            continue
        ratio = median(v for _, v in window) / base
        rate = min(rates, key=lambda x: abs(ratio-x))
        if (rate != changes[-1][1] and frame-changes[-1][0] >= 7
                and sum(abs(v/base-rate) < .064 for _, v in window) >= 5):
            changes.append((frame-delay, rate))
    # Fit the actual pixels per frame, including subpixel motion.
    values = [v for _, v in velocities if abs(v-base) < max(2.1, base*.08)]
    if len(values) < len(velocities)*.35:
        raise ImportFailure("No consistent note speed. Check the video layout and frame rate.")
    base = sum(values)/len(values)
    return integrate(base, count, changes), changes


def integrate(base, count, changes):
    distances = [0.]
    index = 0
    for frame in range(count+FPS*4):
        rate = changes[index][1]
        if index+1 < len(changes) and changes[index+1][0] <= frame+1:
            index += 1
            when, new_rate = changes[index]
            rate += (new_rate-rate)*(frame+1-when)
        distances.append(distances[-1]+base*rate)
    return distances


def clusters(track, distance):
    # A moving edge has nearly constant (scroll distance - Y). Group repeated
    # observations across frames even when the combo text hides the note.
    samples = sorted(distance[f]-y+JUDGE for f, y in track)
    start = 0
    for end in range(1, len(samples)+1):
        if end < len(samples) and samples[end]-samples[end-1] < 12:
            continue
        if end-start >= 3 and samples[end-1]-samples[start] < 36:
            yield median(samples[start:end])
        start = end


def read_notes(hits, distance):
    def seconds(pos):
        i = min(len(distance)-2, max(0, bisect.bisect_right(distance, pos)-1))
        return (i+(pos-distance[i])/(distance[i+1]-distance[i]))/FPS

    notes = []
    for lane in range(4):
        tops = list(clusters(hits[lane*2], distance))
        bottoms = list(clusters(hits[lane*2+1], distance))
        for i, head in enumerate(bottoms):
            j = bisect.bisect_left(tops, head-4)
            if j >= len(tops) or tops[j]-head < 16 or (i+1 < len(bottoms) and tops[j] >= bottoms[i+1]):
                continue  # thin measure line, static UI or incomplete track
            tail = tops[j] if tops[j]-head > 48 else head
            notes.append((seconds(head), lane, seconds(tail)))
    if len(notes) < 10 or len(set(n[1] for n in notes)) < 3:
        raise ImportFailure("Could not read four lanes. Use a centered EZ2ON 4K video.")
    return sorted(notes)

def chart(hits, velocities, count, lag, request):
    # Use the exact Godot timing segments (including local offset bridges).
    ticks, times, steps = (request[name] for name in ("ticks", "times", "steps"))

    def tick(time):
        i = max(0, bisect.bisect_right(times, time)-1)
        return ticks[i]+(time-times[i])/steps[i]

    def seconds(t):
        i = max(0, bisect.bisect_right(ticks, t)-1)
        return times[i]+(t-ticks[i])*steps[i]

    velocities = normalize_cadence(hits, velocities)
    distance, changes = motion(velocities, count)
    raw = read_notes(hits, distance)
    # Estimate the recording's visual delay relative to the matched audio.
    # Only lock to the beat if the measured phase is concentrated.
    phase = [(x-lag)-seconds(round(tick(x-lag)/12)*12) for x, _, _ in raw]
    delta = median(phase)
    locked = sum(abs(d-delta) < .009 for d in phase) >= len(phase)*.55
    if locked:
        lag += delta
    scroll = []
    refined = [(0, 1.)]
    for frame, rate in changes[1:]:
        t = tick(frame/FPS-lag)
        pos = round(t/12)*12 if locked else round(t)
        if pos <= 0 or seconds(pos) >= request["length"] or frame/FPS > raw[-1][2]+.1:
            continue
        if scroll and pos <= scroll[-1]["tick"]:
            continue
        scroll.append({"tick": pos, "rate": rate})
        refined.append(((seconds(pos)+lag)*FPS, rate))
    raw = read_notes(hits, integrate(distance[1], count, refined))

    def to_tick(time):
        t = tick(time-lag)
        nearest = round(t/12)*12
        return nearest if locked and abs(t-nearest) < 1.25 else round(t)

    notes = []
    last = [-1]*4
    for start, lane, end in raw:
        a, b = to_tick(start), to_tick(end)
        if a <= last[lane] or seconds(b) >= request["length"]:
            continue
        notes.append([a, lane, b, 0])
        last[lane] = b
    if len(notes) < 10 or len(scroll) > 256:
        raise ImportFailure("Unreliable detection. Check the lane layout and song timing.")
    return {"notes": sorted(notes), "scroll": scroll}


def run(request, progress):
    exe = find_ffmpeg()
    progress(3)
    song = fingerprint(exe, request["audio"])
    progress(10)
    video = fingerprint(exe, request["video"])
    progress(18)
    lag, score = match(song, video)
    progress(25)
    args = ["-an", "-vf", "fps=60,scale=1920:1080,crop=410:600:756:0,scale=12:600:flags=area",
            "-pix_fmt", "gray", "-f", "rawvideo"]
    with decode(exe, request["video"], args) as proc:
        hits, velocities, count = edges(proc.stdout, lag, len(song)/100, progress)
        if proc.wait():
            raise ImportFailure("Unable to decode the video track.")
    progress(94)
    result = chart(hits, velocities, count, lag, request)
    result.update(match=score, offset=lag)
    return result


def main(path):
    def progress(percent):
        # A concurrent Windows reader may briefly lock the status file.
        try:
            path.with_suffix(".progress").write_text(str(percent), encoding="ascii")
        except OSError:
            pass

    try:
        request = json.loads(path.read_text(encoding="utf-8-sig"))
        result = run(request, progress)
    except ImportFailure as exc:
        result = {"error": str(exc)}
    except (OSError, ValueError, subprocess.SubprocessError):
        result = {"error": "Cannot read local media. Check FFmpeg and the selected files."}
    path.with_suffix(".json").write_text(json.dumps(result), encoding="utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]))

