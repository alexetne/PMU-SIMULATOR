"""Run in Blender --background --python. No downloads or external packages."""
from pathlib import Path
from math import pi, sin, cos, atan2
import struct
import zlib

import bpy
import numpy as np
from mathutils import Vector

ASSETS = Path(__file__).resolve().parents[1] / "game/assets"
MODELS = ASSETS / "models"
TEXTURES = ASSETS / "textures"
for directory in (MODELS, TEXTURES):
    directory.mkdir(exist_ok=True, parents=True)


def png(name, rgb):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    height, width, _ = rgb.shape
    pixels = b"".join(b"\0" + row.tobytes() for row in rgb.clip(0, 255).astype("uint8"))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    (TEXTURES / (name + ".png")).write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(pixels, 9)) + chunk(b"IEND", b""))


def finishes():
    rng = np.random.default_rng(1907)
    size = 1024
    y, x = np.indices((size, size))

    def noise(nx, ny):
        # Periodic bilinear lattice noise.
        a = rng.normal(size=(ny, nx))
        u, v = x * nx / size, y * ny / size
        i, j = u.astype(int), v.astype(int)
        fu, fv = u - i, v - j
        return sum(a[(j + dy) % ny, (i + dx) % nx] * wx * wy
                   for dx, wx in enumerate((1 - fu, fu))
                   for dy, wy in enumerate((1 - fv, fv)))

    grain = rng.normal(size=x.shape)
    patina = 4 * noise(6, 6) + 2.5 * noise(30, 30) + noise(120, 120)
    png("aged_plaster", [232, 224, 207] + (patina + 2 * grain + 3 * noise(14, 2))[..., None])
    png("facade_stucco", [232, 224, 211] + (patina + 6 * grain + 5 * noise(256, 256))[..., None])
    row = y // 64
    u = (x + (row * 173) % 512) % 1024
    seams = np.minimum(np.minimum(u % 512, 511 - u % 512), np.minimum(y % 64, 63 - y % 64))
    boards = rng.normal(0, 9, (16, 2))[row, u // 512]
    fibre = np.sin(y * pi / 4 + 2 * noise(6, 20) + noise(12, 12))
    oak = grain * 2 + fibre * 4 + boards + 6 * noise(9, 280) + 3 * noise(3, 60)
    oak += np.select([seams == 0, seams == 1], [-53, 12], 0)
    png("oak_floor", [171, 116, 72] + oak[..., None])
    for name, palette, w, h, radius in [
            ("terracotta", [[188, 123, 88], [167, 95, 67]], 128, 128, 6),
            ("checkerboard", [[235, 219, 186], [63, 66, 65]], 128, 128, 5),
            ("cobblestone", [[150, 143, 132], [134, 133, 129]], 128, 64, 15)]:
        stone = name == "cobblestone"
        row = y // h
        offset = x + (row % 2 * 64 if stone else 0)
        col = (offset // w) % 8
        shape = (size // h, size // w)
        index = (col + row) % 2 if not stone else rng.integers(2, size=shape)[row, col]
        base = np.array(palette)[index]
        dx = np.abs(offset % w - (w - 1) / 2) - w / 2 + radius
        dy = np.abs(y % h - (h - 1) / 2) - h / 2 + radius
        edge = radius - np.hypot(dx.clip(0), dy.clip(0))
        if stone:
            edge += noise(110, 110) * 1.4
        light = rng.normal(0, 7, shape)[row, col] + patina + 3 * grain
        light += np.where(edge < radius, np.sign(h / 2 - y % h) * 13, 0)
        grout = [88, 82, 73] if stone else [137, 118, 100]
        png(name, np.where((edge < 2)[..., None], grout + (grain * 4)[..., None], base + light[..., None]))


# Hand-drawn sign alphabet. Digit pairs are pen coordinates on a 6 x 8 grid.
GLYPHS = {
    "L": "000868", "E": "60000868 0454", "D": "00084866624000",
    "R": "08005061635404 3468", "C": "601001071868", "O": "105061675818070110",
    "M": "0800346068", "P": "08005061635404", "T": "0060 3038",
    "I": "1050 3038 1858", "A": "083068 1555", "F": "080060 0454",
    "B": "08005061634404 4465675808", "S": "60100103145465675808",
    ".": "3738", "•": "3335 243444", "—": "0464", "É": "60000868 0454",
}


def enamel_sign():
    pixels = np.full((256, 2048, 3), [102, 32, 42], dtype=np.uint8)
    gold, ivory = [225, 175, 93], [255, 238, 193]
    for inset, thickness in [(7, 5), (18, 2)]:
        for image in (pixels, pixels[::-1, ::-1]):
            image[inset:inset + thickness, inset:-inset] = gold
            image[inset:-inset, inset:inset + thickness] = gold

    def stroke(a, b, weight, color):
        x1, y1 = a
        dx, dy = b[0] - x1, b[1] - y1
        left, top = int(min(x1, b[0]) - weight), int(min(y1, b[1]) - weight)
        tile = pixels[top:int(max(y1, b[1]) + weight + 2), left:int(max(x1, b[0]) + weight + 2)]
        y, x = np.indices(tile.shape[:2])
        x, y = x + left - x1, y + top - y1
        t = ((x * dx + y * dy) / max(1, dx * dx + dy * dy)).clip(0, 1)
        tile[(x - dx * t)**2 + (y - dy * t)**2 <= weight**2] = color

    def lettering(line, size, pitch, top, color):
        for i, char in enumerate(line):
            x = pixels.shape[1] / 2 + (i - (len(line) - 1) / 2) * pitch - size * 3
            for path in GLYPHS.get(char, "").split():
                points = [(x + int(u) * size, top + int(v) * size) for u, v in zip(path[::2], path[1::2])]
                for a, b in zip(points, points[1:]):
                    stroke(a, b, size * .59, color)
            if char == "É":
                stroke((x + size * 3, top - 10), (x + size * 5, top - 17), 3, color)

    lettering("LE DER. COMPTOIR", 14, 119, 41, ivory)
    lettering("CAFÉ • TABAC • PRESSE", 5, 58, 181, gold)
    for s in (-1, 1):
        stroke((1024 + s * 640, 201), (1024 + s * 944, 201), 2, gold)
    png("enseigne_comptoir", pixels)

    # Original screen-print for the dining room, with the same sign painter's hand.
    pixels = np.full((1024, 768, 3), ivory, dtype=np.uint8)
    y, x = np.indices(pixels.shape[:2])
    pixels[:] = [231, 167, 107]
    pixels[(x - 479)**2 + (y - 320)**2 < 163**2] = [255, 227, 155]
    for phase, level, tint in [(0, 400, [174, 87, 67]), (3, 485, [97, 105, 85]),
                               (1, 551, [43, 74, 69])]:
        pixels[y > level + 54 * np.sin(.009*x + phase)] = tint
    pixels[y > 611] = [84, 150, 152]
    for i in range(34):
        left = (i*191) % 700
        top = 624 + (i*31) % 201
        pixels[top:top+4, left:left+19+i%6*15] = [212, 192, 139]
    for i in range(7):
        left, top = 88 + 85*i, 560 - (i*23)%82
        pixels[top:611, left:left+76] = [239, 191, 131]
        pixels[(y < top) & (y >= top-44+abs(x-left-38))] = [143, 57, 48]
        for j in range(2):
            pixels[top+9:top+39, left+13+j*35:left+26+j*35] = [39, 68, 64]
    for cx, h in [(58, 244), (117, 201), (657, 274), (705, 355)]:
        pixels[((x-cx)/24)**2 + ((y-611+h/2)/(h/2))**2 <= 1] = [26, 59, 54]
    pixels[842:] = [26, 59, 54]
    lettering("LOIRETTE", 10, 85, 880, ivory)
    pixels[(x < 27) | (x >= 741) | (y < 27) | (y >= 997)] = ivory
    png("affiche_loirette", pixels)


bpy.ops.wm.read_factory_settings(use_empty=True)
finishes()
enamel_sign()
materials = {}


def material(name, hex_rgb, metallic=0, roughness=.52, glow=0):
    m = bpy.data.materials.new(name)
    m.use_backface_culling = True
    if m.node_tree is None:
        m.use_nodes = True
    shader = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    rgba = tuple((int(hex_rgb[i:i+2], 16) / 255)**2.2 for i in (0, 2, 4)) + (1,)
    m.diffuse_color = rgba
    for names, value in [(("Base Color",), rgba), (("Roughness",), roughness),
                         (("Metallic",), metallic), (("Emission Color", "Emission"), rgba),
                         (("Emission Strength",), glow)]:
        for key in names:
            socket = shader.inputs.get(key)
            if socket is not None:
                socket.default_value = value
                break
    materials[name] = m


for key, color in dict(oak="AF6E3A", nut="593527", honey="D79758", wine="8B283B",
                       faded="A45651", cream="F4E4C0", ink="23292B", green="27554A",
                       slate="30403D", azure="56808C", paper="F9F1DF", skin="CC865D",
                       denim="355069", hair="503328", amber="C25B26", foam="F8D888").items():
    material(key, color)
material("brass", "E1A956", .72, .29)
material("zinc", "ABB7B7", .63, .28)
material("porcelain", "FFF8E9", .03, .19)
material("glass", "A9D6D1", .28, .14)
material("opal", "FFDA91", glow=1.6)


# Positions below use (right, forward, up). glTF maps Blender -Y to +Z.
def pos(x, f, z):
    return Vector((x, -f, z))


def finish(mat, bevel=0):
    ob = bpy.context.object
    ob.data.materials.append(materials[mat])
    if bevel:
        mod = ob.modifiers.new("Roundover", 'BEVEL')
        mod.width = bevel
        mod.segments = 2
        mod.harden_normals = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return ob


def box(mat, x, f, z, w, d, h, bevel=.009):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos(x, f, z))
    bpy.context.object.dimensions = (w, d, h)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(mat, min(bevel, min(w, d, h) * .32))


def disc(mat, x, f, z, r, h, top=None, n=24):
    bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=r, radius2=top if top is not None else r,
                                    depth=h, location=pos(x, f, z))
    return finish(mat, min(.003, h * .2, r * .1))


def rod(mat, a, b, r, n=12):
    a, b = pos(*a), pos(*b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=n, radius=r, depth=(b-a).length, location=(a+b)/2)
    ob = finish(mat)
    ob.rotation_euler = (b-a).to_track_quat('Z', 'Y').to_euler()
    return ob


def oval(mat, x, f, z, w, d, h):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=1, location=pos(x, f, z))
    ob = finish(mat)
    ob.scale = (w/2, d/2, h/2)
    return ob


