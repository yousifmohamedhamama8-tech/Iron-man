#!/usr/bin/env python3
"""Procedural PBR texture and rigged/animated glTF 2.0 (.glb) generator for an
original, Mark 85-inspired powered-armor hero character.

Pure Python 3.12 + Pillow (no numpy / Blender required).
Generates:
  assets/characters/mark85/textures/mark85_albedo.png    (1024x1024)
  assets/characters/mark85/textures/mark85_orm.png       (1024x1024, R=AO G=Rough B=Metal)
  assets/characters/mark85/textures/mark85_normal.png    (1024x1024, tangent space)
  assets/characters/mark85/textures/mark85_emissive.png  (1024x1024)
  assets/characters/mark85/models/mark85.glb             (self-contained glTF 2.0 binary)

Coordinate system (glTF 2.0 standard):
  +Y up, +Z forward (front of suit), +X character's left, feet at Y = 0.0, crown at Y = 1.90 m.
  In Godot the character scene wraps this under VisualRoot rotated 180 deg around Y
  so character faces -Z, right hand is +X, left hand is -X.
"""

from __future__ import annotations

import io
import json
import math
import pathlib
import struct
from typing import Dict, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw, ImageFilter

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
TEX_DIR = REPO_ROOT / "assets" / "characters" / "mark85" / "textures"
MODEL_DIR = REPO_ROOT / "assets" / "characters" / "mark85" / "models"

TEX_SIZE = 1024

Vec3 = Tuple[float, float, float]
Vec2 = Tuple[float, float]
Quat = Tuple[float, float, float, float]  # (x, y, z, w)


# ==============================================================================
# Math helpers
# ==============================================================================

def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_mul(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a: Vec3, fallback: Vec3 = (0.0, 1.0, 0.0)) -> Vec3:
    l = v_len(a)
    if l < 1e-8:
        return fallback
    return (a[0] / l, a[1] / l, a[2] / l)


def q_euler_xyz(rx: float, ry: float, rz: float) -> Quat:
    """Euler angles in radians applied as Rz * Ry * Rx (or XYZ intrinsic)."""
    cx, sx = math.cos(rx * 0.5), math.sin(rx * 0.5)
    cy, sy = math.cos(ry * 0.5), math.sin(ry * 0.5)
    cz, sz = math.cos(rz * 0.5), math.sin(rz * 0.5)
    qx = sx * cy * cz - cx * sy * sz
    qy = cx * sy * cz + sx * cy * sz
    qz = cx * cy * sz - sx * sy * cz
    qw = cx * cy * cz + sx * sy * sz
    l = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
    if l < 1e-8:
        return (0.0, 0.0, 0.0, 1.0)
    return (qx / l, qy / l, qz / l, qw / l)


def q_mul(a: Quat, b: Quat) -> Quat:
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def q_norm(q: Quat) -> Quat:
    l = math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
    if l < 1e-8:
        return (0.0, 0.0, 0.0, 1.0)
    return (q[0] / l, q[1] / l, q[2] / l, q[3] / l)


def clamp01(x: float) -> float:
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def smoothstep(t: float) -> float:
    t = clamp01(t)
    return t * t * (3.0 - 2.0 * t)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def lerp3(a: Vec3, b: Vec3, t: float) -> Vec3:
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


# ==============================================================================
# Texture Atlas Generation (1024 x 1024)
# Quadrants:
#   Top-Left     (0..512,   0..512)   -> UV (0..0.5, 0..0.5):   Metallic Crimson Red Armor
#   Top-Right    (512..1024,0..512)   -> UV (0.5..1, 0..0.5):   Brushed Titanium Gold Armor
#   Bottom-Left  (0..512,   512..1024)-> UV (0..0.5, 0.5..1):   Gunmetal Mechanical Frame & Pistons
#   Bottom-Right (512..1024,512..1024)-> UV (0.5..1, 0.5..1):   Emissive Arc Reactor / Thrusters / Vents
# ==============================================================================

