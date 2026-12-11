"""Record the shell palette after a wallpaper switch or session restore."""
import colorsys
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def predominantly_red(image):
    pixels = subprocess.check_output([
        "ffmpeg", "-nostdin", "-loglevel", "error", "-i", str(image),
        "-vf", "scale=64:64:flags=area", "-frames:v", "1",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1",
    ], timeout=12)
    red = chromatic = 0
    for r, g, b in zip(pixels[::3], pixels[1::3], pixels[2::3]):
        hue, saturation, value = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        if saturation >= 0.27 and value >= 0.12:
            chromatic += 1
            if hue >= 337 / 360 or hue <= 16 / 360:
                red += 1
    # Allow black-and-red art, but ignore isolated red details on a neutral image.
    return red >= 0.12 * 64 * 64 and red >= 0.55 * chromatic


if __name__ == "__main__":
    image, cache = map(Path, sys.argv[1:])
    try:
        crimson = predominantly_red(image)
    except (OSError, subprocess.SubprocessError):
        crimson = False
    value = "crimson\n" if crimson else "wallpaper\n"
    if not cache.exists() or cache.read_text() != value:
        with tempfile.NamedTemporaryFile(mode="w", dir=cache.parent, delete=False) as output:
            output.write(value)
        os.replace(output.name, cache)
