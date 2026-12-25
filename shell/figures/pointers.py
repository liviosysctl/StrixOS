# The pointers GLaDOS and Wheatley work with on the desktop (shell/qml/cursors, StaffCursor.qml),
# drawn by pointers.sh.
#
# Each is an arrow built as a body: shells with a thickness, dark mechanics below them, an eye that
# lies deep. The bodies are described here by distance functions and are our own; no model and no
# picture of the game is in them. They are seen at a slant with one light and drawn as Aperture's
# slides draw a product: a few flat tones, hard shadows, thin lines, a white line around.
#
# The outline is the same for both: an arrow to the upper left, even about its diagonal. The tip
# ends a sixteenth from the left and the top of the picture.
import sys
from pathlib import Path

import numpy as np
from PIL import Image

DRAWN = 1400  # drawn at this size,
KEPT = 224  # and kept at this one: four times what is shown
WIDTH = 1.987  # what the picture shows of the plane the arrow lies on

SLANT = np.radians(33)
COS, SIN = np.cos(SLANT), np.sin(SLANT)
VIEW = np.array([0, SIN, -COS])

SHELL, DARK, METAL, CABLE, LAMP, AMBER, BLUE = range(7)


def unit(v):
    return np.array(v, float) / np.linalg.norm(v)


LIGHT = unit([-0.62, 0.30, 0.95])
AXIS = unit([-1, 1 / COS])  # to the tip, on the plane
ACROSS = np.array([AXIS[1], -AXIS[0]])


# ------------------------------------------------------------------ distances
def polygon(x, y, corners):
    corners = np.array(corners, float)
    square = np.full(x.shape, np.inf)
    side = np.ones(x.shape)
    for a, b in zip(corners, np.roll(corners, 1, 0)):
        e = b - a
        wx, wy = x - a[0], y - a[1]
        t = np.clip((wx * e[0] + wy * e[1]) / (e @ e), 0, 1)
        square = np.minimum(square, (wx - e[0] * t) ** 2 + (wy - e[1] * t) ** 2)
        over, under, left = y >= a[1], y < b[1], e[0] * wy > e[1] * wx
        side = np.where((over & under & left) | (~over & ~under & ~left), -side, side)
    return side * np.sqrt(square)


def slab(z, low, high):
    return np.maximum(low - z, z - high)


def dome(outline, z, low, base, rise, shoulder):
    """A shell: a wall along the outline, then a round shoulder up to its top"""
    k = np.clip(-outline / shoulder, 0, 1)
    top = base + rise * np.sqrt(np.clip(1 - (1 - k) ** 2, 0, 1))
    return np.maximum(np.maximum(outline, low - z), (z - top) * 0.62)


def tube(p, points, radius):
    reach = []
    for a, b in zip(points, points[1:]):
        a, e = np.array(a, float), np.array(b, float) - np.array(a, float)
        t = np.clip(((p - a) @ e) / (e @ e), 0, 1)
        reach.append(np.linalg.norm(p - a - t[:, None] * e, axis=1) - radius)
    return np.minimum.reduce(reach)