def ring(mat, x, f, z, r, tube, vertical=False):
    bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=tube, major_segments=32,
                                    minor_segments=8, location=pos(x, f, z))
    ob = finish(mat)
    if vertical:
        ob.rotation_euler.x = pi / 2
    return ob


def export(name):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.join()
    ob = bpy.context.object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    coords = np.array([v.co[:] for v in ob.data.vertices])
    center = (coords.max(axis=0) + coords.min(axis=0)) / 2
    center[2] = coords[:, 2].min()
    for v in ob.data.vertices:
        v.co -= Vector(center)
    ob.name = ob.data.name = name
    bpy.ops.export_scene.gltf(filepath=str(MODELS / (name + ".glb")), export_format='GLB',
                              export_yup=True, export_animations=False, export_texcoords=False)
    bpy.ops.object.delete()
    print("Built", name, np.round(np.ptp(coords, axis=0), 3))


SIDES = (-1, 1)
for terrace in (False, True):
    for s in SIDES:
        rod("ink", (s*.29, 0, .025), (0, 0, .11), .025)
        rod("ink", (0, s*.29, .025), (0, 0, .11), .025)
    disc("ink", 0, 0, .395, .055, .65, .038)
    for z, r in [(.14, .075), (.6, .057), (.7, .17)]:
        disc("brass", 0, 0, z, r, .03)
    disc("green" if terrace else "nut", 0, 0, .735, .437, .05, n=48)
    ring("brass", 0, 0, .753, .431, .009)
    disc("cream" if terrace else "oak", 0, 0, .76, .425, .014, n=48)
    ring("green" if terrace else "nut", 0, 0, .766, .386, .003)
    export("terrace_table" if terrace else "bistro_table")

