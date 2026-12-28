"""Run from the project root with python -B -m unittest discover -s tests -p video_import_test.py."""
import io
import random
import unittest
from unittest.mock import patch

from core import video_import as video


class VideoImportTest(unittest.TestCase):
    def setUp(self):
        rng = random.Random(14)
        self.song = [tuple(rng.uniform(-1, 1) for _ in range(4)) for _ in range(1000)]

    def test_leading_menu_and_different_gain(self):
        clip = [(0.,)*4]*132 + [tuple(x*.5 for x in row) for row in self.song]
        lag, score = video.match(self.song, clip)
        self.assertAlmostEqual(lag, 1.32)
        self.assertAlmostEqual(score, 1.)

    def test_mismatch_never_decodes_video(self):
        for clip in (self.song[::-1], [(0.,)*4]*1000, self.song[:300]+self.song[300:][::-1]):
            with patch.object(video, "find_ffmpeg", return_value="ffmpeg"), \
                    patch.object(video, "fingerprint", side_effect=[self.song, clip]), \
                    patch.object(video, "decode") as frames:
                with self.assertRaises(video.ImportFailure):
                    video.run({"audio":"song", "video":"clip"}, lambda _: None)
                frames.assert_not_called()

    def test_taps_and_hold_across_speed_change(self):
        # Synthetic luma samples, no external recording or audio required.
        data = io.BytesIO()
        frames = 510
        distance = video.integrate(24., frames, [(0, 1.), (180, .5), (300, 1.)])
        notes = [(f, i % 4, f+45 if f == 165 else f) for i, f in enumerate(range(60, 450, 15))]
        for f in range(1, frames+1):
            image = bytearray(video.FRAME)
            for head, lane, tail in notes:
                bottom = video.JUDGE+int(distance[f]-distance[head])
                # A hold ends at its upper edge. Only a tap has a fixed height.
                top = bottom-32 if head == tail else video.JUDGE+int(distance[f]-distance[tail])
                for y in range(max(0, top), min(600, bottom)):
                    image[y*12+lane*3+1] = 220
            data.write(image)
        data.seek(0)
        hits, velocities, count = video.edges(data, 0, 8.5, lambda _: None)
        req = {"ticks":[0], "times":[0.], "steps":[1/96], "length":8.5}
        result = video.chart(hits, velocities, count, 0, req)
        self.assertEqual(result["notes"], [[a*8//5, lane, b*8//5, 0] for a, lane, b in notes])
        self.assertEqual(result["scroll"], [{"tick":288, "rate":.5}, {"tick":480, "rate":1.}])


if __name__ == "__main__":
    unittest.main()

