#!/usr/bin/env python3
"""
Read-only companion texture generator for the real sculpted Mixamo footballer GLB
(assets/models/characters/footballer_human.glb).

STRICT RULE: NEVER modifies or overwrites footballer_human.glb!
Reads bind-pose vertex regions, bone weights, UV coordinates, and the embedded 1024x1024 albedo
to bake:
  1. assets/textures/characters/footballer_region_mask_1024.png
     R = Jersey cloth mask (0..255)
     G = Shorts cloth mask (0..255)
     B = Socks (~128) & Goalkeeper Hands/Gloves (~255) mask
     A = Anatomical ID:
         ~36  = Boots / cleats
         ~128 = Skin (face, neck, forearms, hands, knees — subtly tintable per player)
         ~215 = Hair (subtly tintable per player)
         ~255 = Protected details (eyes sclera/iris, lips, eyebrows — 100% untouched!)
  2. assets/textures/characters/dorsal_digits_atlas_1024.png
     Crisp 1024x1024 pro athletic jersey typography 0..9 (5x2 grid, Lanczos supersampled)
     with clean dark outline for high contrast on any jersey color.
"""

import io
import json
import math
import os
import struct
from typing import Dict, List, Tuple

from PIL import Image, ImageDraw

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GLB_PATH = os.path.join(REPO_ROOT, "assets", "models", "characters", "footballer_human.glb")
OUT_DIR = os.path.join(REPO_ROOT, "assets", "textures", "characters")


def read_accessor(gltf: dict, blob: bytes, acc_idx: int) -> List[Tuple]:
    acc = gltf["accessors"][acc_idx]
    bv = gltf["bufferViews"][acc["bufferView"]]
    off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    ct = acc["componentType"]
    fmt_c = {5126: "f", 5123: "H", 5125: "I", 5121: "B"}[ct]
    sz_c = {5126: 4, 5123: 2, 5125: 4, 5121: 1}[ct]
    cnt_t = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    stride = bv.get("byteStride", cnt_t * sz_c)
    out = []
    for k in range(acc["count"]):
        out.append(struct.unpack_from(f"<{cnt_t}{fmt_c}", blob, off + k * stride))
    return out


def classify_triangle_region(y_mid: float, z_mid: float, x_mid: float, dom_bone: str) -> int:
    """
    Returns integer region category ID for a mesh triangle in bind pose:
      0 = JERSEY
      1 = SHORTS
      2 = SOCKS
      3 = BOOTS
      4 = SKIN_BODY (arms/knees/neck)
      5 = HANDS (skin for outfielders, padded gloves for goalkeepers)
      6 = HEAD_FACE (skin + hair + protected eyes)
    """
    if dom_bone in ("LeftHand", "RightHand"):
        return 5
    if dom_bone in ("Head", "head_end", "headfront"):
        return 6
    if dom_bone == "neck":
        return 6 if y_mid > 1.50 else 0
    if dom_bone in ("LeftFoot", "RightFoot", "LeftToeBase", "RightToeBase") or y_mid < 0.138:
        return 3
    if dom_bone in ("LeftLeg", "RightLeg"):
        return 2 if y_mid < 0.468 else 4
    if dom_bone in ("LeftUpLeg", "RightUpLeg"):
        return 1 if y_mid > 0.562 else 4
    if dom_bone == "Hips":
        return 1 if y_mid < 0.962 else 0
    if dom_bone in ("Spine02", "Spine01", "Spine", "LeftShoulder", "RightShoulder"):
        return 0
    if dom_bone in ("LeftArm", "RightArm"):
        return 0 if y_mid > 1.242 else 4
    if dom_bone in ("LeftForeArm", "RightForeArm"):
        return 4
    return 4