def curve(a, b, c, d, points=14):
    t = np.linspace(0, 1, points)[:, None]
    a, b, c, d = (np.array(q, float) for q in (a, b, c, d))
    return (1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t * t * c + t**3 * d


# ------------------------------------------------------------------ the two bodies
ARROW = [(0, 0.93), (0.68, -0.585), (0, -0.36), (-0.68, -0.585)]
PLATE = [(0, 0.93), (0.335, 0.12), (0.31, -0.20), (0.17, -0.33), (-0.17, -0.33), (-0.31, -0.20), (-0.335, 0.12)]
ROUND = 0.07


def places(p):
    """Across and along the arrow as it is seen (its outline), then as it lies on the plane, and the height"""
    x, y = p[:, 0], p[:, 1] * COS
    return (x + y) / 2**0.5, (y - x) / 2**0.5, p[:, :2] @ ACROSS, p[:, :2] @ AXIS, p[:, 2]


def around(p, centre, axis):
    """Along an axis through a point, and how far from it"""
    q = p - np.array(centre)
    along = q @ axis
    return q, along, np.linalg.norm(q - along[:, None] * axis, axis=1)


def glados(p):
    across, along, u, v, z = places(p)
    p = np.stack([u, v, z], 1)
    arrow = polygon(across, along, ARROW) - ROUND
    plate = polygon(across, along, PLATE) - ROUND
    slot = np.hypot(u, v - np.clip(v, -0.10, 0.30)) - 0.205
    wings = dome(np.maximum(arrow, 0.075 - plate), z, -0.10, -0.02, 0.15, 0.20)
    seam = np.abs(along + 0.30 + 0.25 * np.abs(across)) - 0.011
    gaze = unit([0, -0.10, 1])
    eye, h, r = around(p, [0, 0.10, 0.17], gaze)
    parts = [
        (np.maximum(arrow + 0.055, slab(z, -0.20, 0.03)), DARK),
        (np.maximum(wings, -seam), SHELL),
        (np.maximum(dome(plate, z, -0.06, 0.06, 0.25, 0.30), -slot), SHELL),
        (np.maximum(plate + 0.05, slab(z, -0.05, 0.13)), DARK),
        # The long frame of her eye, the eye in it and the small lamp
        (np.maximum(np.maximum(slot - 0.004, -slot - 0.045), slab(z, 0, 0.325)), METAL),
        (np.maximum(r - 0.150, np.abs(h - 0.02) - 0.13), DARK),
        (np.linalg.norm(eye - gaze * 0.075, axis=1) - 0.128, AMBER),
        (np.linalg.norm(p - np.array([0, -0.135, 0.20]), axis=1) - 0.038, LAMP),
        (np.maximum(np.hypot(u, z - 0.02) - 0.115, slab(v, -0.47, -0.30)), DARK),
    ]
    for s in (-1, 1):
        clip = polygon(u * s, v, [(0.16, -0.37), (0.29, -0.33), (0.33, -0.41), (0.20, -0.45)]) - 0.015
        parts.append((np.maximum(clip, slab(z, -0.10, 0.07)), METAL))
        cable = curve([s * 0.06, -0.36, 0], [s * 0.07, -0.62, 0.20], [s * 0.36, -0.70, 0.26], [s * 0.43, -0.40, 0.04])
        parts.append((tube(p, cable, 0.036), DARK))
    parts.append((tube(p, curve([0.02, -0.34, 0.06], [0.03, -0.52, 0.26], [0.25, -0.58, 0.30], [0.32, -0.34, 0.06]), 0.024), CABLE))
    return parts


def wheatley(p):
    across, along, u, v, z = places(p)
    p = np.stack([u, v, z], 1)
    arrow = polygon(across, along, ARROW) - ROUND
    gaze = unit([0, -0.06, 1])
    eye, h, r = around(p, [0, 0.02, -0.06], gaze)
    ball = np.linalg.norm(eye, axis=1) - 0.485
    wings = np.maximum(dome(arrow, z, -0.10, -0.02, 0.17, 0.22), 0.045 - ball)
    seam = np.minimum(np.abs(u) + np.where(v > 0, 0, 9), np.abs(along + 0.33 + 0.2 * np.abs(across))) - 0.011
    collar = np.maximum(np.maximum(ball, -z - 0.10), 0.375 - r)
    face = np.maximum(np.maximum(ball - 0.012, r - 0.345), 0.245 + 0.12 * np.clip(h - 0.33, -0.2, 0.3) - r)
    parts = [
        (np.maximum(arrow + 0.055, slab(z, -0.20, 0.02)), DARK),
        (np.maximum(np.maximum(ball + 0.05, r - 0.44), 0.262 - r), DARK),
        (np.maximum(r - 0.27, slab(h, -0.1, 0.12)), DARK),
        (np.maximum(wings, -seam), SHELL),
        (np.maximum(collar, 0.03 - np.abs(u)), SHELL),
        # The ring of his face, the frame of the eye and the eye
        (np.maximum(face, 0.2 - h), SHELL),
        (np.maximum(np.maximum(r - 0.275, 0.215 - r), slab(h, 0.15, 0.40)), METAL),
        (np.linalg.norm(eye - gaze * 0.215, axis=1) - 0.212, BLUE),
    ]
    for s in (-1, 1):
        bow = [s * 0.44, 0.33, 0.15], [s * 0.53, 0.22, 0.20], [s * 0.63, -0.02, 0.20], [s * 0.67, -0.20, 0.14]
        handle = np.vstack([[[s * 0.33, 0.33, 0.08]], curve(*bow, 7), [[s * 0.60, -0.30, 0.06]]])
        parts.append((tube(p, handle, 0.025), METAL))
        parts.append((tube(p, curve(*bow, 13)[3:10], 0.043), DARK))
    return parts


# ------------------------------------------------------------------ the drawing
# From which light on a tone holds; the first is the shadow
TONES = {
    SHELL: ["#8f95a5", (0, "#b4b9c6"), (0.50, "#d9dce3"), (0.74, "#f5f6f8")],
    DARK: ["#17181c", (0.45, "#2a2c33"), (0.86, "#4b4f5a")],
    METAL: ["#24262c", (0.35, "#4a4e59"), (0.80, "#8d93a2")],
    CABLE: ["#a85a06", (0.3, "#f08a12"), (0.85, "#ffb648")],
    LAMP: ["#d3221c", (0.7, "#ff5a4a")],
}
# An eye shines by itself, in rings
RINGS = {
    AMBER: ["#b85f06", (0.62, "#f39a12"), (0.86, "#ffc234"), (0.965, "#ffe79a")],
    BLUE: ["#143a86", (0.60, "#1f6fd6"), (0.80, "#45a5f5"), (0.93, "#a5e0ff"), (0.985, "#f2fcff")],
}
LINE, AROUND, SHADE = "#1b1d22", "#ffffff", "#0b0d10"


def rgb(colour):
    return np.array([int(colour[i : i + 2], 16) for i in (1, 3, 5)], float)


def march(body, start, way, far, steps, begin=0.0):
    """Goes from each start along the way until it meets the body: how far, and whether it did"""
    t = np.full(len(start), begin)
    going, met = np.ones(len(start), bool), np.zeros(len(start), bool)
    for _ in range(steps):
        i = np.flatnonzero(going)
        if not len(i):
            break
        d = np.minimum.reduce([part for part, _ in body(start[i] + t[i, None] * way)])
        t[i] += np.maximum(d * 0.7, 4e-4)
        met[i] = d < 1.2e-3
        going[i] = ~(met[i] | (t[i] > far))
    return t, met


def grown(mask, radius):
    size = len(mask)
    y, x = np.ogrid[-(size // 2) : size - size // 2, -(size // 2) : size - size // 2]
    disc = np.fft.rfft2(np.fft.ifftshift((x * x + y * y <= radius * radius).astype(float)))
    return np.fft.irfft2(np.fft.rfft2(mask.astype(float)) * disc, mask.shape) > 0.5


def draw(body, tip, size=DRAWN):
    """The picture of a body whose tip is seen at `tip`"""
    step = (np.arange(size) + 0.5) / size * WIDTH - WIDTH / 16
    x, y = (a.ravel() for a in np.meshgrid(tip[0] + step, tip[1] - step))
    start = np.stack([x, y * COS, y * SIN], 1) - VIEW * 2
    depth, met = march(body, start, VIEW, 4, 160)
    seen = np.flatnonzero(met)
    p = start[seen] + depth[seen, None] * VIEW

    parts = body(p)
    part = np.stack([d for d, _ in parts]).argmin(0)
    made_of = np.array([m for _, m in parts])[part]
    nearest = lambda q: np.minimum.reduce([d for d, _ in body(q)])
    normal = np.stack([nearest(p + e) - nearest(p - e) for e in 2e-3 * np.eye(3)], 1)
    normal /= np.linalg.norm(normal, axis=1)[:, None] + 1e-9
    _, shadowed = march(body, p + normal * 0.012, LIGHT, 1.2, 60, 0.004)

    light = np.where(shadowed, -1, normal @ LIGHT)
    towards = normal @ unit([0, -0.25, 1])
    colour = np.zeros((len(p), 3))
    for tones, by in ((TONES, light), (RINGS, towards)):
        for m, (shadow, *steps) in tones.items():
            colour[made_of == m] = rgb(shadow)
            for least, tone in steps:
                colour[(made_of == m) & (by > least)] = rgb(tone)

    picture = np.zeros((size * size, 4))
    picture[seen, :3], picture[seen, 3] = colour, 255
    picture = picture.reshape(size, size, 4)

    # A line where one part ends and another begins, or one stands in front of another
    ids, far = np.zeros(size * size, int), np.full(size * size, 9.0)
    ids[seen], far[seen] = part + 1, depth[seen]
    ids, far = ids.reshape(size, size), far.reshape(size, size)
    edge = np.zeros(ids.shape, bool)
    for axis in (0, 1):
        edge |= (np.roll(ids, 1, axis) != ids) | (np.abs(np.roll(far, 1, axis) - far) > 0.035)
    solid = ids > 0
    unit_line = size / WIDTH
    line = grown(edge, unit_line * 0.0056) & grown(solid, unit_line * 0.0086)
    white = grown(solid, unit_line * 0.0356) & ~(solid | line)
    # A breath of shadow outside the white line, so it is also seen on white
    shade = grown(solid, unit_line * 0.0486) & ~(solid | line | white)
    for mask, tone, alpha in ((line, LINE, 255), (white, AROUND, 255), (shade, SHADE, 60)):
        picture[mask] = [*rgb(tone), alpha]
    return Image.fromarray(picture.astype(np.uint8), "RGBA")


if __name__ == "__main__":
    into = Path(sys.argv[1])
    for body, tip in ((glados, (-0.691, 0.779)), (wheatley, (-0.691, 0.726))):
        draw(body, tip).resize((KEPT, KEPT), Image.LANCZOS).save(into / f"{body.__name__}.png", optimize=True)
