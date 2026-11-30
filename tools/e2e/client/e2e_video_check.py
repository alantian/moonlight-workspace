#!/usr/bin/env python3
"""Decode an Annex-B dump from `e2e-stream --dump-video` with FFmpeg (software) and check that
it shows the e2e-xapp picture (tools/e2e/host/e2e-xapp.c): colour bars + a moving marker.

Prints one JSON object; exit 0 if all checks pass, 1 if not (then PNGs go to --png-dir),
2 if the dump could not be decoded at all.

Layout (fractions of the frame): top 3/4 = 8 bars (white yellow cyan green magenta red blue
black); bottom 1/4 = black strip with a white marker W/20 wide moving right at 3/16 W per second.
"""
import argparse
import json
import os
import subprocess
import sys

BARS = [("white", (255, 255, 255)), ("yellow", (255, 255, 0)), ("cyan", (0, 255, 255)), ("green", (0, 255, 0)),
        ("magenta", (255, 0, 255)), ("red", (255, 0, 0)), ("blue", (0, 0, 255)), ("black", (0, 0, 0))]


def probe(path, codec):
    out = subprocess.run(["ffprobe", "-v", "error", "-f", codec, "-select_streams", "v:0", "-show_entries",
                          "stream=width,height,codec_name,pix_fmt,color_range,color_space", "-of", "json", path],
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out)["streams"][0]


def patch_mean(frame, w, cx, cy, r=6):
    s = [0, 0, 0]
    n = 0
    for y in range(cy - r, cy + r, 3):
        row = y * w * 3
        for x in range(cx - r, cx + r, 3):
            o = row + x * 3
            s[0] += frame[o]
            s[1] += frame[o + 1]
            s[2] += frame[o + 2]
            n += 1
    return tuple(v // n for v in s)


def marker_center(frame, w, y):
    """Centre x of the bright run in row y, or None if there is none / it is not marker-sized."""
    row = frame[y * w * 3:(y + 1) * w * 3]
    xs = [x for x in range(0, w, 2) if row[x * 3] + row[x * 3 + 1] + row[x * 3 + 2] > 384]
    if not xs or not (w / 40 <= 2 * len(xs) <= w / 10):
        return None
    return sum(xs) / len(xs)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("dump")
    p.add_argument("--codec", default="h264", help="ffmpeg demuxer of the dump (h264, hevc)")
    p.add_argument("--fps", type=float, default=60, help="stream frame rate (for the marker speed check)")
    p.add_argument("--skip", type=int, default=30, help="ignore the first N frames (app start / first IDR)")
    p.add_argument("--tolerance", type=int, default=16, help="max per-channel colour error (0-255)")
    p.add_argument("--min-frames", type=int, default=60)
    p.add_argument("--png-dir", help="where to write PNGs (1 per second) when a check fails")
    a = p.parse_args()

    out = {"ok": False, "checks": {}}
    try:
        info = probe(a.dump, a.codec)
    except Exception as e:  # noqa: BLE001
        out["error"] = "ffprobe failed: %s" % e
        print(json.dumps(out))
        return 2
    w, h = int(info["width"]), int(info["height"])
    out["stream"] = info
    size = w * h * 3
    ff = subprocess.Popen(["ffmpeg", "-v", "error", "-f", a.codec, "-i", a.dump, "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-"], stdout=subprocess.PIPE)
    n = 0
    bar_err = 0          # worst per-channel error over all sampled frames
    bar_sample = None    # measured bar colours of one frame (for the report)
    bad_bar_frames = 0
    centers = []
    while True:
        frame = ff.stdout.read(size)
        if len(frame) < size:
            break
        n += 1
        if n <= a.skip:
            continue
        centers.append(marker_center(frame, w, h * 7 // 8))
        if n % 10 == 0:
            meas = [patch_mean(frame, w, (2 * i + 1) * w // 16, h * 3 // 8) for i in range(8)]
            err = max(abs(m - e) for mc, (_, ec) in zip(meas, BARS) for m, e in zip(mc, ec))
            bar_err = max(bar_err, err)
            bad_bar_frames += err > a.tolerance
            if bar_sample is None or err > a.tolerance:
                bar_sample = {name: list(mc) for mc, (name, _) in zip(meas, BARS)}
    ff.wait()
    out.update(frames_decoded=n, width=w, height=h, max_bar_error=bar_err, bars=bar_sample)

    found = [c for c in centers if c is not None]
    steps = [b - x for x, b in zip(centers, centers[1:]) if x is not None and b is not None and b != x]
    fwd = [s for s in steps if s > 0]
    travel = sum(fwd) / w                              # in frame widths
    expect = (len(centers) / a.fps) * 3.0 / 16.0       # e2e-xapp speed: 3/16 W per second
    out.update(marker_frames=len(found), marker_positions=len({round(c) for c in found}),
               marker_forward_steps=len(fwd), marker_backward_steps=len(steps) - len(fwd),
               marker_travel_widths=round(travel, 3), marker_expected_widths=round(expect, 3))
    c = out["checks"]
    c["decoded_frames"] = n >= a.min_frames
    c["bars_sampled"] = bar_sample is not None
    c["bar_colours"] = bar_sample is not None and bad_bar_frames == 0
    c["marker_visible"] = len(centers) > 0 and len(found) >= 0.9 * len(centers)
    c["marker_moves"] = out["marker_positions"] >= 20
    c["marker_moves_forward"] = len(steps) > 0 and len(fwd) >= 0.9 * len(steps)
    c["marker_speed"] = expect > 0 and 0.8 * expect <= travel <= 1.2 * expect
    out["ok"] = all(c.values())
    if not out["ok"] and a.png_dir:
        os.makedirs(a.png_dir, exist_ok=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", a.codec, "-r", str(a.fps), "-i", a.dump, "-vf", "fps=1",
                        os.path.join(a.png_dir, "frame-%03d.png")], check=False)
        out["pngs"] = a.png_dir
    print(json.dumps(out))
    return 0 if out["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
