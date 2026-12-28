"""Gera as texturas de detalhe do terreno a partir das fases do Odyssey. Roda no Blender:

    blender -b --python tools/smo/detail.py

Saida em godot_project/assets/smo/ (nao versionada):
  detail_albedo.png   variacao de cor de cada material, dividida pela cor media (1,0 = 25%)
  detail_normal.png   RG = normal, B = rugosidade
  water_normal.png    ondas
  skin_albedo.png     texturas do Reino dos Cogumelos, inteiras; A = onde o desenho cobre o original
  skin_normal.png     como detail_normal
  lava.png            lava das cavernas da Lua: R = calor, G = distorcao, BA = normal
As peles ficam na ordem de SKINS, a mesma de SurfaceSkins.Look.
As camadas ficam empilhadas na ordem de LAYERS, a mesma de SurfaceKinds.Detail.
"""

import os
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bfres_data import Archive, enable_addon  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
EXTRACTED = Path(os.environ.get("SMO_EXTRACTED") or ROOT / "build" / "smo_extracted")
OUTPUT = Path(os.environ.get("SMO_OUTPUT") or ROOT / "godot_project" / "assets" / "smo")
SIZE = 512
LAVA = "MoonWorldCaptureParadeStageTexture"
WATER = ("LakeWorldHomeStageTexture", "WaterNrm")

LAYERS = [
    ("grass", "PeachWorldHomeStageTexture", "GroundGrassCarpet00"),
    ("dirt", "PeachWorldHomeStageTexture", "GroundBaseSoil02"),
    ("sand", "SeaWorldHomeStageTexture", "SandGroundBeach00"),
    ("rock", "WaterfallWorldHomeStageTexture", "RockWallBase00"),
    ("stone", "PeachWorldHomeStageTexture", "RockBase00"),
    ("marble", "PeachWorldHomeStageTexture", "MarbleWhite00"),
    ("plaster", "CapWorldHomeStageTexture", "WallStone00"),
    ("wood", "PeachWorldHomeStageTexture", "Wood00_AT"),
    ("metal", "CapWorldHomeStageTexture", "MetalBlack00"),
    ("snow", "SnowWorldHomeStageTexture", "SnowOut00"),
    ("ice", "SnowWorldHomeStageTexture", "SnowIceOut01"),
    ("fabric", "PeachWorldHomeStageTexture", "Velvet00"),
]

CASTLE, STAGE = "PeachWorldCastleTexture", "PeachWorldHomeStageTexture"
SKINS = [
    ("white_brick", STAGE, "Brick00_AT"),
    ("yellow_brick", STAGE, "Brick01_AT"),
    ("rough_brick", STAGE, "TileBaseBrick00"),
    ("pink_brick", STAGE, "WallTile00"),
    ("blocks", STAGE, "Stone02_AT"),
    ("slabs", STAGE, "TileGround00"),
    ("roof", STAGE, "Roof02_AT"),
    ("plaster", STAGE, "Stone00_AT"),
    ("marble", STAGE, "MarbleWhite00"),
    ("checker", CASTLE, "MarbleCheckFloor00"),
    ("clouds", CASTLE, "FrescoCloudWall00"),
    ("carpet", CASTLE, "Velvet00"),
    ("planks", STAGE, "Wood00_AT"),
    ("sun", CASTLE, "CarpetSun00"),
    ("peach_window", CASTLE, "StainedGlass00_AT"),
    ("peach_round", CASTLE, "StainedGlass00_AT"),
]

IMPORT = """[remap]

importer="{importer}"
type="{type}"

[params]

{extra}compress/mode=2
compress/high_quality={high}
mipmaps/generate=true
mipmaps/limit=-1
"""


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055)