def build_region_mask_1024() -> Tuple[str, Image.Image, Image.Image]:
    if not os.path.isfile(GLB_PATH):
        raise FileNotFoundError(f"Real footballer GLB not found at {GLB_PATH}")

    with open(GLB_PATH, "rb") as f:
        data = f.read()

    jlen = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20 : 20 + jlen].decode("utf-8"))
    blob = data[20 + jlen + 8 :]

    # Extract embedded 1024x1024 albedo image in memory (read-only)
    img0 = gltf["images"][0]
    bv0 = gltf["bufferViews"][img0["bufferView"]]
    img_bytes = blob[bv0.get("byteOffset", 0) : bv0.get("byteOffset", 0) + bv0["byteLength"]]
    albedo_im = Image.open(io.BytesIO(img_bytes)).convert("RGB")
    W, H = albedo_im.size
    alb_px = albedo_im.load()

    prim = gltf["meshes"][0]["primitives"][0]
    pos = read_accessor(gltf, blob, prim["attributes"]["POSITION"])
    uvs = read_accessor(gltf, blob, prim["attributes"]["TEXCOORD_0"])
    jnts = read_accessor(gltf, blob, prim["attributes"]["JOINTS_0"])
    wgts = read_accessor(gltf, blob, prim["attributes"]["WEIGHTS_0"])
    idxs = [x[0] for x in read_accessor(gltf, blob, prim["indices"])]
    nodes = gltf["nodes"]
    skin_joints = [nodes[j].get("name", "") for j in gltf["skins"][0]["joints"]]

    # Rasterize triangle category IDs + bind-pose Y & Z maps in UV space using Pillow polygon rasterizer!
    cat_im = Image.new("L", (W, H), 255)
    y_im = Image.new("L", (W, H), 0)
    z_im = Image.new("L", (W, H), 128)
    d_cat = ImageDraw.Draw(cat_im)
    d_y = ImageDraw.Draw(y_im)
    d_z = ImageDraw.Draw(z_im)

    # Priority order: paint clothing first, then skin/hands/head on top so seams never bleed jersey onto skin
    buckets: Dict[int, List[Tuple[List[Tuple[float, float]], int, int]]] = {c: [] for c in range(7)}

    for t in range(0, len(idxs), 3):
        i0, i1, i2 = idxs[t], idxs[t + 1], idxs[t + 2]
        p0, p1, p2 = pos[i0], pos[i1], pos[i2]
        x_mid = (p0[0] + p1[0] + p2[0]) / 3.0
        y_mid = (p0[1] + p1[1] + p2[1]) / 3.0
        z_mid = (p0[2] + p1[2] + p2[2]) / 3.0

        # Sum bone weights across triangle vertices
        bw_sum: Dict[int, float] = {}
        for vi in (i0, i1, i2):
            for m in range(4):
                w = wgts[vi][m]
                if w > 0.01:
                    b = jnts[vi][m]
                    bw_sum[b] = bw_sum.get(b, 0.0) + w
        dom_b_idx = max(bw_sum.items(), key=lambda kv: kv[1])[0] if bw_sum else 0
        dom_bone = skin_joints[dom_b_idx] if dom_b_idx < len(skin_joints) else ""

        cat = classify_triangle_region(y_mid, z_mid, x_mid, dom_bone)
        poly = [
            ((uvs[i0][0] % 1.0) * (W - 1), (uvs[i0][1] % 1.0) * (H - 1)),
            ((uvs[i1][0] % 1.0) * (W - 1), (uvs[i1][1] % 1.0) * (H - 1)),
            ((uvs[i2][0] % 1.0) * (W - 1), (uvs[i2][1] % 1.0) * (H - 1)),
        ]
        # Skip degenerate wraparound triangles if any UV wraps across 0..1 boundary
        xs_uv = [pt[0] for pt in poly]
        ys_uv = [pt[1] for pt in poly]
        if (max(xs_uv) - min(xs_uv)) > W * 0.45 or (max(ys_uv) - min(ys_uv)) > H * 0.45:
            continue

        y_byte = max(0, min(255, int((y_mid / 1.85) * 255.0)))
        z_byte = max(0, min(255, int(((z_mid + 0.25) / 0.50) * 255.0)))
        buckets[cat].append((poly, y_byte, z_byte))

    # Draw in clean priority order (0=jersey, 1=shorts, 2=socks, 3=boots, 4=skin, 5=hands, 6=head)
    for cat in (0, 1, 2, 3, 4, 5, 6):
        for poly, y_byte, z_byte in buckets[cat]:
            d_cat.polygon(poly, fill=cat)
            d_y.polygon(poly, fill=y_byte)
            d_z.polygon(poly, fill=z_byte)

    cat_px = cat_im.load()
    y_px = y_im.load()
    z_px = z_im.load()

    # Compose exact RGBA region mask refining boundary pixels with original albedo chroma!
    mask_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    m_px = mask_im.load()

    for py in range(H):
        for px in range(W):
            cat = cat_px[px, py]
            if cat == 255:
                continue
            r0, g0, b0 = alb_px[px, py]
            rf, gf, bf = r0 / 255.0, g0 / 255.0, b0 / 255.0
            luma = 0.299 * rf + 0.587 * gf + 0.114 * bf
            cmax = max(rf, gf, bf)
            cmin = min(rf, gf, bf)
            sat = (cmax - cmin) / max(cmax, 1e-4)
            redness = rf - max(gf, bf)
            is_skin_chroma = (
                rf > gf
                and (gf - bf) > 0.052
                and (rf - bf) > 0.095
                and redness < 0.22
                and 0.22 < luma < 0.85
                and 0.14 < sat < 0.48
            )
            is_white_cloth = (luma > 0.44 and sat < 0.16)
            is_red_cloth = (redness > 0.19 and rf > 0.36)

            y_m = (y_px[px, py] / 255.0) * 1.85
            z_m = (z_px[px, py] / 255.0) * 0.50 - 0.25

            out_r, out_g, out_b, out_a = 0, 0, 0, 255

            if cat == 0:  # JERSEY
                if is_skin_chroma and y_m > 1.495 and z_m > -0.04:
                    # Front neckline / throat skin boundary stays untouched skin
                    out_a = 128
                elif is_skin_chroma and y_m < 1.24 and z_m > -0.05:
                    # Lower sleeve cuff skin boundary stays skin
                    out_a = 128
                else:
                    out_r = 255
                    out_a = 16
            elif cat == 1:  # SHORTS
                if is_skin_chroma and y_m < 0.66:
                    out_a = 128
                else:
                    out_g = 255
                    out_a = 16
            elif cat == 2:  # SOCKS
                if is_skin_chroma and y_m > 0.42:
                    out_a = 128
                elif is_red_cloth or is_white_cloth or y_m < 0.44:
                    out_b = 128
                    out_a = 16
                else:
                    out_a = 128
            elif cat == 3:  # BOOTS
                out_a = 36
            elif cat == 4:  # BODY SKIN (forearms, knees)
                if is_white_cloth and y_m > 1.20:
                    # Sleeve hem overlap -> jersey
                    out_r = 255
                    out_a = 16
                elif is_white_cloth and 0.54 < y_m < 0.65:
                    # Shorts hem overlap -> shorts
                    out_g = 255
                    out_a = 16
                elif is_red_cloth and y_m < 0.50:
                    # Top of sock overlap -> socks
                    out_b = 128
                    out_a = 16
                else:
                    out_a = 128
            elif cat == 5:  # HANDS (skin for outfielders, padded gloves for GKs!)
                out_b = 255
                out_a = 128
            elif cat == 6:  # HEAD / FACE / HAIR / EYES
                if y_m < 1.56 and (is_white_cloth or is_red_cloth):
                    # Shirt collar touching lower neck
                    out_r = 255
                    out_a = 16
                elif luma < 0.23 and (y_m > 1.60 or z_m < 0.03):
                    # Hair (crown, temples, nape, sideburns)
                    out_a = 215
                elif 1.615 <= y_m <= 1.715 and z_m > 0.048:
                    # Eyes, sclera, eyebrows, nose/lips detail band -> 100% protected!
                    if not is_skin_chroma:
                        out_a = 255
                    else:
                        out_a = 128
                elif is_skin_chroma:
                    out_a = 128
                else:
                    out_a = 255

            m_px[px, py] = (out_r, out_g, out_b, out_a)

    # 6-pass morphological island dilation so mipmapping never bleeds empty black texels across UV seams
    for _ in range(6):
        src = mask_im.copy()
        s_px = src.load()
        for py in range(1, H - 1):
            for px in range(1, W - 1):
                if s_px[px, py][3] != 0:
                    continue
                for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nb = s_px[px + dx, py + dy]
                    if nb[3] != 0:
                        m_px[px, py] = nb
                        break

    # Fill any remaining background texels with safe protected neutral (0, 0, 0, 255)
    for py in range(H):
        for px in range(W):
            if m_px[px, py][3] == 0:
                m_px[px, py] = (0, 0, 0, 255)

    # Smooth jersey (R) and shorts (G) cloth mask edges slightly so the waist hem is razor-clean (zero saw-tooth!)
    from PIL import ImageFilter
    r_ch, g_ch, b_ch, a_ch = mask_im.split()
    r_ch = r_ch.filter(ImageFilter.GaussianBlur(1.5))
    g_ch = g_ch.filter(ImageFilter.GaussianBlur(1.5))
    mask_im = Image.merge("RGBA", (r_ch, g_ch, b_ch, a_ch))

    os.makedirs(OUT_DIR, exist_ok=True)
    out_mask = os.path.join(OUT_DIR, "footballer_region_mask_1024.png")
    mask_im.save(out_mask, optimize=True)
    return out_mask, albedo_im, mask_im