def _hash2(x: int, y: int) -> float:
    n = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def _draw_hex_weave(draw: ImageDraw.ImageDraw, x0: int, y0: int, w: int, h: int, r: int, color, width: int = 1):
    dx = int(r * 1.732)
    dy = int(r * 1.5)
    row = 0
    for y in range(y0 - r, y0 + h + r, max(dy, 8)):
        ox = (dx // 2) if (row % 2 == 1) else 0
        for x in range(x0 - dx + ox, x0 + w + dx, max(dx, 8)):
            pts = []
            for k in range(6):
                a = math.pi / 3.0 * k + math.pi / 6.0
                pts.append((x + r * math.cos(a), y + r * math.sin(a)))
            draw.polygon(pts, outline=color)
        row += 1


def _height_to_normal(height_img: Image.Image, strength: float = 3.2) -> Image.Image:
    w, h = height_img.size
    px = height_img.load()
    out = Image.new("RGB", (w, h), (128, 128, 255))
    opx = out.load()
    for y in range(h):
        ym = y - 1 if y > 0 else 0
        yp = y + 1 if y < h - 1 else h - 1
        for x in range(w):
            xm = x - 1 if x > 0 else 0
            xp = x + 1 if x < w - 1 else w - 1
            dx = (px[xp, y] - px[xm, y]) * (strength / 255.0)
            dy = (px[x, yp] - px[x, ym]) * (strength / 255.0)
            nx = -dx
            ny = dy  # OpenGL/glTF tangent space (+Y up in V)
            nz = 1.0
            inv = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
            opx[x, y] = (
                int(clamp01(nx * inv * 0.5 + 0.5) * 255),
                int(clamp01(ny * inv * 0.5 + 0.5) * 255),
                int(clamp01(nz * inv * 0.5 + 0.5) * 255),
            )
    return out


def generate_textures() -> Dict[str, bytes]:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    S = TEX_SIZE
    H = S // 2

    albedo = Image.new("RGB", (S, S), (45, 48, 56))
    orm = Image.new("RGB", (S, S), (255, 70, 225))  # R=AO, G=Roughness, B=Metallic
    height = Image.new("L", (S, S), 140)
    emissive = Image.new("RGB", (S, S), (0, 0, 0))

    ad = ImageDraw.Draw(albedo)
    od = ImageDraw.Draw(orm)
    hd = ImageDraw.Draw(height)
    ed = ImageDraw.Draw(emissive)

    # --- Q0: Metallic Crimson Red Armor (0..512, 0..512) ---
    ad.rectangle([0, 0, H - 1, H - 1], fill=(172, 20, 26))
    od.rectangle([0, 0, H - 1, H - 1], fill=(248, 62, 226))  # AO=0.97, Rough=0.24, Metal=0.89
    # Subtle micro-gradient panels + anodized edge sheen
    for py in range(0, H, 128):
        for px in range(0, H, 128):
            jitter = int((_hash2(px, py) - 0.5) * 18)
            r = max(130, min(198, 174 + jitter))
            g = max(14, min(32, 20 + jitter // 3))
            b = max(18, min(36, 26 + jitter // 3))
            ad.rectangle([px + 3, py + 3, px + 124, py + 124], fill=(r, g, b))
            rg = max(46, min(80, 58 + jitter // 2))
            od.rectangle([px + 3, py + 3, px + 124, py + 124], fill=(250, rg, 228))
            hd.rectangle([px + 4, py + 4, px + 123, py + 123], fill=165)
            # Edge chamfer highlight
            ad.rectangle([px + 3, py + 3, px + 124, py + 124], outline=(212, 48, 46), width=2)
            hd.rectangle([px + 2, py + 2, px + 125, py + 125], outline=120, width=2)
            # Corner panel rivets
            for rx, ry in [(px + 12, py + 12), (px + 115, py + 12), (px + 12, py + 115), (px + 115, py + 115)]:
                hd.ellipse([rx - 3, ry - 3, rx + 3, ry + 3], fill=215)
                ad.ellipse([rx - 2, ry - 2, rx + 2, ry + 2], fill=(115, 16, 20))
                od.ellipse([rx - 3, ry - 3, rx + 3, ry + 3], fill=(195, 92, 210))
    # Hexagonal nano-weave micro-pattern across crimson armor
    _draw_hex_weave(hd, 0, 0, H, H, 18, 150)
    _draw_hex_weave(ad, 0, 0, H, H, 18, (156, 17, 22))
    # Diagonal tech seam grooves
    for i in range(0, H, 128):
        ad.line([(0, i), (H, i)], fill=(58, 10, 12), width=3)
        od.line([(0, i), (H, i)], fill=(110, 165, 120), width=4)
        hd.line([(0, i), (H, i)], fill=40, width=4)
        ad.line([(i, 0), (i, H)], fill=(58, 10, 12), width=3)
        od.line([(i, 0), (i, H)], fill=(110, 165, 120), width=4)
        hd.line([(i, 0), (i, H)], fill=40, width=4)
    # Recessed angled vents
    for vy in (64, 320):
        for s in range(5):
            yy = vy + s * 9
            ad.rectangle([30, yy, 100, yy + 4], fill=(28, 14, 16))
            od.rectangle([30, yy, 100, yy + 4], fill=(95, 180, 150))
            hd.rectangle([30, yy, 100, yy + 4], fill=20)
            ad.rectangle([286, yy, 356, yy + 4], fill=(28, 14, 16))
            od.rectangle([286, yy, 356, yy + 4], fill=(95, 180, 150))
            hd.rectangle([286, yy, 356, yy + 4], fill=20)
    # Subtle metallic diagonal brushed streaks
    for k in range(0, H, 4):
        shade = int(162 + 8 * math.sin(k * 0.27))
        hd.line([(0, k), (H, k)], fill=min(255, max(0, shade))) if (k % 16 == 0) else None
    # Subtle crimson edge-wear scratches in ORM
    for k in range(42):
        sx = int(_hash2(k, 11) * (H - 40)) + 20
        sy = int(_hash2(k, 37) * (H - 40)) + 20
        ang = _hash2(k, 73) * math.pi
        ln = 10 + int(_hash2(k, 91) * 28)
        ex, ey = sx + int(math.cos(ang) * ln), sy + int(math.sin(ang) * ln)
        od.line([(sx, sy), (ex, ey)], fill=(235, 38, 245), width=1)
        ad.line([(sx, sy), (ex, ey)], fill=(205, 58, 52), width=1)

    # --- Q1: Brushed Titanium Gold Armor (512..1024, 0..512) ---
    ad.rectangle([H, 0, S - 1, H - 1], fill=(224, 174, 62))
    od.rectangle([H, 0, S - 1, H - 1], fill=(248, 52, 242))  # AO=0.97, Rough=0.20, Metal=0.95
    for py in range(0, H, 128):
        for px in range(H, S, 128):
            jitter = int((_hash2(px, py) - 0.5) * 16)
            r = max(195, min(244, 226 + jitter))
            g = max(150, min(198, 176 + jitter))
            b = max(44, min(88, 62 + jitter // 2))
            ad.rectangle([px + 3, py + 3, px + 124, py + 124], fill=(r, g, b))
            rg = max(36, min(68, 48 + jitter // 2))
            od.rectangle([px + 3, py + 3, px + 124, py + 124], fill=(252, rg, 244))
            hd.rectangle([px + 4, py + 4, px + 123, py + 123], fill=170)
            ad.rectangle([px + 3, py + 3, px + 124, py + 124], outline=(248, 208, 102), width=2)
    # Brushed horizontal metal micro-lines
    for y in range(0, H, 2):
        delta = int((_hash2(17, y) - 0.5) * 14)
        col = (max(0, min(255, 222 + delta)), max(0, min(255, 172 + delta)), max(0, min(255, 62 + delta // 2)))
        ad.line([(H, y), (S, y)], fill=col, width=1)
        hd.line([(H, y), (S, y)], fill=max(120, min(200, 162 + delta)), width=1)
    # Fine panel seams & bolts
    for i in range(0, H + 1, 128):
        ad.line([(H, i), (S, i)], fill=(96, 68, 20), width=3)
        od.line([(H, i), (S, i)], fill=(120, 150, 150), width=4)
        hd.line([(H, i), (S, i)], fill=45, width=4)
        if i < H:
            ad.line([(H + i, 0), (H + i, H)], fill=(96, 68, 20), width=3)
            od.line([(H + i, 0), (H + i, H)], fill=(120, 150, 150), width=4)
            hd.line([(H + i, 0), (H + i, H)], fill=45, width=4)
    # Subtle micro-hex weave on gold trim
    _draw_hex_weave(hd, H, 0, H, H, 22, 152)
    # Dark titanium rib lines for Mark 85 gold sections
    for y in range(44, H, 128):
        ad.line([(H + 16, y), (S - 16, y)], fill=(138, 102, 30), width=2)
        hd.line([(H + 16, y), (S - 16, y)], fill=92, width=2)
    # Rivet highlights
    for py in range(0, H, 128):
        for px in range(H, S, 128):
            for rx, ry in [(px + 12, py + 12), (px + 115, py + 12), (px + 12, py + 115), (px + 115, py + 115)]:
                hd.ellipse([rx - 3, ry - 3, rx + 3, ry + 3], fill=220)
                ad.ellipse([rx - 2, ry - 2, rx + 2, ry + 2], fill=(158, 118, 34))

    # --- Q2: Gunmetal Mechanical Frame, Carbon Weave & Chrome Pistons (0..512, 512..1024) ---
    ad.rectangle([0, H, H - 1, S - 1], fill=(42, 46, 54))
    od.rectangle([0, H, H - 1, S - 1], fill=(220, 104, 212))  # AO=0.86, Rough=0.41, Metal=0.83
    hd.rectangle([0, H, H - 1, S - 1], fill=130)
    # Ribbed actuator grooves + cross-hatch carbon flex fabric
    for y in range(H, S, 16):
        ad.rectangle([0, y, H - 1, y + 6], fill=(56, 61, 70))
        ad.rectangle([0, y + 7, H - 1, y + 10], fill=(24, 27, 32))
        hd.rectangle([0, y, H - 1, y + 6], fill=175)
        hd.rectangle([0, y + 7, H - 1, y + 10], fill=68)
        od.rectangle([0, y + 7, H - 1, y + 10], fill=(125, 145, 160))
    for x in range(0, H, 32):
        hd.line([(x, H), (x, S)], fill=92, width=2)
    # Chrome/Titanium piston band (top strip of Q2: y = H..H+128)
    ad.rectangle([0, H, H - 1, H + 110], fill=(182, 188, 198))
    od.rectangle([0, H, H - 1, H + 110], fill=(246, 42, 248))
    hd.rectangle([0, H, H - 1, H + 110], fill=190)
    for x in range(0, H, 64):
        ad.rectangle([x, H, x + 8, H + 110], fill=(70, 76, 86))
        hd.rectangle([x, H, x + 8, H + 110], fill=100)
    # Copper/bronze mechanical accent band (y = H+110..H+156)
    ad.rectangle([0, H + 110, H - 1, H + 156], fill=(142, 92, 54))
    od.rectangle([0, H + 110, H - 1, H + 156], fill=(235, 76, 224))
    hd.rectangle([0, H + 110, H - 1, H + 156], fill=165)

    # --- Q3: Emissive Core Patterns (Arc Reactor / Eyes / Repulsors / Thrusters) (512..1024, 512..1024) ---
    cx, cy = H + H // 2, H + H // 2
    ad.rectangle([H, H, S - 1, S - 1], fill=(16, 42, 56))
    od.rectangle([H, H, S - 1, S - 1], fill=(255, 45, 180))
    hd.rectangle([H, H, S - 1, S - 1], fill=140)
    ed.rectangle([H, H, S - 1, S - 1], fill=(40, 210, 255))
    # Concentric plasma reactor rings + radial coil spokes
    for rad, col_e, col_a, h_val in [
        (230, (6, 48, 72), (38, 52, 62), 180),
        (205, (60, 232, 255), (170, 245, 255), 140),
        (170, (24, 148, 200), (50, 120, 140), 190),
        (135, (145, 248, 255), (218, 252, 255), 130),
        (82, (230, 255, 255), (255, 255, 255), 220),
    ]:
        ed.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=col_e)
        ad.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=col_a)
        hd.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=h_val)
    # 10 radial copper/titanium emitter spokes
    for k in range(10):
        ang = k * (2.0 * math.pi / 10.0)
        x1 = cx + int(math.cos(ang) * 78)
        y1 = cy + int(math.sin(ang) * 78)
        x2 = cx + int(math.cos(ang) * 212)
        y2 = cy + int(math.sin(ang) * 212)
        ed.line([(x1, y1), (x2, y2)], fill=(10, 52, 74), width=12)
        ad.line([(x1, y1), (x2, y2)], fill=(140, 152, 162), width=12)
        hd.line([(x1, y1), (x2, y2)], fill=235, width=12)

    # Gentle smoothing on height before normal derivation
    height_soft = height.filter(ImageFilter.GaussianBlur(radius=0.6))
    normal = _height_to_normal(height_soft, strength=3.0)

    # Save PNGs to disk and return bytes for embedding inside .glb
    blobs: Dict[str, bytes] = {}
    for name, img in [
        ("mark85_albedo.png", albedo),
        ("mark85_orm.png", orm),
        ("mark85_normal.png", normal),
        ("mark85_emissive.png", emissive),
    ]:
        path = TEX_DIR / name
        img.save(path, format="PNG", optimize=True)
        buf = io.BytesIO()
        img.save(buf, format="PNG", optimize=True)
        blobs[name] = buf.getvalue()
    return blobs


# ==============================================================================
# Skeleton Definition (64 bones, identity rest rotations)
# ==============================================================================

def build_skeleton() -> Tuple[List[str], Dict[str, int], List[int], List[Vec3]]:
    # (name, parent_name, world_pos)
    defs: List[Tuple[str, Optional[str], Vec3]] = [
        ("Root", None, (0.0, 0.0, 0.0)),
        ("Hips", "Root", (0.0, 0.96, 0.0)),
        ("Spine", "Hips", (0.0, 1.07, 0.0)),
        ("Chest", "Spine", (0.0, 1.24, 0.0)),
        ("UpperChest", "Chest", (0.0, 1.43, 0.0)),
        ("ChestPlate", "UpperChest", (0.0, 1.38, 0.12)),
        ("ArcReactorHousing", "ChestPlate", (0.0, 1.39, 0.165)),
        ("BackFlapL", "UpperChest", (0.125, 1.47, -0.135)),
        ("BackFlapR", "UpperChest", (-0.125, 1.47, -0.135)),
        ("ShoulderPodL", "UpperChest", (0.155, 1.56, -0.02)),
        ("ShoulderPodR", "UpperChest", (-0.155, 1.56, -0.02)),
        ("Neck", "UpperChest", (0.0, 1.59, 0.005)),
        ("Head", "Neck", (0.0, 1.675, 0.01)),
        ("HelmetCrown", "Head", (0.0, 1.77, 0.0)),
        ("Faceplate", "Head", (0.0, 1.755, 0.095)),
        ("HelmetJaw", "Head", (0.0, 1.69, 0.08)),
    ]

    for side, sx in [("Left", 1.0), ("Right", -1.0)]:
        defs.extend([
            (f"{side}Shoulder", "UpperChest", (sx * 0.12, 1.515, 0.0)),
            (f"{side}UpperArm", f"{side}Shoulder", (sx * 0.255, 1.485, -0.008)),
            (f"{side}Pauldron", f"{side}UpperArm", (sx * 0.265, 1.525, -0.008)),
            (f"{side}LowerArm", f"{side}UpperArm", (sx * 0.305, 1.195, -0.018)),
            (f"{side}Gauntlet", f"{side}LowerArm", (sx * 0.328, 1.045, 0.002)),
            (f"{side}Hand", f"{side}LowerArm", (sx * 0.348, 0.905, 0.02)),
            (f"{side}PalmRepulsor", f"{side}Hand", (sx * 0.333, 0.855, 0.024)),
            # Thumb (anterior-medial)
            (f"{side}Thumb1", f"{side}Hand", (sx * 0.335, 0.875, 0.058)),
            (f"{side}Thumb2", f"{side}Thumb1", (sx * 0.332, 0.838, 0.075)),
            # Index
            (f"{side}Index1", f"{side}Hand", (sx * 0.348, 0.818, 0.048)),
            (f"{side}Index2", f"{side}Index1", (sx * 0.348, 0.780, 0.052)),
            # Middle
            (f"{side}Middle1", f"{side}Hand", (sx * 0.351, 0.814, 0.023)),
            (f"{side}Middle2", f"{side}Middle1", (sx * 0.351, 0.772, 0.025)),
            # Ring
            (f"{side}Ring1", f"{side}Hand", (sx * 0.349, 0.817, -0.002)),
            (f"{side}Ring2", f"{side}Ring1", (sx * 0.349, 0.779, -0.002)),
            # Pinky
            (f"{side}Pinky1", f"{side}Hand", (sx * 0.345, 0.825, -0.025)),
            (f"{side}Pinky2", f"{side}Pinky1", (sx * 0.345, 0.793, -0.026)),
        ])

    defs.extend([
        ("LeftHipPlate", "Hips", (0.165, 0.955, 0.0)),
        ("RightHipPlate", "Hips", (-0.165, 0.955, 0.0)),
    ])

    for side, sx in [("Left", 1.0), ("Right", -1.0)]:
        defs.extend([
            (f"{side}UpperLeg", "Hips", (sx * 0.112, 0.91, 0.0)),
            (f"{side}LowerLeg", f"{side}UpperLeg", (sx * 0.118, 0.495, -0.006)),
            (f"{side}ShinPlate", f"{side}LowerLeg", (sx * 0.118, 0.295, 0.048)),
            (f"{side}Foot", f"{side}LowerLeg", (sx * 0.122, 0.095, -0.015)),
            (f"{side}Toes", f"{side}Foot", (sx * 0.122, 0.032, 0.125)),
            (f"{side}BootThruster", f"{side}Foot", (sx * 0.122, 0.006, 0.025)),
        ])

    names = [d[0] for d in defs]
    name_to_idx = {n: i for i, n in enumerate(names)}
    parents = [-1 if d[1] is None else name_to_idx[d[1]] for d in defs]
    world_pos = [d[2] for d in defs]
    return names, name_to_idx, parents, world_pos


# ==============================================================================
# Sculptural Hard-Surface Mesh Builder (Multi-Material, Skinned, Crease-Split)
# ==============================================================================

MAT_RED = 0
MAT_GOLD = 1
MAT_FRAME = 2
MAT_ARC = 3
MAT_EYES = 4
MAT_REP_L = 5
MAT_REP_R = 6
MAT_BOOT = 7

# UV quadrant helpers (glTF UV: (0,0) top-left of PNG)
UV_QUAD = {
    MAT_RED: (0.04, 0.04, 0.46, 0.46),
    MAT_GOLD: (0.54, 0.04, 0.96, 0.46),
    MAT_FRAME: (0.04, 0.68, 0.46, 0.96),
    MAT_ARC: (0.52, 0.52, 0.98, 0.98),
    MAT_EYES: (0.68, 0.68, 0.82, 0.82),
    MAT_REP_L: (0.54, 0.54, 0.96, 0.96),
    MAT_REP_R: (0.54, 0.54, 0.96, 0.96),
    MAT_BOOT: (0.54, 0.54, 0.96, 0.96),
}


class MeshPart:
    """Stores raw triangles per material before crease-aware normal/tangent baking."""

    def __init__(self, mat: int, jidx: Dict[str, int]):
        self.mat = mat
        self.jidx = jidx
        self.verts: List[Vec3] = []
        self.uvs: List[Vec2] = []
        self.joints: List[Tuple[int, int, int, int]] = []
        self.weights: List[Tuple[float, float, float, float]] = []
        self.tris: List[Tuple[int, int, int]] = []

    def _norm_w(self, bw: Sequence[Tuple[str, float]]) -> Tuple[Tuple[int, int, int, int], Tuple[float, float, float, float]]:
        items = [(self.jidx[b], max(0.0, float(w))) for b, w in bw if w > 1e-5]
        items.sort(key=lambda x: x[1], reverse=True)
        items = items[:4]
        while len(items) < 4:
            items.append((0, 0.0))
        tot = sum(w for _, w in items)
        if tot < 1e-8:
            return (0, 0, 0, 0), (1.0, 0.0, 0.0, 0.0)
        ws = [w / tot for _, w in items]
        return (
            (items[0][0], items[1][0], items[2][0], items[3][0]),
            (ws[0], ws[1], ws[2], ws[3]),
        )

    def map_uv(self, u: float, v: float, custom_box: Optional[Tuple[float, float, float, float]] = None) -> Vec2:
        box = custom_box if custom_box is not None else UV_QUAD[self.mat]
        return (box[0] + clamp01(u) * (box[2] - box[0]), box[1] + clamp01(v) * (box[3] - box[1]))

    def add_vert(self, pos: Vec3, uv: Vec2, bw: Sequence[Tuple[str, float]]) -> int:
        idx = len(self.verts)
        self.verts.append(pos)
        self.uvs.append(uv)
        j, w = self._norm_w(bw)
        self.joints.append(j)
        self.weights.append(w)
        return idx

    def add_tri(self, a: int, b: int, c: int, flip: bool = False):
        if flip:
            self.tris.append((a, c, b))
        else:
            self.tris.append((a, b, c))

    def add_quad(self, a: int, b: int, c: int, d: int, flip: bool = False):
        self.add_tri(a, b, c, flip)
        self.add_tri(a, c, d, flip)


def _auto_orient_closed_mesh(part: MeshPart, start_tri: int):
    """Ensure signed volume of triangles from start_tri..end is positive (outward normals)."""
    vol = 0.0
    for a, b, c in part.tris[start_tri:]:
        va, vb, vc = part.verts[a], part.verts[b], part.verts[c]
        vol += v_dot(va, v_cross(vb, vc))
    if vol < 0.0:
        for i in range(start_tri, len(part.tris)):
            a, b, c = part.tris[i]
            part.tris[i] = (a, c, b)


def add_loft(
    part: MeshPart,
    rings: List[List[Vec3]],
    ring_weights: List[Sequence[Tuple[str, float]]],
    closed_u: bool = True,
    cap_start: bool = True,
    cap_end: bool = True,
    uv_box: Optional[Tuple[float, float, float, float]] = None,
    uv_repeat_v: float = 1.0,
):
    """Lofts a sequence of rings (each same vertex count) into a contoured armor shell."""
    n_rings = len(rings)
    m = len(rings[0])
    start_tri = len(part.tris)
    idxs: List[List[int]] = []
    for ri in range(n_rings):
        v = (ri / max(1, n_rings - 1)) * uv_repeat_v
        v_mod = v - math.floor(v) if v > 1.0 else v
        row = []
        for ci in range(m):
            u = ci / max(1, m) if closed_u else ci / max(1, m - 1)
            row.append(part.add_vert(rings[ri][ci], part.map_uv(u, v_mod, uv_box), ring_weights[ri]))
        idxs.append(row)
    limit = m if closed_u else m - 1
    for ri in range(n_rings - 1):
        for ci in range(limit):
            cn = (ci + 1) % m
            part.add_quad(idxs[ri][ci], idxs[ri][cn], idxs[ri + 1][cn], idxs[ri + 1][ci])
    if closed_u and cap_start:
        c0 = v_mul(sum_vec(rings[0]), 1.0 / m)
        ci0 = part.add_vert(c0, part.map_uv(0.5, 0.5, uv_box), ring_weights[0])
        for ci in range(m):
            cn = (ci + 1) % m
            part.add_tri(ci0, idxs[0][cn], idxs[0][ci])
    if closed_u and cap_end:
        c1 = v_mul(sum_vec(rings[-1]), 1.0 / m)
        ci1 = part.add_vert(c1, part.map_uv(0.5, 0.5, uv_box), ring_weights[-1])
        for ci in range(m):
            cn = (ci + 1) % m
            part.add_tri(ci1, idxs[-1][ci], idxs[-1][cn])
    if closed_u and cap_start and cap_end:
        _auto_orient_closed_mesh(part, start_tri)


def sum_vec(pts: Sequence[Vec3]) -> Vec3:
    sx = sy = sz = 0.0
    for p in pts:
        sx += p[0]
        sy += p[1]
        sz += p[2]
    return (sx, sy, sz)


def superellipse_ring(
    center: Vec3,
    rx: float,
    rz: float,
    segs: int = 16,
    power: float = 2.0,
    front_bulge: float = 0.0,
    back_bulge: float = 0.0,
    side_bias: float = 0.0,
    tilt_x: float = 0.0,
    tilt_z: float = 0.0,
    axis: str = "Y",
    front_peak: float = 0.0,
) -> List[Vec3]:
    """Generates an anatomical sculpted armor cross-section ring."""
    pts: List[Vec3] = []
    exp = 2.0 / max(0.3, power)
    cx, cy, cz = center
    stx, ctx = math.sin(tilt_x), math.cos(tilt_x)
    stz, ctz = math.sin(tilt_z), math.cos(tilt_z)
    for i in range(segs):
        a = (2.0 * math.pi * i) / segs
        ca, sa = math.cos(a), math.sin(a)
        lx = math.copysign(abs(ca) ** exp, ca) * rx
        lz = math.copysign(abs(sa) ** exp, sa) * rz
        if sa > 0:
            lz += front_bulge * (sa ** 1.4) + front_peak * (sa ** 4.0)
        else:
            lz -= back_bulge * ((-sa) ** 1.4)
        lx += side_bias * (1.0 - abs(ca)) * 0.1
        # Apply gentle X/Z tilt around ring center
        if axis == "Y":
            px, py, pz = lx, 0.0, lz
        elif axis == "Z":
            px, py, pz = lx, lz, 0.0
        else:
            px, py, pz = 0.0, lz, lx
        # Tilt X
        py2 = py * ctx - pz * stx
        pz2 = py * stx + pz * ctx
        # Tilt Z
        px3 = px * ctz - py2 * stz
        py3 = px * stz + py2 * ctz
        pts.append((cx + px3, cy + py3, cz + pz2))
    return pts


def add_cylinder(
    part: MeshPart,
    p0: Vec3,
    p1: Vec3,
    r0: float,
    r1: float,
    bone: str,
    segs: int = 12,
    cap: bool = True,
    uv_box: Optional[Tuple[float, float, float, float]] = None,
):
    axis = v_sub(p1, p0)
    length = v_len(axis)
    if length < 1e-6:
        return
    d = v_mul(axis, 1.0 / length)
    up = (0.0, 1.0, 0.0) if abs(d[1]) < 0.92 else (0.0, 0.0, 1.0)
    u_vec = v_norm(v_cross(up, d))
    v_vec = v_norm(v_cross(d, u_vec))
    ring0, ring1 = [], []
    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        ca, sa = math.cos(a), math.sin(a)
        dir_r = v_add(v_mul(u_vec, ca), v_mul(v_vec, sa))
        ring0.append(v_add(p0, v_mul(dir_r, r0)))
        ring1.append(v_add(p1, v_mul(dir_r, r1)))
    add_loft(part, [ring0, ring1], [[(bone, 1.0)], [(bone, 1.0)]], True, cap, cap, uv_box)


def add_disc_emissive(
    part: MeshPart,
    center: Vec3,
    normal: Vec3,
    radius: float,
    thickness: float,
    bone: str,
    segs: int = 20,
):
    """Builds a planar glowing disc whose UV maps cleanly onto Q3 (reactor pattern)."""
    n = v_norm(normal)
    up = (0.0, 1.0, 0.0) if abs(n[1]) < 0.92 else (0.0, 0.0, 1.0)
    u_vec = v_norm(v_cross(up, n))
    v_vec = v_norm(v_cross(n, u_vec))
    start_tri = len(part.tris)
    uv_box = UV_QUAD[part.mat]
    uc = (uv_box[0] + uv_box[2]) * 0.5
    vc = (uv_box[1] + uv_box[3]) * 0.5
    ur = (uv_box[2] - uv_box[0]) * 0.46
    vr = (uv_box[3] - uv_box[1]) * 0.46

    front_c = v_add(center, v_mul(n, thickness * 0.5))
    back_c = v_sub(center, v_mul(n, thickness * 0.5))
    fc_idx = part.add_vert(front_c, (uc, vc), [(bone, 1.0)])
    bc_idx = part.add_vert(back_c, (uc, vc), [(bone, 1.0)])
    f_ring, b_ring = [], []
    for i in range(segs):
        a = 2.0 * math.pi * i / segs
        ca, sa = math.cos(a), math.sin(a)
        off = v_add(v_mul(u_vec, ca * radius), v_mul(v_vec, sa * radius))
        uv = (uc + ca * ur, vc + sa * vr)
        f_ring.append(part.add_vert(v_add(front_c, off), uv, [(bone, 1.0)]))
        b_ring.append(part.add_vert(v_add(back_c, off), uv, [(bone, 1.0)]))
    for i in range(segs):
        j = (i + 1) % segs
        part.add_tri(fc_idx, f_ring[i], f_ring[j])
        part.add_tri(bc_idx, b_ring[j], b_ring[i])
        part.add_quad(f_ring[i], b_ring[i], b_ring[j], f_ring[j])
    _auto_orient_closed_mesh(part, start_tri)


def add_beveled_plate(
    part: MeshPart,
    center: Vec3,
    half_ext: Vec3,
    bone: str,
    bevel: float = 0.008,
    rot_xyz: Vec3 = (0.0, 0.0, 0.0),
    taper_top: float = 1.0,
    taper_bottom: float = 1.0,
    arch_z: float = 0.0,
    uv_box: Optional[Tuple[float, float, float, float]] = None,
):
    """Beveled armor plate (chamfered octagonal prism profile extruded with top/bottom taper and arch)."""
    hx, hy, hz = half_ext
    bv = min(bevel, hx * 0.45, hy * 0.45, hz * 0.45)
    q = q_euler_xyz(*rot_xyz)

    def xform(p: Vec3) -> Vec3:
        # Rotate p by quaternion q, then translate by center
        qx, qy, qz, qw = q
        ix = qw * p[0] + qy * p[2] - qz * p[1]
        iy = qw * p[1] + qz * p[0] - qx * p[2]
        iz = qw * p[2] + qx * p[1] - qy * p[0]
        iw = -qx * p[0] - qy * p[1] - qz * p[2]
        rx = ix * qw + iw * -qx + iy * -qz - iz * -qy
        ry = iy * qw + iw * -qy + iz * -qx - ix * -qz
        rz = iz * qw + iw * -qz + ix * -qy - iy * -qx
        return (center[0] + rx, center[1] + ry, center[2] + rz)

    def ring_at(y: float, inset: float, scale_x: float) -> List[Vec3]:
        x = max(0.001, hx * scale_x - inset)
        z = max(0.001, hz - inset)
        # 8-point chamfered armor contour + parabolic front arch
        pts_2d = [
            (-x + bv * 0.6, z),
            (0.0, z + arch_z),
            (x - bv * 0.6, z),
            (x, z - bv * 0.6),
            (x, -z + bv * 0.6),
            (x - bv * 0.6, -z),
            (0.0, -z + arch_z * 0.35),
            (-x + bv * 0.6, -z),
            (-x, -z + bv * 0.6),
            (-x, z - bv * 0.6),
        ]
        return [xform((px, y, pz)) for px, pz in pts_2d]

    rings = [
        ring_at(-hy, bv, taper_bottom),
        ring_at(-hy + bv, 0.0, lerp(taper_bottom, taper_top, 0.1)),
        ring_at(0.0, -bv * 0.25, lerp(taper_bottom, taper_top, 0.5)),
        ring_at(hy - bv, 0.0, lerp(taper_bottom, taper_top, 0.9)),
        ring_at(hy, bv, taper_top),
    ]
    add_loft(part, rings, [[(bone, 1.0)]] * len(rings), True, True, True, uv_box)


def add_rounded_panel_shell(
    part: MeshPart,
    rows_xyz: List[List[Vec3]],
    thickness: float,
    bone: str,
    uv_box: Optional[Tuple[float, float, float, float]] = None,
):
    """Extrudes a 2D curved grid surface into a solid beveled armor plate with back face & rims."""
    nr = len(rows_xyz)
    nc = len(rows_xyz[0])
    start_tri = len(part.tris)

    # Estimate vertex normals from grid
    front_pts: List[List[Vec3]] = []
    back_pts: List[List[Vec3]] = []
    for r in range(nr):
        fp, bp = [], []
        for c in range(nc):
            rm, rp = max(0, r - 1), min(nr - 1, r + 1)
            cm, cp = max(0, c - 1), min(nc - 1, c + 1)
            du = v_sub(rows_xyz[r][cp], rows_xyz[r][cm])
            dv = v_sub(rows_xyz[rp][c], rows_xyz[rm][c])
            n = v_norm(v_cross(du, dv), (0.0, 0.0, 1.0))
            p = rows_xyz[r][c]
            fp.append(v_add(p, v_mul(n, thickness * 0.5)))
            bp.append(v_sub(p, v_mul(n, thickness * 0.5)))
        front_pts.append(fp)
        back_pts.append(bp)

    f_idx = [[part.add_vert(front_pts[r][c], part.map_uv(c / (nc - 1), r / (nr - 1), uv_box), [(bone, 1.0)]) for c in range(nc)] for r in range(nr)]
    b_idx = [[part.add_vert(back_pts[r][c], part.map_uv(c / (nc - 1), r / (nr - 1), uv_box), [(bone, 1.0)]) for c in range(nc)] for r in range(nr)]
    for r in range(nr - 1):
        for c in range(nc - 1):
            part.add_quad(f_idx[r][c], f_idx[r][c + 1], f_idx[r + 1][c + 1], f_idx[r + 1][c])
            part.add_quad(b_idx[r][c], b_idx[r + 1][c], b_idx[r + 1][c + 1], b_idx[r][c + 1])
    # Stitch perimeter edges
    for c in range(nc - 1):
        part.add_quad(f_idx[0][c], b_idx[0][c], b_idx[0][c + 1], f_idx[0][c + 1])
        part.add_quad(f_idx[nr - 1][c + 1], b_idx[nr - 1][c + 1], b_idx[nr - 1][c], f_idx[nr - 1][c])
    for r in range(nr - 1):
        part.add_quad(f_idx[r + 1][0], b_idx[r + 1][0], b_idx[r][0], f_idx[r][0])
        part.add_quad(f_idx[r][nc - 1], b_idx[r][nc - 1], b_idx[r + 1][nc - 1], f_idx[r + 1][nc - 1])
    _auto_orient_closed_mesh(part, start_tri)


# ==============================================================================
# Build the Complete Sculpted Mark 85 Armor Geometry
# ==============================================================================

CHROME_UV = (0.04, 0.52, 0.46, 0.60)
COPPER_UV = (0.04, 0.62, 0.46, 0.65)


def build_mark85_geometry(jidx: Dict[str, int]) -> Dict[int, MeshPart]:
    parts = {m: MeshPart(m, jidx) for m in range(8)}
    red = parts[MAT_RED]
    gold = parts[MAT_GOLD]
    frame = parts[MAT_FRAME]
    arc = parts[MAT_ARC]
    eyes = parts[MAT_EYES]
    rep_l = parts[MAT_REP_L]
    rep_r = parts[MAT_REP_R]
    boot = parts[MAT_BOOT]

    # ------------------------------------------------------------------
    # 1. NECK, INNER SKULL, SLEEK HELMET CROWN, FACEPLATE, EYES & JAW
    # ------------------------------------------------------------------
    # Muscular armored neck + layered collar plates (no skinny stalk!)
    neck_rings = [
        superellipse_ring((0.0, 1.530, -0.004), 0.088, 0.078, 22, 2.3),
        superellipse_ring((0.0, 1.575, 0.002), 0.074, 0.068, 22, 2.3),
        superellipse_ring((0.0, 1.622, 0.006), 0.064, 0.062, 22, 2.3),
        superellipse_ring((0.0, 1.672, 0.008), 0.060, 0.060, 22, 2.2),
    ]
    add_loft(frame, neck_rings, [[("UpperChest", 0.5), ("Neck", 0.5)], [("Neck", 1.0)], [("Neck", 1.0)], [("Neck", 0.6), ("Head", 0.4)]])
    # Segmented gold neck armor gorget rings wrapping throat
    for ny, nr_x, nr_z in [(1.572, 0.079, 0.072), (1.608, 0.070, 0.066), (1.644, 0.066, 0.063)]:
        gr = [
            superellipse_ring((0.0, ny - 0.011, 0.006), nr_x, nr_z, 20, 2.4, front_bulge=0.008),
            superellipse_ring((0.0, ny + 0.011, 0.008), nr_x * 0.96, nr_z * 0.96, 20, 2.4, front_bulge=0.006),
        ]
        add_loft(red if ny < 1.60 else frame, gr, [[("Neck", 1.0)], [("Neck", 1.0)]])
    for sx in (-1.0, 1.0):
        add_cylinder(frame, (sx * 0.054, 1.550, 0.036), (sx * 0.044, 1.662, 0.036), 0.009, 0.008, "Neck", 10, True, CHROME_UV)
        # Sleek red high-collar armor sweeping seamlessly from chest traps
        add_beveled_plate(red, (sx * 0.088, 1.560, 0.012), (0.042, 0.024, 0.062), "UpperChest", 0.007, (0.14, sx * 0.25, -sx * 0.28), 0.85, 1.1)

    # Inner dark armored skull & visor optics (revealed when faceplate opens)
    skull_rings = [
        superellipse_ring((0.0, 1.652, 0.000), 0.062, 0.074, 22, 2.2),
        superellipse_ring((0.0, 1.700, 0.010), 0.076, 0.090, 22, 2.3, front_bulge=0.010),
        superellipse_ring((0.0, 1.758, 0.008), 0.082, 0.096, 22, 2.3, front_bulge=0.010),
        superellipse_ring((0.0, 1.816, 0.002), 0.079, 0.092, 22, 2.2),
        superellipse_ring((0.0, 1.868, -0.005), 0.054, 0.064, 22, 2.0),
    ]
    add_loft(frame, skull_rings, [[("Head", 1.0)]] * len(skull_rings))
    add_beveled_plate(frame, (0.0, 1.756, 0.092), (0.054, 0.012, 0.010), "Head", 0.003, (0.0, 0.0, 0.0), 1.0, 1.0, 0.006, CHROME_UV)
    for sx in (-1.0, 1.0):
        add_beveled_plate(eyes, (sx * 0.028, 1.758, 0.098), (0.018, 0.005, 0.004), "Head", 0.001, (0.0, sx * 0.14, -sx * 0.05))

    # Sleek Aerodynamic RED Helmet Crown (`HelmetCrown`) - smooth dome wrapping cheeks & nape
    crown_rows = []
    lat_angles = [-0.52, -0.22, 0.08, 0.36, 0.64, 0.92, 1.18, 1.40, 1.54]
    lon_angles = [math.radians(d) for d in [46, 66, 86, 108, 130, 155, 180, 205, 230, 252, 274, 294, 314]]
    for lat in lat_angles:
        row = []
        cl, sl = math.cos(lat), math.sin(lat)
        for lon in lon_angles:
            rx = 0.098 * cl * (1.0 - 0.06 * max(0.0, sl))
            rz = 0.114 * cl
            y = 1.766 + 0.128 * sl
            x = math.sin(lon) * rx
            z = math.cos(lon) * rz + 0.002
            if abs(lon - math.pi) < 0.20 and lat > 0.15:
                z -= 0.006 * (1.0 - sl * 0.4)
            if lat < -0.15:
                y -= 0.012 * (-lat)
            row.append((x, y, z))
        crown_rows.append(row)
    add_rounded_panel_shell(red, crown_rows, 0.015, "HelmetCrown")
    # Smooth flush dorsal crest strip + side cheek red guards hugging the faceplate
    add_beveled_plate(red, (0.0, 1.878, -0.002), (0.018, 0.009, 0.072), "HelmetCrown", 0.004, (-0.18, 0.0, 0.0), 0.72, 0.88, 0.004)
    for sx in (-1.0, 1.0):
        # Flush gold helmet temple curve trim (sits flat inside silhouette!)
        add_beveled_plate(gold, (sx * 0.064, 1.842, 0.014), (0.010, 0.010, 0.056), "HelmetCrown", 0.003, (-0.28, sx * 0.18, -sx * 0.42), 0.72, 0.90)
        # Red lower cheek wing connecting crown smoothly to jawline
        add_beveled_plate(red, (sx * 0.076, 1.702, 0.036), (0.018, 0.038, 0.048), "HelmetCrown", 0.005, (0.14, sx * 0.22, -sx * 0.12), 0.92, 0.82)
        # Ear disc caps (flush chrome/gold bolts)
        add_cylinder(red, (sx * 0.092, 1.748, 0.002), (sx * 0.106, 1.748, 0.002), 0.028, 0.023, "HelmetCrown", 16)
        add_cylinder(gold, (sx * 0.098, 1.748, 0.002), (sx * 0.109, 1.748, 0.002), 0.016, 0.014, "HelmetCrown", 14)
        add_cylinder(frame, (sx * 0.104, 1.748, 0.002), (sx * 0.111, 1.748, 0.002), 0.007, 0.007, "HelmetCrown", 10, True, CHROME_UV)

    # Sculpted GOLD Mark 85 Faceplate (`Faceplate`) - smooth faceted hero mask
    fp_rows = []
    v_levels = [
        (1.682, 0.058, 0.088, 0.018),
        (1.706, 0.070, 0.096, 0.022),
        (1.730, 0.077, 0.101, 0.024),
        (1.750, 0.080, 0.104, 0.024),
        (1.770, 0.081, 0.108, 0.028),
        (1.798, 0.077, 0.105, 0.026),
        (1.828, 0.068, 0.096, 0.022),
        (1.856, 0.054, 0.082, 0.016),
    ]
    u_fracs = [-1.0, -0.78, -0.54, -0.30, -0.12, 0.0, 0.12, 0.30, 0.54, 0.78, 1.0]
    for y, w, z0, arch in v_levels:
        row = []
        for u in u_fracs:
            x = u * w
            z = z0 + arch * (1.0 - abs(u) ** 1.32) - 0.018 * (u * u)
            yy = y
            if abs(y - 1.750) < 0.009 and 0.14 < abs(u) < 0.72:
                z -= 0.006  # clean eye-socket recess
            if abs(u) < 0.07 and y >= 1.770:
                yy += 0.004
            row.append((x, yy, z))
        fp_rows.append(row)
    add_rounded_panel_shell(gold, fp_rows, 0.012, "Faceplate")
    # Crisp dark mouthline groove (flush inside chin contour)
    add_beveled_plate(frame, (0.0, 1.694, 0.111), (0.028, 0.003, 0.004), "Faceplate", 0.001, (0.0, 0.0, 0.0), 0.9, 1.0)
    # Glowing icy-cyan Mark 85 eye slits (flush cleanly under brow ridge!)
    for sx in (-1.0, 1.0):
        add_beveled_plate(eyes, (sx * 0.032, 1.751, 0.121), (0.020, 0.0052, 0.004), "Faceplate", 0.001, (0.08, -sx * 0.25, sx * 0.10), 0.86, 0.94)

    # Flush articulated Chin / Jaw armor (`HelmetJaw`) - closes cleanly beneath faceplate
    add_beveled_plate(red, (0.0, 1.668, 0.068), (0.060, 0.022, 0.044), "HelmetJaw", 0.008, (0.20, 0.0, 0.0), 1.06, 0.76, 0.022)
    add_beveled_plate(gold, (0.0, 1.681, 0.098), (0.036, 0.010, 0.014), "HelmetJaw", 0.003, (0.14, 0.0, 0.0), 0.92, 0.80, 0.008)

    # ------------------------------------------------------------------
    # 2. HEROIC V-TAPER TORSO, ABDOMEN, CHEST, PROUD ARC REACTOR & BACK
    # ------------------------------------------------------------------
    torso_rings = [
        superellipse_ring((0.0, 0.985, 0.0), 0.138, 0.100, 24, 2.3, front_bulge=0.012),
        superellipse_ring((0.0, 1.105, 0.002), 0.136, 0.100, 24, 2.3, front_bulge=0.016),
        superellipse_ring((0.0, 1.240, 0.006), 0.164, 0.118, 24, 2.4, front_bulge=0.024),
        superellipse_ring((0.0, 1.385, 0.006), 0.200, 0.132, 24, 2.5, front_bulge=0.028, back_bulge=0.016),
        superellipse_ring((0.0, 1.505, 0.000), 0.204, 0.120, 24, 2.5, front_bulge=0.018, back_bulge=0.014),
        superellipse_ring((0.0, 1.558, -0.002), 0.126, 0.092, 24, 2.3),
    ]
    torso_w = [
        [("Hips", 0.7), ("Spine", 0.3)],
        [("Spine", 0.85), ("Chest", 0.15)],
        [("Chest", 0.9), ("UpperChest", 0.1)],
        [("UpperChest", 0.95), ("Chest", 0.05)],
        [("UpperChest", 1.0)],
        [("UpperChest", 0.8), ("Neck", 0.2)],
    ]
    add_loft(frame, torso_rings, torso_w)

    # Flush curved overlapping abdominal & Mark 85 gold oblique plates
    for y, hw, hh, z, bone, arch in [
        (1.062, 0.098, 0.028, 0.112, "Spine", 0.020),
        (1.132, 0.108, 0.030, 0.120, "Spine", 0.022),
        (1.206, 0.120, 0.032, 0.128, "Chest", 0.024),
    ]:
        add_beveled_plate(red, (0.0, y, z), (hw, hh, 0.020), bone, 0.007, (0.08, 0.0, 0.0), 1.06, 0.94, arch)
        for sx in (-1.0, 1.0):
            # Sleek tapered oblique wrap hugging ribcage contour (NO boxy protruding bricks!)
            add_beveled_plate(gold, (sx * (hw + 0.022), y + 0.004, z - 0.068), (0.022, hh * 0.88, 0.068), bone, 0.006, (0.04, sx * 0.30, -sx * 0.14), 1.04, 0.94, 0.008)

    # Smooth Sculpted RED Chest Cuirass (`ChestPlate`) - recessed center for Arc Reactor
    chest_rows = []
    cy_levels = [
        (1.248, 0.165, 0.122, 0.020),
        (1.298, 0.194, 0.140, 0.026),
        (1.350, 0.214, 0.148, 0.030),
        (1.398, 0.222, 0.150, 0.030),
        (1.448, 0.216, 0.142, 0.026),
        (1.495, 0.194, 0.126, 0.020),
        (1.536, 0.148, 0.098, 0.012),
    ]
    cu_fracs = [-1.0, -0.78, -0.56, -0.34, -0.15, 0.0, 0.15, 0.34, 0.56, 0.78, 1.0]
    for y, w, z0, arch in cy_levels:
        row = []
        for u in cu_fracs:
            x = u * w
            # Recessed pocket right at sternum so Arc Reactor bezel seats cleanly without clipping!
            sternum_dip = -0.018 if (abs(u) < 0.26 and 1.33 < y < 1.46) else 0.0
            pec_puff = 0.018 * math.sin(min(1.0, abs(u) * 1.4) * math.pi) if (1.30 < y < 1.48 and abs(u) > 0.20) else 0.0
            z = z0 + arch * (1.0 - u * u) + pec_puff + sternum_dip - 0.048 * (abs(u) ** 2.6)
            row.append((x, y, z))
        chest_rows.append(row)
    add_rounded_panel_shell(red, chest_rows, 0.024, "ChestPlate")

    # Gold collarbone yoke & crisp sculpted pectoral/lat accent blades
    for sx in (-1.0, 1.0):
        add_beveled_plate(gold, (sx * 0.132, 1.506, 0.056), (0.076, 0.026, 0.068), "UpperChest", 0.007, (0.28, -sx * 0.28, -sx * 0.22), 0.85, 1.06, 0.010)
        add_beveled_plate(gold, (sx * 0.188, 1.368, 0.078), (0.032, 0.082, 0.036), "ChestPlate", 0.006, (-0.10, -sx * 0.40, -sx * 0.22), 1.12, 0.80, 0.010)
        add_beveled_plate(frame, (sx * 0.095, 1.292, 0.160), (0.032, 0.009, 0.010), "ChestPlate", 0.002, (0.18, -sx * 0.22, sx * 0.20))

    # PROUD Central Mark 85 Arc Reactor Housing (`ArcReactorHousing`) — ZERO clipping!
    # Outer dark gunmetal hex bezel sits cleanly proud at z = 0.188..0.208
    add_disc_emissive(frame, (0.0, 1.392, 0.194), (0.0, 0.0, 1.0), 0.072, 0.022, "ArcReactorHousing", 6)
    # Brushed titanium inner bevel ring
    add_cylinder(frame, (0.0, 1.392, 0.184), (0.0, 1.392, 0.210), 0.060, 0.054, "ArcReactorHousing", 24, True, CHROME_UV)
    # Gold Mark 85 radial trim lugs framing the core
    for k in range(6):
        ang = k * (math.pi / 3.0) + math.pi / 6.0
        tx = math.cos(ang) * 0.061
        ty = 1.392 + math.sin(ang) * 0.061
        add_beveled_plate(gold, (tx, ty, 0.206), (0.009, 0.014, 0.010), "ArcReactorHousing", 0.002, (0.0, 0.0, ang + math.pi * 0.5))
    # Bright glowing icy-cyan Arc Reactor emitter disc
    add_disc_emissive(arc, (0.0, 1.392, 0.212), (0.0, 0.0, 1.0), 0.048, 0.009, "ArcReactorHousing", 28)

    # Dorsal Spine & Sleek Contoured Back Armor + V-angled Deployable Air-Brake Flaps
    for i, (y, w, z, bone) in enumerate([
        (1.06, 0.058, -0.104, "Spine"),
        (1.14, 0.064, -0.110, "Spine"),
        (1.23, 0.074, -0.122, "Chest"),
        (1.33, 0.082, -0.132, "UpperChest"),
        (1.44, 0.088, -0.136, "UpperChest"),
    ]):
        add_beveled_plate(red if i % 2 == 0 else gold, (0.0, y, z), (w, 0.038, 0.024), bone, 0.007, (-0.08, 0.0, 0.0), 1.08, 0.90, -0.014)
    for sx in (-1.0, 1.0):
        add_beveled_plate(frame, (sx * 0.098, 1.35, -0.130), (0.034, 0.058, 0.026), "UpperChest", 0.005, (0.0, sx * 0.24, 0.0))
        flap_bone = f"BackFlap{'L' if sx > 0 else 'R'}"
        add_beveled_plate(red, (sx * 0.140, 1.418, -0.146), (0.074, 0.138, 0.014), flap_bone, 0.005, (0.06, sx * 0.20, -sx * 0.20), 0.68, 1.16, -0.014)
        add_beveled_plate(gold, (sx * 0.142, 1.418, -0.155), (0.046, 0.096, 0.008), flap_bone, 0.003, (0.06, sx * 0.20, -sx * 0.20), 0.62, 1.08)

    # Pop-up Shoulder Micro-Missile Pods
    for sx in (-1.0, 1.0):
        pod_bone = f"ShoulderPod{'L' if sx > 0 else 'R'}"
        add_beveled_plate(red, (sx * 0.160, 1.546, -0.022), (0.042, 0.026, 0.054), pod_bone, 0.005, (0.08, -sx * 0.1, -sx * 0.18), 0.9, 1.05)
        for ox, oy in [(-0.016, 0.008), (0.0, 0.010), (0.016, 0.008), (-0.008, -0.006), (0.008, -0.006)]:
            add_cylinder(frame, (sx * 0.160 + ox, 1.543 + oy, 0.016), (sx * 0.160 + ox, 1.545 + oy, 0.036), 0.0065, 0.0065, pod_bone, 8, True, CHROME_UV)

    # ------------------------------------------------------------------
    # 3. SHOULDERS, PAULDRONS, ARMS, GAUNTLETS, HANDS & 5 ARTICULATED FINGERS
    # ------------------------------------------------------------------
    for side, sx in [("Left", 1.0), ("Right", -1.0)]:
        rep_mat = rep_l if side == "Left" else rep_r
        # Inner deltoid sphere joint sealing torso-to-arm gap
        add_cylinder(frame, (sx * 0.165, 1.488, -0.008), (sx * 0.268, 1.488, -0.008), 0.072, 0.064, f"{side}Shoulder", 18)

        # Full rounded curved Shoulder Pauldron wrapping over the entire deltoid!
        paul_rows = []
        for t in [0.0, 0.22, 0.48, 0.75, 1.0]:
            row = []
            for ang_d in [-72, -48, -24, 0, 24, 48, 72]:
                a = math.radians(ang_d)
                r = 0.104 + 0.016 * math.sin(t * math.pi)
                x = sx * (0.205 + t * 0.128 + 0.022 * math.cos(a) * (1.0 - abs(t - 0.45)))
                y = 1.584 - t * 0.168 - 0.014 * abs(math.sin(a))
                z = -0.008 + math.sin(a) * r
                row.append((x, y, z))
            paul_rows.append(row)
        add_rounded_panel_shell(red, paul_rows, 0.022, f"{side}Pauldron")
        add_beveled_plate(gold, (sx * 0.292, 1.498, -0.008), (0.046, 0.020, 0.076), f"{side}Pauldron", 0.006, (0.0, 0.0, -sx * 0.48), 0.90, 1.06)

        # Muscular Gold Upper Arm / Bicep Armor (22-seg smooth!)
        ua_rings = [
            superellipse_ring((sx * 0.262, 1.468, -0.010), 0.074, 0.076, 22, 2.3, front_bulge=0.012),
            superellipse_ring((sx * 0.278, 1.375, -0.012), 0.074, 0.078, 22, 2.4, front_bulge=0.018, back_bulge=0.014),
            superellipse_ring((sx * 0.294, 1.290, -0.015), 0.064, 0.066, 22, 2.3, front_bulge=0.010),
            superellipse_ring((sx * 0.304, 1.225, -0.018), 0.054, 0.056, 22, 2.2),
        ]
        add_loft(gold, ua_rings, [[(f"{side}UpperArm", 1.0)]] * len(ua_rings))
        # Proud red outer bicep crest (zero clipping!)
        add_beveled_plate(red, (sx * 0.348, 1.368, -0.012), (0.014, 0.074, 0.036), f"{side}UpperArm", 0.005, (0.0, 0.0, -sx * 0.14), 1.08, 0.85)

        # Mechanical Elbow Hinge Joint + Chrome Pistons
        add_cylinder(frame, (sx * 0.262, 1.195, -0.018), (sx * 0.348, 1.195, -0.018), 0.048, 0.048, f"{side}LowerArm", 16)
        add_cylinder(frame, (sx * 0.256, 1.195, -0.018), (sx * 0.354, 1.195, -0.018), 0.022, 0.022, f"{side}LowerArm", 14, True, CHROME_UV)
        add_beveled_plate(red, (sx * 0.305, 1.198, -0.068), (0.036, 0.044, 0.018), f"{side}LowerArm", 0.005, (-0.18, 0.0, 0.0), 0.85, 0.95)
        add_cylinder(frame, (sx * 0.305, 1.195, -0.018), (sx * 0.348, 0.915, 0.018), 0.040, 0.032, f"{side}LowerArm", 14)

        # Sleek Tapered Forearm Gauntlet (RED with proud GOLD wrist ring & fin)
        ga_rings = [
            superellipse_ring((sx * 0.312, 1.170, -0.012), 0.060, 0.062, 22, 2.4, back_bulge=0.014),
            superellipse_ring((sx * 0.324, 1.090, -0.002), 0.062, 0.060, 22, 2.5, back_bulge=0.012),
            superellipse_ring((sx * 0.336, 1.002, 0.009), 0.052, 0.050, 22, 2.4),
            superellipse_ring((sx * 0.346, 0.928, 0.018), 0.042, 0.040, 22, 2.3),
        ]
        add_loft(red, ga_rings, [[(f"{side}Gauntlet", 1.0)]] * len(ga_rings))
        add_beveled_plate(gold, (sx * 0.376, 1.068, -0.002), (0.013, 0.090, 0.030), f"{side}Gauntlet", 0.004, (0.09, 0.0, -sx * 0.12), 1.16, 0.78)
        add_cylinder(gold, (sx * 0.343, 0.942, 0.015), (sx * 0.348, 0.918, 0.019), 0.046, 0.042, f"{side}Gauntlet", 18)

        # Sculpted Armored Hand + Dorsal Knuckle Plate + Palm Repulsor
        add_beveled_plate(red, (sx * 0.352, 0.865, 0.020), (0.022, 0.048, 0.046), f"{side}Hand", 0.006, (0.08, 0.0, -sx * 0.05), 0.95, 1.08)
        add_beveled_plate(gold, (sx * 0.374, 0.840, 0.020), (0.009, 0.022, 0.044), f"{side}Hand", 0.003, (0.08, 0.0, 0.0))
        palm_x = sx * 0.328
        add_cylinder(frame, (sx * 0.342, 0.858, 0.022), (sx * 0.324, 0.858, 0.022), 0.025, 0.023, f"{side}PalmRepulsor", 18, True, CHROME_UV)
        add_disc_emissive(rep_mat, (palm_x - sx * 0.004, 0.858, 0.022), (-sx, 0.0, 0.0), 0.020, 0.006, f"{side}PalmRepulsor", 20)

        # 5 Articulated Armored Fingers (2 phalanges each)
        finger_specs = [
            ("Thumb", (sx * 0.334, 0.876, 0.058), (0.0, -0.034, 0.018), (0.0, -0.028, 0.010), 0.0108, 0.0092),
            ("Index", (sx * 0.349, 0.818, 0.048), (0.0, -0.038, 0.003), (0.0, -0.032, 0.002), 0.0098, 0.0082),
            ("Middle", (sx * 0.351, 0.814, 0.023), (0.0, -0.042, 0.001), (0.0, -0.034, 0.001), 0.0100, 0.0084),
            ("Ring", (sx * 0.349, 0.817, -0.002), (0.0, -0.039, 0.000), (0.0, -0.031, 0.000), 0.0095, 0.0080),
            ("Pinky", (sx * 0.345, 0.825, -0.025), (0.0, -0.032, -0.001), (0.0, -0.026, -0.001), 0.0084, 0.0072),
        ]
        for fname, p_base, d1, d2, r1, r2 in finger_specs:
            p_mid = v_add(p_base, d1)
            p_tip = v_add(p_mid, d2)
            add_cylinder(frame, v_sub(p_base, (0, -0.004, 0)), v_add(p_base, (0, -0.004, 0)), r1 * 1.06, r1 * 1.06, f"{side}{fname}1", 10)
            add_cylinder(gold, p_base, p_mid, r1, r1 * 0.92, f"{side}{fname}1", 12)
            add_cylinder(frame, v_sub(p_mid, (0, -0.002, 0)), v_add(p_mid, (0, -0.002, 0)), r2 * 1.04, r2 * 1.04, f"{side}{fname}2", 10)
            add_cylinder(red, p_mid, p_tip, r2, r2 * 0.78, f"{side}{fname}2", 12)

    # ------------------------------------------------------------------
    # 4. WAIST, HIPS, SLEEK GLUTES, THIGHS, KNEES, SHIN GREAVES & BOOTS
    # ------------------------------------------------------------------
    pelvis_rings = [
        superellipse_ring((0.0, 0.865, 0.004), 0.062, 0.098, 22, 2.2, front_bulge=0.015),
        superellipse_ring((0.0, 0.935, 0.006), 0.136, 0.106, 22, 2.3, front_bulge=0.022),
        superellipse_ring((0.0, 1.012, 0.002), 0.158, 0.110, 22, 2.4, front_bulge=0.018),
    ]
    add_loft(red, pelvis_rings, [[("Hips", 1.0)]] * 3)
    add_beveled_plate(gold, (0.0, 0.998, 0.108), (0.094, 0.024, 0.024), "Hips", 0.006, (0.12, 0.0, 0.0), 1.08, 0.92, 0.016)
    add_beveled_plate(red, (0.0, 0.916, 0.112), (0.056, 0.066, 0.028), "Hips", 0.007, (0.24, 0.0, 0.0), 1.15, 0.62, 0.018)
    for sx in (-1.0, 1.0):
        # Smooth sculpted rear hip armor (replaces boxy glute slabs)
        add_beveled_plate(red, (sx * 0.068, 0.938, -0.096), (0.062, 0.062, 0.022), "Hips", 0.012, (-0.12, sx * 0.22, -sx * 0.06), 0.92, 0.84, -0.012)
        hp_bone = f"{'Left' if sx > 0 else 'Right'}HipPlate"
        add_beveled_plate(gold, (sx * 0.168, 0.962, 0.002), (0.018, 0.068, 0.078), hp_bone, 0.007, (0.0, 0.0, -sx * 0.16), 0.90, 1.06)
        add_beveled_plate(red, (sx * 0.182, 0.946, 0.002), (0.011, 0.044, 0.052), hp_bone, 0.004, (0.0, 0.0, -sx * 0.16), 0.88, 1.04)

    for side, sx in [("Left", 1.0), ("Right", -1.0)]:
        add_cylinder(frame, (sx * 0.075, 0.905, 0.0), (sx * 0.148, 0.905, 0.0), 0.066, 0.062, f"{side}UpperLeg", 16)

        # Muscular Gold Thigh Armor (24-seg smooth!)
        th_rings = [
            superellipse_ring((sx * 0.114, 0.892, 0.0), 0.082, 0.088, 24, 2.4, front_bulge=0.012, back_bulge=0.012),
            superellipse_ring((sx * 0.116, 0.785, 0.004), 0.086, 0.094, 24, 2.5, front_bulge=0.018, back_bulge=0.014),
            superellipse_ring((sx * 0.118, 0.665, 0.002), 0.076, 0.082, 24, 2.4, front_bulge=0.014, back_bulge=0.010),
            superellipse_ring((sx * 0.118, 0.555, -0.002), 0.064, 0.068, 24, 2.3, front_bulge=0.008),
        ]
        add_loft(gold, th_rings, [[(f"{side}UpperLeg", 1.0)]] * len(th_rings))
        # Proud RED outer thigh & front quad plates (zero Z-fighting/clipping!)
        add_beveled_plate(red, (sx * 0.196, 0.735, -0.002), (0.016, 0.122, 0.056), f"{side}UpperLeg", 0.006, (0.0, 0.0, -sx * 0.06), 1.12, 0.82)
        add_beveled_plate(red, (sx * 0.116, 0.768, 0.116), (0.044, 0.112, 0.014), f"{side}UpperLeg", 0.006, (-0.06, 0.0, 0.0), 1.12, 0.78, 0.014)

        # Mechanical Knee Hinge + Proud Red/Gold Kneecap Guard
        add_cylinder(frame, (sx * 0.058, 0.495, -0.006), (sx * 0.178, 0.495, -0.006), 0.056, 0.056, f"{side}LowerLeg", 16)
        add_cylinder(frame, (sx * 0.052, 0.495, -0.006), (sx * 0.184, 0.495, -0.006), 0.025, 0.025, f"{side}LowerLeg", 14, True, CHROME_UV)
        add_beveled_plate(red, (sx * 0.118, 0.506, 0.080), (0.050, 0.062, 0.026), f"{side}LowerLeg", 0.007, (0.06, 0.0, 0.0), 0.90, 0.82, 0.018)
        add_beveled_plate(gold, (sx * 0.118, 0.514, 0.104), (0.024, 0.032, 0.012), f"{side}LowerLeg", 0.004, (0.06, 0.0, 0.0), 0.88, 0.78)
        add_cylinder(frame, (sx * 0.118, 0.495, -0.006), (sx * 0.122, 0.110, -0.015), 0.048, 0.038, f"{side}LowerLeg", 14)
        for ox in (-0.024, 0.024):
            add_cylinder(frame, (sx * 0.118 + ox, 0.455, -0.072), (sx * 0.120 + ox, 0.155, -0.060), 0.011, 0.009, f"{side}LowerLeg", 10, True, CHROME_UV)

        # Sleek Sculpted RED Shin Greaves & Calf Armor (24-seg smooth!)
        sh_rings = [
            superellipse_ring((sx * 0.118, 0.448, -0.008), 0.068, 0.076, 24, 2.4, front_bulge=0.016, back_bulge=0.024),
            superellipse_ring((sx * 0.119, 0.340, -0.012), 0.074, 0.088, 24, 2.5, front_bulge=0.020, back_bulge=0.036),
            superellipse_ring((sx * 0.121, 0.220, -0.010), 0.060, 0.070, 24, 2.4, front_bulge=0.014, back_bulge=0.018),
            superellipse_ring((sx * 0.122, 0.118, -0.012), 0.054, 0.058, 24, 2.3, front_bulge=0.012),
        ]
        add_loft(red, sh_rings, [[(f"{side}ShinPlate", 1.0)]] * len(sh_rings))
        add_beveled_plate(gold, (sx * 0.118, 0.315, 0.092), (0.024, 0.128, 0.014), f"{side}ShinPlate", 0.005, (-0.06, 0.0, 0.0), 0.88, 0.72, 0.012)
        add_beveled_plate(gold, (sx * 0.188, 0.335, -0.008), (0.013, 0.090, 0.038), f"{side}ShinPlate", 0.004, (0.0, 0.0, -sx * 0.05), 1.05, 0.78)
        add_beveled_plate(red, (sx * 0.120, 0.338, -0.112), (0.018, 0.084, 0.028), f"{side}ShinPlate", 0.005, (-0.18, 0.0, 0.0), 0.80, 1.02)

        # Ankle & Heroic Armored Boots (bottom flush at Y = 0.0!)
        add_cylinder(frame, (sx * 0.082, 0.100, -0.014), (sx * 0.162, 0.100, -0.014), 0.040, 0.040, f"{side}Foot", 14)
        ft_rings = [
            superellipse_ring((sx * 0.122, 0.012, 0.010), 0.068, 0.102, 20, 2.7, front_bulge=0.014),
            superellipse_ring((sx * 0.122, 0.058, 0.002), 0.064, 0.094, 20, 2.5, front_bulge=0.012),
            superellipse_ring((sx * 0.122, 0.108, -0.010), 0.056, 0.066, 20, 2.3),
        ]
        add_loft(red, ft_rings, [[(f"{side}Foot", 1.0)]] * len(ft_rings))
        add_beveled_plate(gold, (sx * 0.122, 0.094, 0.052), (0.048, 0.026, 0.044), f"{side}Foot", 0.005, (0.58, 0.0, 0.0), 0.82, 1.08, 0.010)
        add_beveled_plate(gold, (sx * 0.122, 0.038, -0.088), (0.050, 0.028, 0.024), f"{side}Foot", 0.005, (-0.22, 0.0, 0.0), 0.90, 1.05)

        toe_rings = [
            superellipse_ring((sx * 0.122, 0.002, 0.132), 0.064, 0.072, 18, 2.8, front_bulge=0.016),
            superellipse_ring((sx * 0.122, 0.034, 0.130), 0.060, 0.066, 18, 2.6, front_bulge=0.014),
            superellipse_ring((sx * 0.122, 0.058, 0.114), 0.048, 0.046, 18, 2.3),
        ]
        add_loft(red, toe_rings, [[(f"{side}Toes", 1.0)]] * len(toe_rings))
        add_beveled_plate(frame, (sx * 0.122, 0.008, -0.042), (0.052, 0.008, 0.044), f"{side}Foot", 0.003)

        # Boot Sole Thruster Nozzle & Glowing Core
        add_cylinder(frame, (sx * 0.122, 0.020, 0.028), (sx * 0.122, 0.004, 0.028), 0.044, 0.040, f"{side}BootThruster", 18, True, CHROME_UV)
        add_disc_emissive(boot, (sx * 0.122, 0.002, 0.028), (0.0, -1.0, 0.0), 0.034, 0.004, f"{side}BootThruster", 20)

    return parts


# ==============================================================================
# Crease-Aware Normal & Tangent Baking
# ==============================================================================

def bake_primitive(part: MeshPart, crease_deg: float = 40.0) -> Dict[str, list]:
    """Splits vertices across hard creases, computes smooth weighted normals and valid tangents."""
    cos_thresh = math.cos(math.radians(crease_deg))
    n_tris = len(part.tris)
    if n_tris == 0:
        return {}

    tri_normals: List[Vec3] = []
    vert_tris: Dict[int, List[int]] = {}
    for ti, (a, b, c) in enumerate(part.tris):
        va, vb, vc = part.verts[a], part.verts[b], part.verts[c]
        fn = v_cross(v_sub(vb, va), v_sub(vc, va))
        fn = v_norm(fn, (0.0, 1.0, 0.0))
        tri_normals.append(fn)
        vert_tris.setdefault(a, []).append(ti)
        vert_tris.setdefault(b, []).append(ti)
        vert_tris.setdefault(c, []).append(ti)

    out_pos: List[Vec3] = []
    out_uv: List[Vec2] = []
    out_j: List[Tuple[int, int, int, int]] = []
    out_w: List[Tuple[float, float, float, float]] = []
    out_nrm: List[Vec3] = []
    out_idx: List[int] = []

    for ti, tri in enumerate(part.tris):
        fn = tri_normals[ti]
        for vi in tri:
            # Smooth only adjacent faces within crease angle
            sx = sy = sz = 0.0
            for oti in vert_tris[vi]:
                on = tri_normals[oti]
                if v_dot(fn, on) >= cos_thresh:
                    sx += on[0]
                    sy += on[1]
                    sz += on[2]
            nn = v_norm((sx, sy, sz), fn)
            out_idx.append(len(out_pos))
            out_pos.append(part.verts[vi])
            out_uv.append(part.uvs[vi])
            out_j.append(part.joints[vi])
            out_w.append(part.weights[vi])
            out_nrm.append(nn)

    # Compute per-vertex tangents (Gram-Schmidt orthogonalized against normal)
    nv = len(out_pos)
    tan_acc = [[0.0, 0.0, 0.0] for _ in range(nv)]
    bit_acc = [[0.0, 0.0, 0.0] for _ in range(nv)]
    for t in range(0, len(out_idx), 3):
        i0, i1, i2 = out_idx[t], out_idx[t + 1], out_idx[t + 2]
        p0, p1, p2 = out_pos[i0], out_pos[i1], out_pos[i2]
        w0, w1, w2 = out_uv[i0], out_uv[i1], out_uv[i2]
        dx1, dy1, dz1 = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
        dx2, dy2, dz2 = p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]
        du1, dv1 = w1[0] - w0[0], w1[1] - w0[1]
        du2, dv2 = w2[0] - w0[0], w2[1] - w0[1]
        det = du1 * dv2 - du2 * dv1
        if abs(det) < 1e-10:
            continue
        r = 1.0 / det
        sdir = ((dv2 * dx1 - dv1 * dx2) * r, (dv2 * dy1 - dv1 * dy2) * r, (dv2 * dz1 - dv1 * dz2) * r)
        tdir = ((du1 * dx2 - du2 * dx1) * r, (du1 * dy2 - du2 * dy1) * r, (du1 * dz2 - du2 * dz1) * r)
        for ii in (i0, i1, i2):
            tan_acc[ii][0] += sdir[0]
            tan_acc[ii][1] += sdir[1]
            tan_acc[ii][2] += sdir[2]
            bit_acc[ii][0] += tdir[0]
            bit_acc[ii][1] += tdir[1]
            bit_acc[ii][2] += tdir[2]

    out_tan: List[Tuple[float, float, float, float]] = []
    for i in range(nv):
        n = out_nrm[i]
        t = (tan_acc[i][0], tan_acc[i][1], tan_acc[i][2])
        if v_len(t) < 1e-7:
            up = (0.0, 1.0, 0.0) if abs(n[1]) < 0.9 else (1.0, 0.0, 0.0)
            t_orth = v_norm(v_cross(up, n), (1.0, 0.0, 0.0))
            out_tan.append((t_orth[0], t_orth[1], t_orth[2], 1.0))
        else:
            d = v_dot(n, t)
            t_orth = v_norm((t[0] - n[0] * d, t[1] - n[1] * d, t[2] - n[2] * d), (1.0, 0.0, 0.0))
            b = (bit_acc[i][0], bit_acc[i][1], bit_acc[i][2])
            sign = -1.0 if v_dot(v_cross(n, t_orth), b) < 0.0 else 1.0
            out_tan.append((t_orth[0], t_orth[1], t_orth[2], sign))

    return {
        "pos": out_pos,
        "nrm": out_nrm,
        "uv": out_uv,
        "tan": out_tan,
        "jnt": out_j,
        "wgt": out_w,
        "idx": out_idx,
    }


# ==============================================================================
# Keyframe Animation Library (26 clips!)
# ==============================================================================

def _anim(duration: float, tracks: Dict[str, Dict[str, List[Tuple[float, tuple]]]]):
    """tracks: bone_name -> {'rot': [(t, (rx,ry,rz))], 'pos': [(t, (dx,dy,dz))]}"""
    return {"duration": duration, "tracks": tracks}


def _finger_curl(side: str, amount: float) -> Dict[str, Dict[str, List[Tuple[float, tuple]]]]:
    """Curly finger euler tracks (inward curl around Z for left=+1/right=-1)."""
    sx = 1.0 if side == "Left" else -1.0
    c = amount
    tr = {}
    for fn, mult in [("Thumb", 0.55), ("Index", 1.0), ("Middle", 1.05), ("Ring", 1.1), ("Pinky", 1.15)]:
        tr[f"{side}{fn}1"] = {"rot": [(0.0, (0.0, 0.0, -sx * c * 0.75 * mult))]}
        tr[f"{side}{fn}2"] = {"rot": [(0.0, (0.0, 0.0, -sx * c * 0.85 * mult))]}
    return tr


def build_animations() -> Dict[str, dict]:
    anims: Dict[str, dict] = {}

    # 1. idle (3.0 s loop - heroic breathing, subtle hand/finger & head micro-motion)
    t_idle = [0.0, 0.75, 1.5, 2.25, 3.0]
    anims["idle"] = _anim(3.0, {
        "Hips": {"pos": [(0.0, (0, 0, 0)), (1.5, (0, -0.012, 0)), (3.0, (0, 0, 0))]},
        "Spine": {"rot": [(0.0, (0.02, 0, 0)), (1.5, (0.045, 0, 0)), (3.0, (0.02, 0, 0))]},
        "UpperChest": {"rot": [(0.0, (-0.02, 0, 0)), (1.5, (0.01, 0, 0)), (3.0, (-0.02, 0, 0))]},
        "Head": {"rot": [(0.0, (0.0, 0.0, 0.0)), (0.75, (0.015, 0.04, 0)), (2.25, (-0.01, -0.035, 0)), (3.0, (0, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.05, 0, 0.14)), (1.5, (0.07, 0, 0.165)), (3.0, (0.05, 0, 0.14))]},
        "RightUpperArm": {"rot": [(0.0, (0.05, 0, -0.14)), (1.5, (0.07, 0, -0.165)), (3.0, (0.05, 0, -0.14))]},
        "LeftLowerArm": {"rot": [(t, (-0.22, 0, 0)) for t in t_idle]},
        "RightLowerArm": {"rot": [(t, (-0.22, 0, 0)) for t in t_idle]},
        "LeftIndex1": {"rot": [(0.0, (0, 0, -0.25)), (1.5, (0, 0, -0.35)), (3.0, (0, 0, -0.25))]},
        "LeftMiddle1": {"rot": [(0.0, (0, 0, -0.30)), (1.5, (0, 0, -0.40)), (3.0, (0, 0, -0.30))]},
        "RightIndex1": {"rot": [(0.0, (0, 0, 0.25)), (1.5, (0, 0, 0.35)), (3.0, (0, 0, 0.25))]},
        "RightMiddle1": {"rot": [(0.0, (0, 0, 0.30)), (1.5, (0, 0, 0.40)), (3.0, (0, 0, 0.30))]},
        "LeftUpperLeg": {"rot": [(t, (-0.03, 0.04, 0.04)) for t in t_idle]},
        "RightUpperLeg": {"rot": [(t, (-0.03, -0.04, -0.04)) for t in t_idle]},
        "LeftLowerLeg": {"rot": [(t, (0.05, 0, 0)) for t in t_idle]},
        "RightLowerLeg": {"rot": [(t, (0.05, 0, 0)) for t in t_idle]},
    })

    # 2. walk (1.0 s cycle)
    anims["walk"] = _anim(1.0, {
        "Hips": {
            "pos": [(0.0, (0, -0.015, 0)), (0.25, (0, 0.02, 0)), (0.5, (0, -0.015, 0)), (0.75, (0, 0.02, 0)), (1.0, (0, -0.015, 0))],
            "rot": [(0.0, (0.04, 0.07, 0.025)), (0.5, (0.04, -0.07, -0.025)), (1.0, (0.04, 0.07, 0.025))],
        },
        "Spine": {"rot": [(0.0, (0.03, -0.07, -0.02)), (0.5, (0.03, 0.07, 0.02)), (1.0, (0.03, -0.07, -0.02))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.42, 0, 0.02)), (0.25, (0.02, 0, 0.02)), (0.5, (0.36, 0, 0.02)), (0.75, (-0.18, 0, 0.02)), (1.0, (-0.42, 0, 0.02))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.12, 0, 0)), (0.25, (0.18, 0, 0)), (0.5, (0.20, 0, 0)), (0.75, (0.62, 0, 0)), (1.0, (0.12, 0, 0))]},
        "LeftFoot": {"rot": [(0.0, (-0.12, 0, 0)), (0.5, (0.28, 0, 0)), (1.0, (-0.12, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0.36, 0, -0.02)), (0.25, (-0.18, 0, -0.02)), (0.5, (-0.42, 0, -0.02)), (0.75, (0.02, 0, -0.02)), (1.0, (0.36, 0, -0.02))]},
        "RightLowerLeg": {"rot": [(0.0, (0.20, 0, 0)), (0.25, (0.62, 0, 0)), (0.5, (0.12, 0, 0)), (0.75, (0.18, 0, 0)), (1.0, (0.20, 0, 0))]},
        "RightFoot": {"rot": [(0.0, (0.28, 0, 0)), (0.5, (-0.12, 0, 0)), (1.0, (0.28, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.30, 0, 0.14)), (0.5, (-0.32, 0, 0.14)), (1.0, (0.30, 0, 0.14))]},
        "LeftLowerArm": {"rot": [(0.0, (-0.28, 0, 0)), (0.5, (-0.42, 0, 0)), (1.0, (-0.28, 0, 0))]},
        "RightUpperArm": {"rot": [(0.0, (-0.32, 0, -0.14)), (0.5, (0.30, 0, -0.14)), (1.0, (-0.32, 0, -0.14))]},
        "RightLowerArm": {"rot": [(0.0, (-0.42, 0, 0)), (0.5, (-0.28, 0, 0)), (1.0, (-0.42, 0, 0))]},
    })

    # 3. run (0.64 s cycle - athletic heavy armored stride)
    anims["run"] = _anim(0.64, {
        "Hips": {
            "pos": [(0.0, (0, -0.05, 0)), (0.16, (0, 0.045, 0)), (0.32, (0, -0.05, 0)), (0.48, (0, 0.045, 0)), (0.64, (0, -0.05, 0))],
            "rot": [(0.0, (0.18, 0.11, 0.03)), (0.32, (0.18, -0.11, -0.03)), (0.64, (0.18, 0.11, 0.03))],
        },
        "Spine": {"rot": [(0.0, (0.12, -0.12, 0)), (0.32, (0.12, 0.12, 0)), (0.64, (0.12, -0.12, 0))]},
        "Head": {"rot": [(0.0, (-0.18, 0, 0)), (0.64, (-0.18, 0, 0))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.82, 0, 0.02)), (0.16, (-0.10, 0, 0.02)), (0.32, (0.64, 0, 0.02)), (0.48, (-0.32, 0, 0.02)), (0.64, (-0.82, 0, 0.02))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.28, 0, 0)), (0.16, (0.55, 0, 0)), (0.32, (0.42, 0, 0)), (0.48, (1.22, 0, 0)), (0.64, (0.28, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0.64, 0, -0.02)), (0.16, (-0.32, 0, -0.02)), (0.32, (-0.82, 0, -0.02)), (0.48, (-0.10, 0, -0.02)), (0.64, (0.64, 0, -0.02))]},
        "RightLowerLeg": {"rot": [(0.0, (0.42, 0, 0)), (0.16, (1.22, 0, 0)), (0.32, (0.28, 0, 0)), (0.48, (0.55, 0, 0)), (0.64, (0.42, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.62, 0, 0.18)), (0.32, (-0.72, 0, 0.18)), (0.64, (0.62, 0, 0.18))]},
        "LeftLowerArm": {"rot": [(0.0, (-1.05, 0, 0)), (0.64, (-1.05, 0, 0))]},
        "RightUpperArm": {"rot": [(0.0, (-0.72, 0, -0.18)), (0.32, (0.62, 0, -0.18)), (0.64, (-0.72, 0, -0.18))]},
        "RightLowerArm": {"rot": [(0.0, (-1.05, 0, 0)), (0.64, (-1.05, 0, 0))]},
    })

    # 4-5. turn_left / turn_right (0.6 s)
    for nm, sgn in [("turn_left", 1.0), ("turn_right", -1.0)]:
        anims[nm] = _anim(0.6, {
            "Hips": {"rot": [(0.0, (0, 0, 0)), (0.3, (0.04, sgn * 0.18, -sgn * 0.04)), (0.6, (0, 0, 0))]},
            "UpperChest": {"rot": [(0.0, (0, 0, 0)), (0.25, (0, sgn * 0.25, 0)), (0.6, (0, 0, 0))]},
            "Head": {"rot": [(0.0, (0, 0, 0)), (0.22, (0, sgn * 0.34, 0)), (0.6, (0, 0, 0))]},
            "LeftUpperLeg": {"rot": [(0.0, (0, 0, 0.04)), (0.3, (-0.24 * max(0, sgn), 0, 0.06)), (0.6, (0, 0, 0.04))]},
            "RightUpperLeg": {"rot": [(0.0, (0, 0, -0.04)), (0.3, (-0.24 * max(0, -sgn), 0, -0.06)), (0.6, (0, 0, -0.04))]},
        })

    # 6. jump_start (0.45 s)
    anims["jump_start"] = _anim(0.45, {
        "Hips": {"pos": [(0.0, (0, 0, 0)), (0.14, (0, -0.18, 0)), (0.45, (0, 0.08, 0))]},
        "Spine": {"rot": [(0.0, (0, 0, 0)), (0.14, (0.28, 0, 0)), (0.45, (-0.12, 0, 0))]},
        "LeftUpperLeg": {"rot": [(0.0, (0, 0, 0.04)), (0.14, (-0.75, 0, 0.06)), (0.45, (-0.25, 0, 0.06))]},
        "LeftLowerLeg": {"rot": [(0.0, (0, 0, 0)), (0.14, (0.95, 0, 0)), (0.45, (0.35, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0, 0, -0.04)), (0.14, (-0.75, 0, -0.06)), (0.45, (0.12, 0, -0.06))]},
        "RightLowerLeg": {"rot": [(0.0, (0, 0, 0)), (0.14, (0.95, 0, 0)), (0.45, (0.20, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0, 0, 0.14)), (0.14, (0.45, 0, 0.25)), (0.45, (-0.65, 0, 0.45))]},
        "RightUpperArm": {"rot": [(0.0, (0, 0, -0.14)), (0.14, (0.45, 0, -0.25)), (0.45, (-0.65, 0, -0.45))]},
    })

    # 7. fall_loop (1.0 s)
    anims["fall_loop"] = _anim(1.0, {
        "Hips": {"rot": [(0.0, (0.12, 0, 0)), (0.5, (0.16, 0, 0)), (1.0, (0.12, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (-0.35, 0, 0.72)), (0.5, (-0.28, 0, 0.84)), (1.0, (-0.35, 0, 0.72))]},
        "RightUpperArm": {"rot": [(0.0, (-0.35, 0, -0.72)), (0.5, (-0.28, 0, -0.84)), (1.0, (-0.35, 0, -0.72))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.28, 0, 0.08)), (1.0, (-0.28, 0, 0.08))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.42, 0, 0)), (1.0, (0.42, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0.12, 0, -0.08)), (1.0, (0.12, 0, -0.08))]},
        "RightLowerLeg": {"rot": [(0.0, (0.18, 0, 0)), (1.0, (0.18, 0, 0))]},
        "BackFlapL": {"rot": [(0.0, (-0.35, 0.25, 0)), (1.0, (-0.35, 0.25, 0))]},
        "BackFlapR": {"rot": [(0.0, (-0.35, -0.25, 0)), (1.0, (-0.35, -0.25, 0))]},
    })

    # 8. land (0.55 s - superhero impact absorb)
    anims["land"] = _anim(0.55, {
        "Hips": {"pos": [(0.0, (0, -0.08, 0)), (0.14, (0, -0.32, 0)), (0.55, (0, 0, 0))]},
        "Spine": {"rot": [(0.0, (0.15, 0, 0)), (0.14, (0.48, 0, 0)), (0.55, (0.02, 0, 0))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.45, 0, 0.06)), (0.14, (-1.05, 0, 0.14)), (0.55, (-0.03, 0, 0.04))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.55, 0, 0)), (0.14, (1.35, 0, 0)), (0.55, (0.05, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (-0.45, 0, -0.06)), (0.14, (-0.85, 0, -0.10)), (0.55, (-0.03, 0, -0.04))]},
        "RightLowerLeg": {"rot": [(0.0, (0.55, 0, 0)), (0.14, (1.20, 0, 0)), (0.55, (0.05, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.15, 0, 0.45)), (0.14, (0.28, 0, 0.65)), (0.55, (0.05, 0, 0.14))]},
        "RightUpperArm": {"rot": [(0.0, (-0.35, 0, -0.35)), (0.14, (-0.95, 0, -0.12)), (0.55, (0.05, 0, -0.14))]},
    })

    # 9. crouch_idle (1.8 s)
    anims["crouch_idle"] = _anim(1.8, {
        "Hips": {"pos": [(0.0, (0, -0.34, 0)), (0.9, (0, -0.36, 0)), (1.8, (0, -0.34, 0))]},
        "Spine": {"rot": [(0.0, (0.34, 0, 0)), (1.8, (0.34, 0, 0))]},
        "Head": {"rot": [(0.0, (-0.30, 0, 0)), (1.8, (-0.30, 0, 0))]},
        "LeftUpperLeg": {"rot": [(0.0, (-1.05, 0, 0.14)), (1.8, (-1.05, 0, 0.14))]},
        "LeftLowerLeg": {"rot": [(0.0, (1.42, 0, 0)), (1.8, (1.42, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (-1.05, 0, -0.14)), (1.8, (-1.05, 0, -0.14))]},
        "RightLowerLeg": {"rot": [(0.0, (1.42, 0, 0)), (1.8, (1.42, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (-0.25, 0, 0.24)), (1.8, (-0.25, 0, 0.24))]},
        "RightUpperArm": {"rot": [(0.0, (-0.25, 0, -0.24)), (1.8, (-0.25, 0, -0.24))]},
    })

    # 10. crouch_walk (0.9 s)
    anims["crouch_walk"] = _anim(0.9, {
        "Hips": {"pos": [(0.0, (0, -0.33, 0)), (0.225, (0, -0.30, 0)), (0.45, (0, -0.33, 0)), (0.675, (0, -0.30, 0)), (0.9, (0, -0.33, 0))]},
        "Spine": {"rot": [(0.0, (0.36, 0.05, 0)), (0.45, (0.36, -0.05, 0)), (0.9, (0.36, 0.05, 0))]},
        "Head": {"rot": [(0.0, (-0.32, 0, 0)), (0.9, (-0.32, 0, 0))]},
        "LeftUpperLeg": {"rot": [(0.0, (-1.22, 0, 0.12)), (0.45, (-0.75, 0, 0.12)), (0.9, (-1.22, 0, 0.12))]},
        "LeftLowerLeg": {"rot": [(0.0, (1.35, 0, 0)), (0.45, (1.15, 0, 0)), (0.9, (1.35, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (-0.75, 0, -0.12)), (0.45, (-1.22, 0, -0.12)), (0.9, (-0.75, 0, -0.12))]},
        "RightLowerLeg": {"rot": [(0.0, (1.15, 0, 0)), (0.45, (1.35, 0, 0)), (0.9, (1.15, 0, 0))]},
    })

    # 11. flight_takeoff (0.7 s)
    anims["flight_takeoff"] = _anim(0.7, {
        "Hips": {"pos": [(0.0, (0, -0.14, 0)), (0.25, (0, 0.12, 0)), (0.7, (0, 0.04, 0))]},
        "Spine": {"rot": [(0.0, (0.22, 0, 0)), (0.3, (-0.12, 0, 0)), (0.7, (-0.06, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.2, 0, 0.25)), (0.3, (0.12, 0, 0.56)), (0.7, (0.15, 0, 0.42))]},
        "RightUpperArm": {"rot": [(0.0, (0.2, 0, -0.25)), (0.3, (0.12, 0, -0.56)), (0.7, (0.15, 0, -0.42))]},
        "LeftHand": {"rot": [(0.0, (0, 0, 0)), (0.35, (0, 0, 0.95)), (0.7, (0, 0, 0.85))]},
        "RightHand": {"rot": [(0.0, (0, 0, 0)), (0.35, (0, 0, -0.95)), (0.7, (0, 0, -0.85))]},
        "LeftFoot": {"rot": [(0.0, (0, 0, 0)), (0.7, (0.35, 0, 0))]},
        "RightFoot": {"rot": [(0.0, (0, 0, 0)), (0.7, (0.35, 0, 0))]},
        "BackFlapL": {"rot": [(0.0, (0, 0, 0)), (0.7, (-0.30, 0.22, 0))]},
        "BackFlapR": {"rot": [(0.0, (0, 0, 0)), (0.7, (-0.30, -0.22, 0))]},
    })

    # 12. flight_hover (2.0 s loop - iconic Iron Man palm-stabilized hover!)
    anims["flight_hover"] = _anim(2.0, {
        "Hips": {"pos": [(0.0, (0, 0, 0)), (1.0, (0, 0.04, 0)), (2.0, (0, 0, 0))]},
        "Spine": {"rot": [(0.0, (0.04, 0, 0)), (1.0, (0.01, 0, 0)), (2.0, (0.04, 0, 0))]},
        "Head": {"rot": [(0.0, (-0.04, 0, 0)), (1.0, (-0.01, 0, 0)), (2.0, (-0.04, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.14, 0, 0.42)), (1.0, (0.18, 0, 0.48)), (2.0, (0.14, 0, 0.42))]},
        "LeftLowerArm": {"rot": [(0.0, (-0.18, 0, 0)), (2.0, (-0.18, 0, 0))]},
        "LeftHand": {"rot": [(0.0, (0, 0, 0.78)), (2.0, (0, 0, 0.78))]},
        "RightUpperArm": {"rot": [(0.0, (0.14, 0, -0.42)), (1.0, (0.18, 0, -0.48)), (2.0, (0.14, 0, -0.42))]},
        "RightLowerArm": {"rot": [(0.0, (-0.18, 0, 0)), (2.0, (-0.18, 0, 0))]},
        "RightHand": {"rot": [(0.0, (0, 0, -0.78)), (2.0, (0, 0, -0.78))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.12, 0, 0.06)), (2.0, (-0.12, 0, 0.06))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.20, 0, 0)), (2.0, (0.20, 0, 0))]},
        "LeftFoot": {"rot": [(0.0, (0.35, 0, 0)), (2.0, (0.35, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0.04, 0, -0.06)), (2.0, (0.04, 0, -0.06))]},
        "RightLowerLeg": {"rot": [(0.0, (0.10, 0, 0)), (2.0, (0.10, 0, 0))]},
        "RightFoot": {"rot": [(0.0, (0.35, 0, 0)), (2.0, (0.35, 0, 0))]},
        "BackFlapL": {"rot": [(0.0, (-0.28, 0.18, 0)), (2.0, (-0.28, 0.18, 0))]},
        "BackFlapR": {"rot": [(0.0, (-0.28, -0.18, 0)), (2.0, (-0.28, -0.18, 0))]},
    })

    # 13. flight_forward (1.2 s loop - streamlined supersonic horizontal cruise!)
    anims["flight_forward"] = _anim(1.2, {
        "Hips": {"rot": [(0.0, (1.28, 0, 0)), (0.6, (1.30, 0, 0)), (1.2, (1.28, 0, 0))]},
        "Spine": {"rot": [(0.0, (-0.08, 0, 0)), (1.2, (-0.08, 0, 0))]},
        "Head": {"rot": [(0.0, (-1.12, 0, 0)), (1.2, (-1.12, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.12, 0, 0.24)), (1.2, (0.12, 0, 0.24))]},
        "RightUpperArm": {"rot": [(0.0, (0.12, 0, -0.24)), (1.2, (0.12, 0, -0.24))]},
        "LeftHand": {"rot": [(0.0, (0, 0, 0.92)), (1.2, (0, 0, 0.92))]},
        "RightHand": {"rot": [(0.0, (0, 0, -0.92)), (1.2, (0, 0, -0.92))]},
        "LeftUpperLeg": {"rot": [(0.0, (0.04, 0, 0.03)), (1.2, (0.04, 0, 0.03))]},
        "RightUpperLeg": {"rot": [(0.0, (0.04, 0, -0.03)), (1.2, (0.04, 0, -0.03))]},
        "LeftFoot": {"rot": [(0.0, (0.55, 0, 0)), (1.2, (0.55, 0, 0))]},
        "RightFoot": {"rot": [(0.0, (0.55, 0, 0)), (1.2, (0.55, 0, 0))]},
        "BackFlapL": {"rot": [(0.0, (-0.12, 0.08, 0)), (1.2, (-0.12, 0.08, 0))]},
        "BackFlapR": {"rot": [(0.0, (-0.12, -0.08, 0)), (1.2, (-0.12, -0.08, 0))]},
    })

    # 14. flight_backward (1.0 s)
    anims["flight_backward"] = _anim(1.0, {
        "Hips": {"rot": [(0.0, (-0.36, 0, 0)), (1.0, (-0.36, 0, 0))]},
        "Head": {"rot": [(0.0, (0.28, 0, 0)), (1.0, (0.28, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (-0.55, 0, 0.52)), (1.0, (-0.55, 0, 0.52))]},
        "RightUpperArm": {"rot": [(0.0, (-0.55, 0, -0.52)), (1.0, (-0.55, 0, -0.52))]},
        "BackFlapL": {"rot": [(0.0, (-0.65, 0.42, 0)), (1.0, (-0.65, 0.42, 0))]},
        "BackFlapR": {"rot": [(0.0, (-0.65, -0.42, 0)), (1.0, (-0.65, -0.42, 0))]},
    })

    # 15-16. flight_strafe_left / flight_strafe_right
    for nm, sgn in [("flight_strafe_left", -1.0), ("flight_strafe_right", 1.0)]:
        anims[nm] = _anim(1.0, {
            "Hips": {"rot": [(0.0, (0.14, 0, sgn * 0.42)), (1.0, (0.14, 0, sgn * 0.42))]},
            "Head": {"rot": [(0.0, (-0.10, 0, -sgn * 0.34)), (1.0, (-0.10, 0, -sgn * 0.34))]},
            "LeftUpperArm": {"rot": [(0.0, (0.12, 0, 0.48)), (1.0, (0.12, 0, 0.48))]},
            "RightUpperArm": {"rot": [(0.0, (0.12, 0, -0.48)), (1.0, (0.12, 0, -0.48))]},
            "BackFlapL": {"rot": [(0.0, (-0.32, 0.25, 0)), (1.0, (-0.32, 0.25, 0))]},
            "BackFlapR": {"rot": [(0.0, (-0.32, -0.25, 0)), (1.0, (-0.32, -0.25, 0))]},
        })

    # 17. flight_land (0.85 s - iconic three-point superhero landing!)
    anims["flight_land"] = _anim(0.85, {
        "Hips": {"pos": [(0.0, (0, 0.08, 0)), (0.2, (0, -0.42, 0)), (0.55, (0, -0.38, 0)), (0.85, (0, 0, 0))]},
        "Spine": {"rot": [(0.0, (0.08, 0, 0)), (0.2, (0.62, 0, 0)), (0.55, (0.56, 0, 0)), (0.85, (0.02, 0, 0))]},
        "Head": {"rot": [(0.0, (0, 0, 0)), (0.2, (-0.42, 0, 0)), (0.85, (0, 0, 0))]},
        "RightUpperArm": {"rot": [(0.0, (-0.2, 0, -0.35)), (0.2, (-1.18, 0, -0.10)), (0.55, (-1.10, 0, -0.12)), (0.85, (0.05, 0, -0.14))]},
        "LeftUpperArm": {"rot": [(0.0, (0.1, 0, 0.45)), (0.2, (0.52, 0, 0.62)), (0.85, (0.05, 0, 0.14))]},
        "LeftUpperLeg": {"rot": [(0.0, (-0.1, 0, 0.05)), (0.2, (-1.28, 0, 0.18)), (0.85, (-0.03, 0, 0.04))]},
        "LeftLowerLeg": {"rot": [(0.0, (0.1, 0, 0)), (0.2, (1.55, 0, 0)), (0.85, (0.05, 0, 0))]},
        "RightUpperLeg": {"rot": [(0.0, (0.05, 0, -0.05)), (0.2, (0.15, 0, -0.08)), (0.85, (-0.03, 0, -0.04))]},
        "RightLowerLeg": {"rot": [(0.0, (0.1, 0, 0)), (0.2, (1.25, 0, 0)), (0.85, (0.05, 0, 0))]},
    })

    # 18-19. repulsor_left / repulsor_right (0.45 s crisp snap-aim & recoil)
    for nm, side, sx in [("repulsor_left", "Left", 1.0), ("repulsor_right", "Right", -1.0)]:
        tr = {
            "Spine": {"rot": [(0.0, (0, 0, 0)), (0.10, (0, -sx * 0.22, 0)), (0.20, (-0.06, -sx * 0.28, 0)), (0.45, (0, 0, 0))]},
            f"{side}UpperArm": {"rot": [(0.0, (0, 0, sx * 0.16)), (0.09, (-1.54, 0, sx * 0.08)), (0.16, (-1.68, 0, sx * 0.10)), (0.45, (0.05, 0, sx * 0.14))]},
            f"{side}LowerArm": {"rot": [(0.0, (-0.2, 0, 0)), (0.09, (-0.06, 0, 0)), (0.16, (-0.22, 0, 0)), (0.45, (-0.22, 0, 0))]},
            f"{side}Hand": {"rot": [(0.0, (0, 0, 0)), (0.09, (0, -sx * 1.48, 0)), (0.20, (0, -sx * 1.48, 0)), (0.45, (0, 0, 0))]},
        }
        tr.update(_finger_curl(side, -0.25))  # splayed palm open wide!
        anims[nm] = _anim(0.45, tr)

    # 20. repulsor_dual (0.55 s)
    dual_tr = {
        "Spine": {"rot": [(0.0, (0, 0, 0)), (0.12, (0.06, 0, 0)), (0.22, (-0.12, 0, 0)), (0.55, (0, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0, 0, 0.16)), (0.10, (-1.54, -0.10, 0.08)), (0.20, (-1.70, -0.10, 0.12)), (0.55, (0.05, 0, 0.14))]},
        "RightUpperArm": {"rot": [(0.0, (0, 0, -0.16)), (0.10, (-1.54, 0.10, -0.08)), (0.20, (-1.70, 0.10, -0.12)), (0.55, (0.05, 0, -0.14))]},
        "LeftHand": {"rot": [(0.0, (0, 0, 0)), (0.10, (0, -1.48, 0)), (0.28, (0, -1.48, 0)), (0.55, (0, 0, 0))]},
        "RightHand": {"rot": [(0.0, (0, 0, 0)), (0.10, (0, 1.48, 0)), (0.28, (0, 1.48, 0)), (0.55, (0, 0, 0))]},
    }
    dual_tr.update(_finger_curl("Left", -0.25))
    dual_tr.update(_finger_curl("Right", -0.25))
    anims["repulsor_dual"] = _anim(0.55, dual_tr)

    # 21. repulsor_charge (1.4 s hold/windup - heroic chest thrust + hands forward!)
    chg_tr = {
        "Spine": {"rot": [(0.0, (0, 0, 0)), (0.4, (0.10, 0, 0)), (1.4, (-0.08, 0, 0))]},
        "UpperChest": {"rot": [(0.0, (0, 0, 0)), (0.4, (-0.12, 0, 0)), (1.4, (-0.18, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0, 0, 0.2)), (0.35, (-1.42, -0.25, 0.28)), (1.4, (-1.50, -0.18, 0.20))]},
        "RightUpperArm": {"rot": [(0.0, (0, 0, -0.2)), (0.35, (-1.42, 0.25, -0.28)), (1.4, (-1.50, 0.18, -0.20))]},
        "LeftHand": {"rot": [(0.0, (0, 0, 0)), (0.35, (0, -1.35, 0)), (1.4, (0, -1.45, 0))]},
        "RightHand": {"rot": [(0.0, (0, 0, 0)), (0.35, (0, 1.35, 0)), (1.4, (0, 1.45, 0))]},
        "BackFlapL": {"rot": [(0.0, (0, 0, 0)), (0.4, (-0.42, 0.32, 0)), (1.4, (-0.48, 0.36, 0))]},
        "BackFlapR": {"rot": [(0.0, (0, 0, 0)), (0.4, (-0.42, -0.32, 0)), (1.4, (-0.48, -0.36, 0))]},
    }
    anims["repulsor_charge"] = _anim(1.4, chg_tr)

    # 22. missile_launch (0.9 s - pop open shoulder pods + braced shoulders)
    anims["missile_launch"] = _anim(0.9, {
        "ShoulderPodL": {"pos": [(0.0, (0, 0, 0)), (0.18, (0, 0.055, 0.02)), (0.68, (0, 0.055, 0.02)), (0.9, (0, 0, 0))]},
        "ShoulderPodR": {"pos": [(0.0, (0, 0, 0)), (0.18, (0, 0.055, 0.02)), (0.68, (0, 0.055, 0.02)), (0.9, (0, 0, 0))]},
        "Spine": {"rot": [(0.0, (0, 0, 0)), (0.2, (0.06, 0, 0)), (0.45, (-0.08, 0, 0)), (0.9, (0, 0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0, 0, 0.14)), (0.2, (0.12, 0, 0.34)), (0.9, (0.05, 0, 0.14))]},
        "RightUpperArm": {"rot": [(0.0, (0, 0, -0.14)), (0.2, (0.12, 0, -0.34)), (0.9, (0.05, 0, -0.14))]},
    })

    # 23-24. helmet_open / helmet_close (0.85 s)
    anims["helmet_open"] = _anim(0.85, {
        "Faceplate": {
            "pos": [(0.0, (0, 0, 0)), (0.25, (0, 0.015, 0.042)), (0.85, (0, 0.095, -0.045))],
            "rot": [(0.0, (0, 0, 0)), (0.25, (-0.12, 0, 0)), (0.85, (-1.28, 0, 0))],
        },
        "HelmetJaw": {
            "pos": [(0.0, (0, 0, 0)), (0.4, (0, -0.014, 0.012)), (0.85, (0, -0.024, 0.018))],
            "rot": [(0.0, (0, 0, 0)), (0.85, (0.34, 0, 0))],
        },
    })
    anims["helmet_close"] = _anim(0.85, {
        "Faceplate": {
            "pos": [(0.0, (0, 0.095, -0.045)), (0.6, (0, 0.015, 0.042)), (0.85, (0, 0, 0))],
            "rot": [(0.0, (-1.28, 0, 0)), (0.6, (-0.12, 0, 0)), (0.85, (0, 0, 0))],
        },
        "HelmetJaw": {
            "pos": [(0.0, (0, -0.024, 0.018)), (0.45, (0, -0.014, 0.012)), (0.85, (0, 0, 0))],
            "rot": [(0.0, (0.34, 0, 0)), (0.85, (0, 0, 0))],
        },
    })

    # 25-26. suit_assemble / suit_disassemble (2.4 s staggered cinematic flying-plate lock-in!)
    plates = [
        ("LeftShinPlate", (0.28, -0.18, 0.34), (0.35, 0.5, -0.4), 0.0, 0.85),
        ("RightShinPlate", (-0.28, -0.18, 0.34), (0.35, -0.5, 0.4), 0.05, 0.90),
        ("LeftHipPlate", (0.42, 0.05, 0.16), (0.0, 0.6, -0.5), 0.25, 1.08),
        ("RightHipPlate", (-0.42, 0.05, 0.16), (0.0, -0.6, 0.5), 0.30, 1.12),
        ("LeftGauntlet", (0.44, -0.10, 0.24), (-0.4, 0.3, -0.5), 0.50, 1.32),
        ("RightGauntlet", (-0.44, -0.10, 0.24), (-0.4, -0.3, 0.5), 0.55, 1.38),
        ("ChestPlate", (0.0, 0.18, 0.58), (-0.25, 0.0, 0.0), 0.72, 1.62),
        ("ArcReactorHousing", (0.0, 0.10, 0.42), (0.0, 0.0, 1.57), 0.95, 1.78),
        ("LeftPauldron", (0.46, 0.32, 0.14), (0.2, 0.4, -0.8), 1.05, 1.88),
        ("RightPauldron", (-0.46, 0.32, 0.14), (0.2, -0.4, 0.8), 1.10, 1.94),
        ("HelmetJaw", (0.0, -0.16, 0.30), (0.6, 0.0, 0.0), 1.32, 2.04),
        ("HelmetCrown", (0.0, 0.42, -0.26), (0.4, 0.0, 0.0), 1.36, 2.12),
        ("Faceplate", (0.0, 0.24, 0.56), (-0.65, 0.0, 0.0), 1.58, 2.38),
    ]
    asm_tr: Dict[str, Dict[str, List[Tuple[float, tuple]]]] = {
        "Hips": {"pos": [(0.0, (0, -0.06, 0)), (1.8, (0, 0.0, 0)), (2.4, (0, 0.0, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.0, 0.0, 0.42)), (2.1, (0.05, 0.0, 0.14)), (2.4, (0.05, 0.0, 0.14))]},
        "RightUpperArm": {"rot": [(0.0, (0.0, 0.0, -0.42)), (2.1, (0.05, 0.0, -0.14)), (2.4, (0.05, 0.0, -0.14))]},
    }
    dis_tr: Dict[str, Dict[str, List[Tuple[float, tuple]]]] = {
        "Hips": {"pos": [(0.0, (0, 0, 0)), (2.4, (0, -0.06, 0))]},
        "LeftUpperArm": {"rot": [(0.0, (0.05, 0.0, 0.14)), (2.4, (0.0, 0.0, 0.42))]},
        "RightUpperArm": {"rot": [(0.0, (0.05, 0.0, -0.14)), (2.4, (0.0, 0.0, -0.42))]},
    }
    for bone, off, rot, ts, te in plates:
        mid_off = v_mul(off, 0.22)
        mid_t = lerp(ts, te, 0.72)
        asm_tr[bone] = {
            "pos": [(0.0, off), (ts, off), (mid_t, mid_off), (te, (0, 0, 0)), (2.4, (0, 0, 0))],
            "rot": [(0.0, rot), (ts, rot), (mid_t, v_mul(rot, 0.18)), (te, (0, 0, 0)), (2.4, (0, 0, 0))],
        }
        # Disassemble reverses timing cleanly
        dts, dte = 2.4 - te, 2.4 - ts
        dmid_t = lerp(dts, dte, 0.28)
        dis_tr[bone] = {
            "pos": [(0.0, (0, 0, 0)), (dts, (0, 0, 0)), (dmid_t, mid_off), (dte, off), (2.4, off)],
            "rot": [(0.0, (0, 0, 0)), (dts, (0, 0, 0)), (dmid_t, v_mul(rot, 0.18)), (dte, rot), (2.4, rot)],
        }
    anims["suit_assemble"] = _anim(2.4, asm_tr)
    anims["suit_disassemble"] = _anim(2.4, dis_tr)

    return anims


# ==============================================================================
# Binary glTF 2.0 (.glb) Writer
# ==============================================================================

class BinBuilder:
    def __init__(self):
        self.buf = bytearray()
        self.buffer_views: List[dict] = []
        self.accessors: List[dict] = []

    def _align4(self):
        pad = (4 - (len(self.buf) % 4)) % 4
        if pad:
            self.buf.extend(b"\x00" * pad)

    def add_bytes(self, data: bytes, target: Optional[int] = None) -> int:
        self._align4()
        offset = len(self.buf)
        self.buf.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            bv["target"] = target
        idx = len(self.buffer_views)
        self.buffer_views.append(bv)
        return idx

    def add_accessor(
        self,
        data: bytes,
        component_type: int,
        count: int,
        acc_type: str,
        target: Optional[int] = None,
        min_vals: Optional[list] = None,
        max_vals: Optional[list] = None,
    ) -> int:
        bv_idx = self.add_bytes(data, target)
        acc = {
            "bufferView": bv_idx,
            "componentType": component_type,
            "count": count,
            "type": acc_type,
        }
        if min_vals is not None:
            acc["min"] = min_vals
        if max_vals is not None:
            acc["max"] = max_vals
        idx = len(self.accessors)
        self.accessors.append(acc)
        return idx


def pack_glb(
    names: List[str],
    parents: List[int],
    world_pos: List[Vec3],
    parts: Dict[int, MeshPart],
    tex_blobs: Dict[str, bytes],
    anims: Dict[str, dict],
) -> bytes:
    bb = BinBuilder()

    # Embed images
    images = []
    tex_order = ["mark85_albedo.png", "mark85_orm.png", "mark85_normal.png", "mark85_emissive.png"]
    for tname in tex_order:
        bv = bb.add_bytes(tex_blobs[tname])
        images.append({"bufferView": bv, "mimeType": "image/png", "name": tname})

    samplers = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}]
    textures = [{"sampler": 0, "source": i} for i in range(len(images))]

    # 8 PBR materials
    materials = [
        {
            "name": "Mat_ArmorRed",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicRoughnessTexture": {"index": 1},
                "metallicFactor": 0.96,
                "roughnessFactor": 0.92,
            },
            "normalTexture": {"index": 2, "scale": 0.95},
            "occlusionTexture": {"index": 1, "strength": 0.85},
        },
        {
            "name": "Mat_ArmorGold",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicRoughnessTexture": {"index": 1},
                "metallicFactor": 0.99,
                "roughnessFactor": 0.88,
            },
            "normalTexture": {"index": 2, "scale": 0.85},
            "occlusionTexture": {"index": 1, "strength": 0.80},
        },
        {
            "name": "Mat_MechanicalFrame",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicRoughnessTexture": {"index": 1},
                "metallicFactor": 0.92,
                "roughnessFactor": 1.0,
            },
            "normalTexture": {"index": 2, "scale": 1.1},
            "occlusionTexture": {"index": 1, "strength": 0.95},
        },
        {
            "name": "Mat_ArcReactor",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "metallicFactor": 0.1,
                "roughnessFactor": 0.15,
            },
            "emissiveTexture": {"index": 3},
            "emissiveFactor": [0.75, 1.0, 1.0],
        },
        {
            "name": "Mat_EyeGlow",
            "pbrMetallicRoughness": {"baseColorFactor": [0.75, 0.98, 1.0, 1.0], "metallicFactor": 0.0, "roughnessFactor": 0.1},
            "emissiveFactor": [0.85, 1.0, 1.0],
        },
        {
            "name": "Mat_RepulsorLeft",
            "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.1, "roughnessFactor": 0.15},
            "emissiveTexture": {"index": 3},
            "emissiveFactor": [0.55, 0.96, 1.0],
        },
        {
            "name": "Mat_RepulsorRight",
            "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.1, "roughnessFactor": 0.15},
            "emissiveTexture": {"index": 3},
            "emissiveFactor": [0.55, 0.96, 1.0],
        },
        {
            "name": "Mat_BootThrusters",
            "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.1, "roughnessFactor": 0.15},
            "emissiveTexture": {"index": 3},
            "emissiveFactor": [0.45, 0.94, 1.0],
        },
    ]

    # Mesh primitives
    primitives = []
    total_tris = 0
    for mat_idx in sorted(parts.keys()):
        baked = bake_primitive(parts[mat_idx], crease_deg=58.0)
        if not baked:
            continue
        pos = baked["pos"]
        nrm = baked["nrm"]
        uv = baked["uv"]
        tan = baked["tan"]
        jnt = baked["jnt"]
        wgt = baked["wgt"]
        idx = baked["idx"]
        total_tris += len(idx) // 3

        p_min = [min(p[k] for p in pos) for k in range(3)]
        p_max = [max(p[k] for p in pos) for k in range(3)]

        pos_b = b"".join(struct.pack("<3f", *p) for p in pos)
        nrm_b = b"".join(struct.pack("<3f", *n) for n in nrm)
        uv_b = b"".join(struct.pack("<2f", *u) for u in uv)
        tan_b = b"".join(struct.pack("<4f", *t) for t in tan)
        jnt_b = b"".join(struct.pack("<4B", *j) for j in jnt)
        wgt_b = b"".join(struct.pack("<4f", *w) for w in wgt)
        idx_b = b"".join(struct.pack("<I", i) for i in idx)

        primitives.append({
            "attributes": {
                "POSITION": bb.add_accessor(pos_b, 5126, len(pos), "VEC3", 34962, p_min, p_max),
                "NORMAL": bb.add_accessor(nrm_b, 5126, len(nrm), "VEC3", 34962),
                "TEXCOORD_0": bb.add_accessor(uv_b, 5126, len(uv), "VEC2", 34962),
                "TANGENT": bb.add_accessor(tan_b, 5126, len(tan), "VEC4", 34962),
                "JOINTS_0": bb.add_accessor(jnt_b, 5121, len(jnt), "VEC4", 34962),
                "WEIGHTS_0": bb.add_accessor(wgt_b, 5126, len(wgt), "VEC4", 34962),
            },
            "indices": bb.add_accessor(idx_b, 5125, len(idx), "SCALAR", 34963),
            "material": mat_idx,
        })

    # Nodes: joint nodes 0..N-1, skinned mesh node N
    nodes = []
    local_rest: List[Vec3] = []
    children_map: Dict[int, List[int]] = {i: [] for i in range(len(names))}
    for i, p in enumerate(parents):
        if p >= 0:
            children_map[p].append(i)
            local_rest.append(v_sub(world_pos[i], world_pos[p]))
        else:
            local_rest.append(world_pos[i])
    for i, nm in enumerate(names):
        nd = {"name": nm, "translation": [round(c, 6) for c in local_rest[i]]}
        if children_map[i]:
            nd["children"] = children_map[i]
        nodes.append(nd)

    mesh_node_idx = len(nodes)
    nodes.append({"name": "Mark85ArmorMesh", "mesh": 0, "skin": 0})
    name_to_idx = {nm: i for i, nm in enumerate(names)}

    # Inverse Bind Matrices (column-major identity + -world_pos)
    ibm_b = bytearray()
    for wp in world_pos:
        ibm_b.extend(struct.pack(
            "<16f",
            1.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0,
            -wp[0], -wp[1], -wp[2], 1.0,
        ))
    ibm_acc = bb.add_accessor(bytes(ibm_b), 5126, len(names), "MAT4")
    skins = [{"name": "Mark85Skeleton", "inverseBindMatrices": ibm_acc, "skeleton": 0, "joints": list(range(len(names)))}]

    # Animations
    gltf_anims = []
    for aname, adata in anims.items():
        samplers_a = []
        channels_a = []
        for bone_nm, tracks in adata["tracks"].items():
            if bone_nm not in name_to_idx:
                continue
            bidx = name_to_idx[bone_nm]
            base_t = local_rest[bidx]
            if "rot" in tracks:
                kfs = tracks["rot"]
                ts = [float(k[0]) for k in kfs]
                in_acc = bb.add_accessor(
                    b"".join(struct.pack("<f", t) for t in ts),
                    5126, len(ts), "SCALAR", None, [min(ts)], [max(ts)],
                )
                qs = [q_euler_xyz(*k[1]) for k in kfs]
                out_acc = bb.add_accessor(
                    b"".join(struct.pack("<4f", *q) for q in qs),
                    5126, len(qs), "VEC4",
                )
                sidx = len(samplers_a)
                samplers_a.append({"input": in_acc, "output": out_acc, "interpolation": "LINEAR"})
                channels_a.append({"sampler": sidx, "target": {"node": bidx, "path": "rotation"}})
            if "pos" in tracks:
                kfs = tracks["pos"]
                ts = [float(k[0]) for k in kfs]
                in_acc = bb.add_accessor(
                    b"".join(struct.pack("<f", t) for t in ts),
                    5126, len(ts), "SCALAR", None, [min(ts)], [max(ts)],
                )
                ps = [v_add(base_t, k[1]) for k in kfs]
                out_acc = bb.add_accessor(
                    b"".join(struct.pack("<3f", *p) for p in ps),
                    5126, len(ps), "VEC3",
                )
                sidx = len(samplers_a)
                samplers_a.append({"input": in_acc, "output": out_acc, "interpolation": "LINEAR"})
                channels_a.append({"sampler": sidx, "target": {"node": bidx, "path": "translation"}})
        gltf_anims.append({"name": aname, "samplers": samplers_a, "channels": channels_a})

    bb._align4()
    bin_bytes = bytes(bb.buf)

    gltf = {
        "asset": {"version": "2.0", "generator": "IronMan-Mark85-ProceduralBuilder-1.0"},
        "scene": 0,
        "scenes": [{"name": "Mark85Scene", "nodes": [0, mesh_node_idx]}],
        "nodes": nodes,
        "meshes": [{"name": "Mark85Armor", "primitives": primitives}],
        "skins": skins,
        "materials": materials,
        "textures": textures,
        "images": images,
        "samplers": samplers,
        "animations": gltf_anims,
        "buffers": [{"byteLength": len(bin_bytes)}],
        "bufferViews": bb.buffer_views,
        "accessors": bb.accessors,
    }

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    jpad = (4 - (len(json_bytes) % 4)) % 4
    if jpad:
        json_bytes += b" " * jpad

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    header = struct.pack("<III", 0x46546C67, 2, total_len)
    j_hdr = struct.pack("<II", len(json_bytes), 0x4E4F534A)
    b_hdr = struct.pack("<II", len(bin_bytes), 0x004E4942)
    print(f"Mark85 GLB stats: {len(names)} bones, {total_tris} tris, {len(materials)} mats, {len(gltf_anims)} anims, {total_len/1024:.1f} KB")
    return header + j_hdr + json_bytes + b_hdr + bin_bytes


def main():
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    tex_blobs = generate_textures()
    names, name_to_idx, parents, world_pos = build_skeleton()
    parts = build_mark85_geometry(name_to_idx)
    anims = build_animations()
    glb = pack_glb(names, parents, world_pos, parts, tex_blobs, anims)
    out_path = MODEL_DIR / "mark85.glb"
    out_path.write_bytes(glb)
    print(f"Wrote {out_path} ({len(glb)} bytes)")


if __name__ == "__main__":
    main()
