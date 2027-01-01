"""Bakes the NeoRaven victory shaders and flat marks into images Roblox can load.

usage: python -I make_assets.py <output dir>
Sky faces use the Roblox mapping measured in Rivals: +X is SkyboxLf, -X is SkyboxRt, -Z is SkyboxFt.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

OUT = sys.argv[1]
SIZE = 512

# face -> (forward, image right, image up)
FACES = {
    "Ft": ((0, 0, -1), (1, 0, 0), (0, 1, 0)),
    "Bk": ((0, 0, 1), (-1, 0, 0), (0, 1, 0)),
    "Lf": ((1, 0, 0), (0, 0, 1), (0, 1, 0)),
    "Rt": ((-1, 0, 0), (0, 0, -1), (0, 1, 0)),
    "Up": ((0, 1, 0), (0, 0, -1), (1, 0, 0)),
    "Dn": ((0, -1, 0), (0, 0, -1), (-1, 0, 0)),
}


def rays(face, size):
    f, r, u = (np.array(v, float) for v in FACES[face])
    t = (np.arange(size) + 0.5) / size * 2 - 1
    x, y = np.meshgrid(t, -t)
    d = f + x[..., None] * r + y[..., None] * u
    return d / np.linalg.norm(d, axis=-1, keepdims=True)


def rgb(value):
    return np.array([(value >> 16) & 255, (value >> 8) & 255, value & 255], float) / 255


def mix(a, b, t):
    return rgb(a) + (rgb(b) - rgb(a)) * t


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- champions sky (onyx_champions_sky.fsh)

def fract(x):
    return x - np.floor(x)


def hash2(px, py):
    qx, qy, qz = fract(px * .1031), fract(py * .11369), fract(px * .13787)
    dot = qx * (qy + 19.19) + qy * (qz + 19.19) + qz * (qx + 19.19)
    qx, qy, qz = qx + dot, qy + dot, qz + dot
    return fract((qx + qy) * qz)


def noise(px, py):
    ix, iy = np.floor(px), np.floor(py)
    fx, fy = px - ix, py - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    low = hash2(ix, iy) * (1 - fx) + hash2(ix + 1, iy) * fx
    high = hash2(ix, iy + 1) * (1 - fx) + hash2(ix + 1, iy + 1) * fx
    return low * (1 - fy) + high * fy


def clouds(px, py):
    def turn(x, y):
        return 1.68 * x - 1.22 * y, 1.22 * x + 1.68 * y
    n = .54 * noise(px, py)
    px, py = turn(px, py)
    n = n + .26 * noise(px, py)
    px, py = turn(px, py)
    return n + .14 * noise(px, py) + .06 * noise(*turn(px, py))


def champions(d, time=3.0):
    x, y, z = d[..., 0], d[..., 1], d[..., 2]
    px, py = x / (1 + np.maximum(-.5, y)), z / (1 + np.maximum(-.5, y))
    dx, dy = .08 * time, -.06 * time
    haze = clouds(px * 3.8 + dx, py * 3.8 + dy)
    k = 8 + 2 * haze
    silk = clouds(px * k + haze * 2.6 - dx, py * k + haze * 2.6 - dy)
    height = np.maximum(0, y)
    pulse = (.5 + .5 * np.cos(12 * height - 4.7 * time + 4 * haze)) ** 6
    veins = smoothstep(.46, .82, silk + .28 * (haze - .5))
    heat = .09 + .48 * haze + veins * (.42 + .58 * pulse) + .24 * pulse + .21 * (1 - height)
    shade = np.array([.065, .013, .012]) + (np.array([.295, .086, .018]) - np.array([.065, .013, .012])) * (heat * heat)[..., None]
    shade += np.array([.59, .41, .095]) * smoothstep(.92, 1.65, heat)[..., None]
    # the game's gold grade also covers the sky here, so divide it out beforehand
    return np.clip(shade / (np.array([213, 163, 131]) / 255), 0, 1)


# ---------------------------------------------------------------- eclipse sky (EclipseSky.java)

TILT = math.radians(51)
EDGE = .82


def dome_colors(angle):
    rim = mix(0xff1829, 0xff9b79, .18)
    red = rgb(0xf70b24)
    e = EDGE
    stops = [0, e * .55, e * .8, e * .95, e, e + .012, e + .09, 1.62, 2.3, math.pi]
    colors = [rgb(0x030207), rgb(0x0c0106), rgb(0x300109), rgb(0x72000b), rgb(0xa10010),
              rim, red, rgb(0xca0419), rgb(0x97031a), rgb(0x590118)]
    return np.stack([np.interp(angle, stops, [c[i] for c in colors]) for i in range(3)], axis=-1)


def to_local(d):
    """world ray -> dome space; the dome axis (local +Z) sits 51 degrees above +Z in the world."""
    y, z = d[..., 1], d[..., 2]
    c, s = math.cos(TILT), math.sin(TILT)
    return d[..., 0], c * y - s * z, s * y + c * z


def to_world(x, y, z):
    c, s = math.cos(TILT), math.sin(TILT)
    return np.array([x, c * y + s * z, -s * y + c * z])


def fragments():
    rnd = np.random.default_rng(176)
    quads = []
    for _ in range(1380):
        angle = rnd.random() * 2 * math.pi
        offset = rnd.normal() * .047 + .075
        speed = .052 + rnd.random() * .045
        spin = rnd.random() * 1.5 - .75
        size = .0015 + .017 * rnd.random() ** 6
        aspect = .36 + rnd.random() * .55
        shade = mix(0x180511, 0x8b0616, rnd.random())
        time = 6.0
        a = angle + time * speed
        dist = EDGE + offset + .023 * math.sin(a * 3 + time * .18)
        x, y, z = math.cos(a) * math.sin(dist), math.sin(a) * math.sin(dist), math.cos(dist)
        tilt = angle * 7 + time * spin
        u, v = math.cos(tilt) * size, math.sin(tilt) * size
        dx, dy = -v * aspect, u * aspect
        depth = size * (.52 + .29 * math.sin(tilt))
        quads.append(([(x - u, y - v, z), (x + dx, y + dy, z), (x + u, y + v, z), (x - dx, y - dy, z)], shade, .86))
        quads.append(([(x - u, y - v, z), (x - dx, y - dy, z), (x - dx - depth, y - dy - depth, z),
                       (x - u - depth, y - v - depth, z)], rgb(0x16050e), .91))
        quads.append(([(x - dx, y - dy, z), (x + u, y + v, z), (x + u - depth, y + v - depth, z),
                       (x - dx - depth, y - dy - depth, z)], rgb(0x4a0611), .9))
    return [([to_world(*p) for p in pts], color, alpha) for pts, color, alpha in quads]


def eclipse_face(face, rocks):
    big = SIZE * 2
    lx, ly, lz = to_local(rays(face, big))
    image = Image.fromarray((dome_colors(np.arccos(np.clip(lz, -1, 1))) * 255).astype(np.uint8), "RGB")
    draw = ImageDraw.Draw(image, "RGBA")
    f, r, u = (np.array(v, float) for v in FACES[face])
    for points, color, alpha in rocks:
        if any(p.dot(f) < .35 for p in points):
            continue
        screen = [((p.dot(r) / p.dot(f) + 1) / 2 * big, (1 - p.dot(u) / p.dot(f)) / 2 * big) for p in points]
        draw.polygon(screen, fill=tuple(int(c * 255) for c in color) + (int(alpha * 255),))
    return image.resize((SIZE, SIZE), Image.LANCZOS)


# ---------------------------------------------------------------- flat art

CHEVRON = [(-.62, .76), (-.62, .44), (-.18, .0), (.18, .0), (.62, .44), (.62, .76), (0, .16)]
CROWN = [(-.62, .76), (-.62, .44), (-.18, 0), (.13, 0)]
GEM = [(.05, .27), (.22, .1), (.48, .36), (.48, .69)]


def mark_shapes():
    for side in range(4):
        a = math.radians(90 * side)
        for poly in ([CROWN, GEM] if side == 0 else [CHEVRON]):
            yield [(x * math.cos(a) - (y + .26) * math.sin(a), x * math.sin(a) + (y + .26) * math.cos(a)) for x, y in poly]


def draw_mark(image, scale, fill, halo, line, widths):
    """scale = pixels per mark unit, centred on the image"""
    draw = ImageDraw.Draw(image, "RGBA")
    c = image.width / 2
    polys = [[(c + x * scale, c - y * scale) for x, y in poly] for poly in mark_shapes()]
    for poly in polys:
        draw.polygon(poly, fill=fill)
    for poly in polys:
        draw.line(poly + [poly[0]], fill=halo, width=widths[0], joint="curve")
    for poly in polys:
        draw.line(poly + [poly[0]], fill=line, width=widths[1], joint="curve")


def radial(size):
    t = (np.arange(size) + 0.5) / size * 2 - 1
    x, y = np.meshgrid(t, t)
    return np.hypot(x, y)


def rgba(color, alpha):
    image = np.zeros(alpha.shape + (4,))
    image[..., :3] = color
    image[..., 3] = np.clip(alpha, 0, 1)
    return Image.fromarray((image * 255).astype(np.uint8), "RGBA")


def floor():
    size, reach = 1024, 1.24
    r = radial(size) * reach
    color = mix(0x3a170b, 0x10070f, np.clip(r, 0, 1)[..., None])
    alpha = np.where(r <= 1, 1 - .04 * r, 0.0)
    gold = rgb(0xffc54a)

    def add(mask, weight):
        nonlocal color, alpha
        w = np.where(mask, weight, 0)[..., None]
        color = color * (1 - w) + gold * w
        alpha = np.maximum(alpha, w[..., 0])

    add((r >= .988) & (r <= 1.004), 1.0)
    add((r >= .88) & (r < .988), np.clip((r - .88) / .115, 0, 1) * .16)
    add((r > 1.004) & (r <= reach), np.clip(1 - (r - 1) / .24, 0, 1) * .22)
    image = rgba(color, alpha)
    scale = size / 2 / reach * (2.05 / 4.05)
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    draw_mark(layer, scale, (163, 84, 15, 170), (255, 114, 6, 90), (255, 202, 68, 235), (12, 4))
    image.alpha_composite(layer)
    return image


def mark(fill, halo, line):
    image = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    draw_mark(image, 220, fill, halo, line, (18, 6))
    return image


def main():
    os.makedirs(OUT, exist_ok=True)
    rocks = fragments()
    for face in FACES:
        Image.fromarray((champions(rays(face, SIZE)) * 255).astype(np.uint8), "RGB").save(os.path.join(OUT, f"sky_gold_{face}.png"))
        eclipse_face(face, rocks).save(os.path.join(OUT, f"sky_eclipse_{face}.png"))
    floor().save(os.path.join(OUT, "floor.png"))
    white = np.ones(3)
    rgba(white, 1 - radial(256)).save(os.path.join(OUT, "glow.png"))
    rgba(white, .12 + .88 * np.clip(radial(512) / 1.45, 0, 1)).save(os.path.join(OUT, "vignette.png"))
    mark((255, 179, 8, 255), (255, 114, 6, 110), (255, 236, 147, 255)).save(os.path.join(OUT, "mark.png"))


main()