def _draw_athletic_digit(draw: ImageDraw.ImageDraw, digit: int, x0: int, y0: int, cw: int, ch: int, pad: int, stroke: int, col: int) -> None:
    """Draws crisp modern pro football broadcast jersey numerals 0-9 with bevelled athletic corners."""
    lx = x0 + pad
    rx = x0 + cw - pad
    ty = y0 + pad
    by = y0 + ch - pad
    my = (ty + by) // 2
    t = stroke
    ht = t // 2

    def bar_h(xa: int, xb: int, yc: int) -> None:
        draw.rounded_rectangle([xa, yc - ht, xb, yc + ht], radius=max(4, t // 5), fill=col)

    def bar_v(xc: int, ya: int, yb: int) -> None:
        draw.rounded_rectangle([xc - ht, ya, xc + ht, yb], radius=max(4, t // 5), fill=col)

    if digit == 0:
        bar_h(lx, rx, ty + ht)
        bar_h(lx, rx, by - ht)
        bar_v(lx + ht, ty, by)
        bar_v(rx - ht, ty, by)
    elif digit == 1:
        cx = (lx + rx) // 2 + t // 6
        bar_v(cx, ty, by)
        draw.polygon([(cx - ht, ty), (cx - t - t // 2, ty + t + t // 3), (cx - t // 2, ty + t + t // 2), (cx + ht, ty + t // 2)], fill=col)
        bar_h(cx - t - t // 3, cx + t + t // 3, by - ht)
    elif digit == 2:
        bar_h(lx, rx, ty + ht)
        bar_v(rx - ht, ty, my + ht)
        bar_h(lx, rx, my)
        bar_v(lx + ht, my - ht, by)
        bar_h(lx, rx, by - ht)
    elif digit == 3:
        bar_h(lx, rx, ty + ht)
        bar_h(lx + t // 2, rx, my)
        bar_h(lx, rx, by - ht)
        bar_v(rx - ht, ty, by)
    elif digit == 4:
        bar_v(lx + ht, ty, my + ht)
        bar_h(lx, rx, my + t // 5)
        bar_v(rx - ht - t // 5, ty, by)
    elif digit == 5:
        bar_h(lx, rx, ty + ht)
        bar_v(lx + ht, ty, my + ht)
        bar_h(lx, rx, my)
        bar_v(rx - ht, my - ht, by)
        bar_h(lx, rx, by - ht)
    elif digit == 6:
        bar_h(lx, rx, ty + ht)
        bar_v(lx + ht, ty, by)
        bar_h(lx, rx, my)
        bar_v(rx - ht, my - ht, by)
        bar_h(lx, rx, by - ht)
    elif digit == 7:
        bar_h(lx, rx, ty + ht)
        draw.polygon([
            (rx - t, ty + ht),
            (rx, ty + ht),
            (lx + int((rx - lx) * 0.44) + ht, by),
            (lx + int((rx - lx) * 0.44) - ht, by),
        ], fill=col)
    elif digit == 8:
        bar_h(lx, rx, ty + ht)
        bar_h(lx, rx, my)
        bar_h(lx, rx, by - ht)
        bar_v(lx + ht, ty, by)
        bar_v(rx - ht, ty, by)
    elif digit == 9:
        bar_h(lx, rx, ty + ht)
        bar_v(lx + ht, ty, my + ht)
        bar_h(lx, rx, my)
        bar_v(rx - ht, ty, by)
        bar_h(lx, rx, by - ht)


def build_dorsal_digits_atlas_1024() -> str:
    """
    Renders crisp 1024x1024 athletic dorsal digits atlas (5x2 grid for 0..9):
      R = main crisp digit fill (white ink)
      G = bold dark border outline (for clean legibility on white or dark kits)
      A = combined crisp alpha mask
    Supersampled 2048x2048 -> 1024x1024 Lanczos for razor-sharp edges at close range!
    """
    S = 2048
    cw = S // 5
    ch = S // 2
    fill_im = Image.new("L", (S, S), 0)
    out_im = Image.new("L", (S, S), 0)
    d_fill = ImageDraw.Draw(fill_im)
    d_out = ImageDraw.Draw(out_im)

    for d in range(10):
        col_i = d % 5
        row_i = d // 5
        x0 = col_i * cw
        y0 = row_i * ch
        # Outer dark border stroke drawn thicker first
        _draw_athletic_digit(d_out, d, x0, y0, cw, ch, pad=72, stroke=112, col=255)
        # Inner crisp white fill stroke
        _draw_athletic_digit(d_fill, d, x0, y0, cw, ch, pad=86, stroke=78, col=255)

    fill_1k = fill_im.resize((1024, 1024), Image.Resampling.LANCZOS)
    out_1k = out_im.resize((1024, 1024), Image.Resampling.LANCZOS)

    rgba = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    fp = fill_1k.load()
    op = out_1k.load()
    rp = rgba.load()
    for y in range(1024):
        for x in range(1024):
            fv = fp[x, y]
            ov = op[x, y]
            av = max(fv, ov)
            rp[x, y] = (fv, ov, 0, av)

    os.makedirs(OUT_DIR, exist_ok=True)
    out_path = os.path.join(OUT_DIR, "dorsal_digits_atlas_1024.png")
    rgba.save(out_path, optimize=True)
    return out_path


if __name__ == "__main__":
    mask_path, _, _ = build_region_mask_1024()
    digits_path = build_dorsal_digits_atlas_1024()
    print(f"[build_kit_masks] Generated {mask_path}")
    print(f"[build_kit_masks] Generated {digits_path}")