def fit(pixels):
    height, width = pixels.shape[:2]
    if height >= SIZE and width >= SIZE:
        fy, fx = height // SIZE, width // SIZE
        return pixels[:SIZE * fy, :SIZE * fx].reshape(SIZE, fy, SIZE, fx, -1).mean((1, 3))
    return np.repeat(np.repeat(pixels, SIZE // height, 0), SIZE // width, 1)


def resample(pixels, box, size=SIZE):
    """Recorta box = (x0, y0, x1, y1), em fracoes da imagem, para size x size (bilinear)."""
    height, width = pixels.shape[:2]
    steps = (np.arange(size) + 0.5) / size
    x = np.clip((box[0] + (box[2] - box[0]) * steps) * width - 0.5, 0, width - 1.001)
    y = np.clip((box[1] + (box[3] - box[1]) * steps) * height - 0.5, 0, height - 1.001)
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = (x - x0)[None, :, None], (y - y0)[:, None, None]
    x1, y1 = np.minimum(x0 + 1, width - 1), np.minimum(y0 + 1, height - 1)
    top = pixels[y0][:, x0] * (1 - fx) + pixels[y0][:, x1] * fx
    bottom = pixels[y1][:, x0] * (1 - fx) + pixels[y1][:, x1] * fx
    return top * (1 - fy) + bottom * fy


def shape_skin(name, albedo, normal, rough):
    """Desenhos que entram no lugar de outro: so a parte certa, no contorno do original."""
    alpha = np.ones((SIZE, SIZE, 1), np.float32)
    if name == "sun":
        # O SM64 guarda um quarto do tapete e espelha
        box = (0.045, 0.045, 0.5, 0.5)
    elif name.startswith("peach"):
        y, x = (np.mgrid[0:SIZE, 0:SIZE] + 0.5) / SIZE
        if name == "peach_round":
            box = (0.19, 0.28, 0.79, 0.60)
            distance = np.hypot((x - 0.5) / 0.43, (y - 0.5) / 0.43)
        else:
            box = (0.19, 0.27, 0.79, 0.62)
            distance = np.where(y < 0.55, np.hypot((x - 0.5) / 0.37, (y - 0.55) / 0.42), np.abs(x - 0.5) / 0.37)
        alpha = np.clip((1.0 - distance) * 40, 0, 1)[..., None].astype(np.float32)
    else:
        return np.dstack([fit(albedo)[..., :3], alpha]), fit(normal), None if rough is None else fit(rough)
    return (np.dstack([resample(albedo, box)[..., :3], alpha]), resample(normal, box),
            None if rough is None else resample(rough, box))


def save(name, pixels):
    height, width = pixels.shape[:2]
    rgba = np.ones((height, width, 4), np.float32)
    rgba[..., :pixels.shape[2]] = pixels
    image = bpy.data.images.new(name, width, height, alpha=pixels.shape[2] == 4, is_data=True)
    image.pixels.foreach_set(np.flipud(rgba).ravel())
    image.filepath_raw = str(OUTPUT / f"{name}.png")
    image.file_format = "PNG"
    image.save()
    array = name.startswith(("detail", "skin"))
    layers = SKINS if name.startswith("skin") else LAYERS
    (OUTPUT / f"{name}.png.import").write_text(IMPORT.format(
        importer="2d_array_texture" if array else "texture",
        type="CompressedTexture2DArray" if array else "CompressedTexture2D",
        extra=f"slices/horizontal=1\nslices/vertical={len(layers)}\n" if array else "",
        high="true" if name in ("detail_normal", "skin_normal", "skin_albedo") else "false"), encoding="utf-8", newline="\n")
    print(f"{name}.glb: {width}x{height}", flush=True)


def save_lava():
    found = Archive(EXTRACTED, LAVA).textures({"LavaHot_alb", "LavaHot_ind", "LavaHot_nrm"}, as_stored=True)
    heat, pull, normal = (found[f"LavaHot_{kind}"] for kind in ("alb", "ind", "nrm"))
    save("lava", np.dstack([heat[..., 0], pull[..., 0], normal[..., 0], normal[..., 1]]).astype(np.float32))


def main():
    enable_addon()
    OUTPUT.mkdir(parents=True, exist_ok=True)
    save_lava()
    if "--lava" in sys.argv:
        return
    wanted = {}
    for _, archive, texture in LAYERS + SKINS:
        wanted.setdefault(archive, set()).update(f"{texture}_{suffix}" for suffix in ("alb", "nrm", "rgh"))
    wanted.setdefault(WATER[0], set()).add(WATER[1])
    textures = {archive: Archive(EXTRACTED, archive).textures(names) for archive, names in wanted.items()}

    albedos, normals = [], []
    for name, archive, texture in LAYERS:
        found = textures[archive]
        color = srgb_to_linear(fit(found[f"{texture}_alb"])[..., :3].astype(np.float64))
        ratio = color / np.maximum(color.mean((0, 1)), 1e-4)
        albedos.append(linear_to_srgb(np.clip(ratio * 0.25, 0, 1)))
        normal = fit(found[f"{texture}_nrm"])[..., :3]
        rough = found.get(f"{texture}_rgh")
        rough = np.full((SIZE, SIZE), 0.8) if rough is None else fit(rough)[..., 0]
        # So a variacao: cada material tem a propria rugosidade media
        rough = np.clip(0.5 + (rough - rough.mean()), 0, 1)
        normals.append(np.dstack([normal[..., 0], normal[..., 1], rough]))
    save("detail_albedo", np.concatenate(albedos).astype(np.float32))
    save("detail_normal", np.concatenate(normals).astype(np.float32))

    albedos, normals = [], []
    for name, archive, texture in SKINS:
        found = textures[archive]
        albedo, normal, rough = shape_skin(name, found[f"{texture}_alb"], found[f"{texture}_nrm"],
                                           found.get(f"{texture}_rgh"))
        rough = np.full((SIZE, SIZE), 0.5) if rough is None else np.clip(0.5 + rough[..., 0] - rough[..., 0].mean(), 0, 1)
        albedos.append(albedo)
        normals.append(np.dstack([normal[..., 0], normal[..., 1], rough]))
    save("skin_albedo", np.concatenate(albedos).astype(np.float32))
    save("skin_normal", np.concatenate(normals).astype(np.float32))
    save("water_normal", fit(textures[WATER[0]][WATER[1]])[..., :3].astype(np.float32))


main()