for s in SIDES:
    for t in SIDES:
        rod("nut", (s*.176, t*.175, .007), (s*.14, t*.14, .45), .021)
    rod("nut", (s*.14, -.14, .45), (s*.174, -.19, .875), .02)
    rod("oak", (.143*s, -.15, .55), (-.143*s, -.18, .8), .014)
ring("nut", 0, 0, .22, .219, .013)
disc("nut", 0, 0, .445, .224, .05, n=32)
disc("honey", 0, 0, .474, .202, .012, n=32)
box("oak", 0, -.19, .844, .393, .052, .085, .02)
for i in range(-7, 8):
    length = (.19**2 - (i*.024)**2)**.5
    rod("oak", (-length, i*.024, .48), (length, i*.024, .48), .003, 6)
export("bistro_chair")


def bottle(x, f, z, mat):
    disc(mat, x, f, z+.078, .041, .156, n=12)
    disc(mat, x, f, z+.17, .041, .033, .018, 12)
    disc(mat, x, f, z+.214, .017, .06, n=12)
    disc("brass", x, f, z+.245, .02, .014, n=12)
    disc("cream", x, f, z+.09, .042, .068, n=12)


for model in ("shelf_unit", "tobacco_cabinet", "fridge_pro"):
    cold = model == "fridge_pro"
    closed = model == "tobacco_cabinet"
    trim, body = ("zinc", "ink") if cold else ("oak", "nut")
    box(body, 0, -.2, .91, .94, .05, 1.82)
    for s in SIDES:
        box(body, s*.46, 0, .91, .045, .44, 1.82)
    box(body, 0, 0, .105, .93, .44, .21)
    box(trim, 0, 0, 1.788, .985, .46, .09)
    if closed:
        for i in range(5):
            for s in SIDES:
                z = .36 + i*.304
                box("oak", s*.22, .18, z, .426, .08, .289)
                box("nut", s*.22, .222, z, .36, .012, .222)
                box("brass", s*.22, .235, z, .115, .022, .047)
                box("cream", s*.22, .248, z, .089, .004, .024)
    else:
        for row in range(4):
            z = .22 + row*.38
            box(trim, 0, 0, z, .89, .412, .036)
            for i in range(6 if cold else 4):
                bottle(-.365 + .14*i, .093, z+.018, ("green", "amber", "wine")[(row+i//2)%3])
            if not cold:
                for i in range(3):
                    box(("cream", "wine", "honey")[i], .15+i*.105, .04, z+.142, .097, .18, .248)
        if cold:
            for x in (-.424, 0, .424):
                box("zinc", x, .213, .98, .034, .032, 1.53)
            box("opal", 0, .216, 1.78, .77, .016, .043)
            for i in range(5):
                box("zinc", 0, .223, .05+i*.029, .78, .01, .009)
    export(model)

box("cream", 0, -.034, .695, .478, .402, 1.39, .052)
for z, height in ((.53, .94), (1.193, .359)):
    box("porcelain", 0, .175, z, .46, .08, height, .028)
    box("brass", -.127, .23, z+height*.31, .178, .035, .024)
box("wine", .125, .22, 1.24, .12, .018, .046)
export("fridge_basic")

for new in (False, True):
    body = "green" if new else "nut"
    box(body, 0, -.021, .49, 1.49, .405, .98)
    for x in (-.48, 0, .48):
        box("oak", x, .183, .52, .448, .025, .785)
        box(body if new else "nut", x, .199, .52, .402, .014, .725)
        box("brass" if new else "oak", x, .207, .52, .339, .012, .663)
        box("oak" if new else "nut", x, .215, .52, .32, .012, .644)
    box("zinc" if new else "oak", 0, 0, 1.005, 1.5, .5, .09, .02)
    box("brass" if new else "honey", 0, .245, .988, 1.49, .01, .018)
    rod("brass" if new else "zinc", (-.75, .229, .147), (.75, .229, .147), .018)
    for s in SIDES:
        rod("nut", (s*.64, .18, .146), (s*.64, .23, .146), .023)
    export("counter_renovated" if new else "counter_old")


def gauge(x, f, z):
    rod("brass", (x, f, z), (x, f+.015, z), .039, 24)
    rod("cream", (x, f+.015, z), (x, f+.018, z), .032, 24)
    rod("ink", (x, f+.02, z), (x+.016, f+.02, z+.016), .003)


for pro in (False, True):
    body = "green" if pro else "wine"
    box("ink", 0, 0, .029, .445, .4, .058)
    box(body, 0, -.096, .226, .44, .208, .417, .029)
    box(body, 0, .013, .374, .46, .344, .143, .03)
    box("zinc", 0, .186, .369, .413, .012, .094)
    box("brass", 0, .027, .449, .44, .302, .015)
    gauge(0, .195, .37)
    for x in ((-.103, .103) if pro else (0,)):
        disc("zinc", x, .094, .279, .059, .069)
        disc("brass", x, .094, .236, .023, .023)
        rod("ink", (x, .11, .26), (x+.054, .247, .247), .014)
    for s in SIDES:
        for i in range(3):
            rod("opal" if pro else "ink", (s*(.074+i*.04), .19, .37), (s*(.074+i*.04), .203, .37), .011)
    rod("zinc", (-.19, .093, .321), (-.215, .143, .122), .008)
    for i in range(10):
        box("zinc", i*.041-.185, .1, .06, .03, .17, .01)
    export("coffee_machine_pro" if pro else "coffee_machine_basic")

for modern in (False, True):
    box("ink" if modern else "nut", 0, 0, .06, .447, .42, .12, .02)
    box("zinc" if modern else "brass", 0, .213, .062, .176, .02, .024)
    if modern:
        disc("zinc", 0, -.03, .217, .05, .2)
        box("ink", 0, 0, .334, .419, .053, .26, .022).rotation_euler.x = -.3
        box("azure", 0, .028, .343, .387, .01, .223).rotation_euler.x = -.3
        for i in range(3):
            box("glass", -.08, .023+i*.016, .407-i*.05, .164, .006, .018).rotation_euler.x = -.3
    else:
        box("brass", 0, -.083, .221, .392, .224, .272, .037)
        box("nut", 0, -.08, .371, .28, .091, .105)
        for i in range(5):
            box("cream", .05*i-.1, -.027, .375, .042, .018, .063)
        for row in range(3):
            for i in range(8):
                x, f = i*.043-.15, .065+row*.052
                disc("brass", x, f, .16, .008, .08-row*.022)
                disc("ink" if i%2 else "cream", x, f, .204-row*.011, .018, .014, n=12)
        rod("brass", (.207, -.08, .212), (.207, .036, .282), .012)
        oval("nut", .21, .036, .282, .048, .048, .048)
    export("cash_register_modern" if modern else "cash_register_vintage")

disc("ink", 0, 0, .018, .14, .036)
disc("brass", 0, 0, .221, .059, .4, .048)
rod("brass", (-.19, 0, .402), (.19, 0, .402), .045)
for s in SIDES:
    x = s*.122
    rod("zinc", (x, 0, .396), (x, .133, .396), .023)
    disc("zinc", x, .133, .36, .016, .079)
    disc("nut", x, .104, .46, .011, .117)
    oval("wine" if s == 1 else "green", x, .105, .533, .052, .052, .099)
    rod("cream", (x, .043, .404), (x, .053, .404), .042, 24)
export("tap_dispenser")

disc("slate", 0, 0, .285, .168, .57, .197)
disc("zinc", 0, 0, .579, .211, .045, .198)
box("ink", 0, .18, .032, .152, .116, .025)
export("trash_bin")

box("nut", 0, -.174, .65, .465, .06, 1.3)
box("nut", 0, 0, .063, .49, .425, .126)
for i in range(3):
    f, z = .109-.095*i, .147+.364*i
    box("oak", 0, f-.076, z, .46, .201, .04)
    box("paper", 0, f, z+.185, .38, .086, .34)
    box(("wine", "green", "denim")[i], 0, f+.045, z+.314, .35, .005, .045)
    box("azure", -.095, f+.045, z+.215, .148, .005, .119)
    for j in range(6):
        box("ink", .088, f+.045, z+.275-.022*j, .156, .005, .007)
    box("brass", 0, f+.065, z+.077, .465, .026, .085)
export("newspaper_stand")

for s in SIDES:
    for t in SIDES:
        rod("oak", (s*.212, .19*t, .006), (s*.212, 0, .932), .025)
box("slate", 0, .08, .554, .418, .032, .687).rotation_euler.x = -.2
for z in (.22, .889):
    box("oak", 0, (.95-z)*.2, z, .47, .049, .053)
for i in range(5):
    box("cream", -.03, .083+i*.016, .64-i*.079, .241-.017*(i%2), .006, .008)
    box("cream", .146, .083+i*.016, .64-i*.079, .044, .006, .008)
box("cream", 0, .059, .764, .139, .009, .067)
ring("cream", .084, .059, .769, .023, .005, True)
export("chalkboard_sign")

for z, r, h, top in [(.085, .202, .17, .171), (.322, .124, .34, .093),
                     (1.45, .062, 2, .039), (2.47, .07, .117, .195),
                     (3.046, .252, .17, .067)]:
    disc("ink", 0, 0, z, r, h, top, 8)
for z in (.54, 2.384, 3.142):
    disc("brass", 0, 0, z, .088, .042)
disc("opal", 0, 0, 2.74, .151, .454, .202, 8)
for i in range(8):
    c, s = cos(i*pi/4), sin(i*pi/4)
    rod("ink", (.15*c, .15*s, 2.5), (.211*c, .211*s, 2.98), .013)
oval("ink", 0, 0, 3.19, .095, .095, .143)
export("street_lamp")

box("ink", 0, 0, .286, .972, .116, .572, .024)
box("slate", 0, .06, .296, .913, .01, .507)
box("opal", .393, .059, .021, .034, .008, .007)
export("wall_tv")

box("nut", 0, 0, .178, .441, .346, .356)
for s in SIDES:
    for i in range(4):
        box("oak", 0, s*.181, .05+.085*i, .45, .021, .078)
    for t in SIDES:
        box("honey", s*.208, t*.19, .18, .048, .032, .36)
    box("brass", s*.126, 0, .359, .035, .36, .012)
box("paper", 0, .199, .171, .18, .009, .093)
export("delivery_crate")

disc("porcelain", 0, 0, .008, .075, .016, .079)
disc("porcelain", 0, 0, .052, .031, .074, .049)
disc("nut", 0, 0, .089, .044, .002)
ring("porcelain", .052, 0, .056, .021, .006, True)
ring("foam", 0, 0, .09, .04, .002)
export("coffee_cup")
disc("glass", 0, 0, .008, .031, .016)
disc("amber", 0, 0, .076, .031, .124, .042)
disc("foam", 0, 0, .144, .042, .015)
ring("glass", 0, 0, .15, .042, .002)
export("drink_glass")
disc("zinc", 0, 0, .006, .218, .012)
disc("slate", 0, 0, .013, .206, .004)
ring("brass", 0, 0, .015, .212, .008)
export("serving_tray")
disc("oak", 0, 0, .727, .016, 1.354)
box("green", 0, 0, .068, .369, .12, .041)
for i in range(15):
    box("cream", -.168+i*.024, 0, .029, .023, .147, .058)
export("cleaning_mop")

box("porcelain", 0, -.038, .381, .174, .193, .762, .04)
box("porcelain", 0, 0, .789, .483, .413, .167, .045)
oval("glass", 0, .034, .87, .369, .261, .014)
disc("zinc", 0, -.145, .941, .022, .152)
rod("zinc", (0, -.145, 1), (0, .013, 1), .019)
disc("zinc", 0, .013, .986, .018, .042)
export("wc_sink")
disc("porcelain", 0, .072, .165, .14, .33, .168)
oval("porcelain", 0, .072, .316, .393, .49, .225)
oval("glass", 0, .082, .417, .295, .343, .035)
ring("cream", 0, .072, .423, .166, .026).scale.y = 1.21
box("porcelain", 0, -.199, .519, .407, .193, .601, .035)
disc("zinc", .093, -.195, .823, .031, .012)
export("wc_toilet")

for new in (False, True):
    for i in range(25):
        x = (i-12)*.4
        cloth = ("wine" if new else "faded") if i%2 == 0 else ("paper" if new else "cream")
        box(cloth, x, 0, .491, .4, 1.52, .033, .002).rotation_euler.x = atan2(.5, 1.435)
        box(cloth, x, .718, .182, .399, .033, .133, .004)
        oval(cloth, x, .718, .123, .396, .034, .162)
        if new:
            box("brass", x, .737, .198, .4, .009, .018)
    for x in (-4.94, 0, 4.94):
        rod("ink", (x, -.71, .194), (x, .697, .233), .022)
        rod("ink", (x, -.71, .194), (x, -.71, .727), .022)
    export("facade_awning_new" if new else "facade_awning_old")

# Village regular, wool cap, apron and rolled sleeves.
for s in SIDES:
    oval("nut", s*.119, .04, .065, .18, .294, .13)
    rod("denim", (s*.12, 0, .1), (s*.095, 0, .916), .091)
    rod("cream", (s*.199, 0, 1.318), (s*.272, .041, 1.038), .081)
    rod("skin", (s*.274, .043, 1.04), (s*.276, .094, .827), .055)
    oval("skin", s*.277, .096, .795, .113, .118, .177)
    oval("skin", s*.146, .01, 1.576, .073, .065, .105)
    oval("ink", s*.062, .142, 1.597, .021, .023, .031)
    rod("hair", (s*.038, .14, 1.64), (s*.094, .123, 1.648), .01)
    rod("green", (s*.102, .128, 1.193), (s*.127, .05, 1.389), .02)
oval("cream", 0, 0, 1.139, .46, .316, .567)
disc("green", 0, 0, .876, .235, .392, .216).scale.y = .79
box("green", 0, .141, 1.139, .279, .051, .269, .022)
box("wine", 0, .179, .914, .184, .018, .12)
disc("skin", 0, 0, 1.412, .088, .161)
oval("skin", 0, 0, 1.59, .312, .304, .384)
oval("skin", 0, .152, 1.554, .063, .068, .073)
oval("hair", 0, .135, 1.502, .145, .05, .042)
oval("hair", 0, -.064, 1.653, .319, .254, .279)
oval("denim", 0, 0, 1.739, .375, .376, .172)
oval("denim", 0, .119, 1.697, .321, .211, .041)
export("character_stylized")
