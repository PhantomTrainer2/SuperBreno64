"""A Peach, o Yoshi e o Luigi de Mario 64, vestidos nos esqueletos do Odyssey.

A Peach e o Yoshi sao os do proprio SM64: as pecas e as cores de vendor/sm64ex/actors e as
texturas da ROM do jogador. O Luigi nao existe naquele jogo: e o traje de Mario 64 do Odyssey,
de verde, com um L no bone e no corpo mais alto e magro dele.
"""

import json
import re
import struct
from dataclasses import dataclass, field
from types import SimpleNamespace

import numpy as np

from sm64_anims import SM64, Puppet, _turn, _turn_between, read_animations

UNIT = 0.25  # A escala dos dois em geo.inc.c, em centimetros
TEXTURE_ZOOM = 6
ATLAS_GAP = 4
CLOSED_EYES = {"peach": 3, "yoshi": 1}  # Qual das opcoes da cabeca pisca


# --- Leitura do SM64 --------------------------------------------------------


def decompress(data, start):
    """MIO0"""
    size, packed, raw = struct.unpack_from(">III", data, start + 4)
    out, bits, packed, raw = bytearray(), 0, start + packed, start + raw
    while len(out) < size:
        if data[start + 16 + bits // 8] >> (7 - bits % 8) & 1:
            out.append(data[raw])
            raw += 1
        else:
            word = struct.unpack_from(">H", data, packed)[0]
            packed += 2
            for _ in range((word >> 12) + 3):
                out.append(out[-(word & 0xFFF) - 1])
        bits += 1
    return bytes(out)


def read_textures(actor):
    """nome do arquivo -> imagem [altura, largura, 4], da ROM"""
    rom = (SM64 / "baserom.us.z64").read_bytes()
    banks, result = {}, {}
    for path, info in json.loads(re.sub(r"//.*", "", (SM64 / "assets.json").read_text())).items():
        if path.startswith(f"actors/{actor}/") and path.endswith(".rgba16.png"):
            width, height, size, places = info
            bank, offset = places["us"]
            if bank not in banks:
                banks[bank] = decompress(rom, bank)
            texel = np.frombuffer(banks[bank], ">u2", size // 2, offset).reshape(height, width).astype(int)
            channels = [(texel >> shift & 31) / 31.0 for shift in (11, 6, 1)] + [texel & 1]
            result[path.split("/")[-1].removesuffix(".rgba16.png")] = np.stack(channels, 2).astype(np.float32)
    return result


@dataclass
class Piece:
    """Uma parte animada: o que ela desenha, em suas proprias coordenadas."""
    parent: int
    offset: tuple
    lists: list = field(default_factory=list)
    choices: list = field(default_factory=list)  # So uma destas aparece de cada vez


class Actor:
    def __init__(self, name, layout):
        folder = SM64 / "actors" / name
        # O preprocessador nao passou por aqui: vale a versao americana
        text = re.sub(r"//.*", "", (folder / "model.inc.c").read_text())
        self.arrays = dict(re.findall(r"(\w+)\[\]\s*=\s*\{(.*?)\n\};", text, re.S))
        self.lights = {light: np.array([int(n, 0) for n in body.split(",")[3:6]]) / 255.0
                       for light, body in re.findall(r"Lights1 (\w+)\s*=\s*gdSPDefLights1\((.*?)\)", text, re.S)}
        self.textures = {array: re.search(r"/(\w+)\.rgba16", body)[1] for array, body in self.arrays.items() if ".rgba16" in body}
        self.pieces = self._read_layout((folder / "geo.inc.c").read_text(), layout)
        self.animations = {}
        for path in (folder / "anims").glob("anim_*.inc.c"):
            self.animations.update(read_animations(path.read_text()))
        table = re.findall(r"&(\w+)", (folder / "anims" / "table.inc.c").read_text())
        self.animations = [self.animations[animation] for animation in table]

    def _read_layout(self, text, layout):
        body = re.search(rf"{layout}\[\]\s*=\s*\{{(.*?)\n\}};", text, re.S)[1]
        pieces, stack, last = [], [], None
        for command, arguments in re.findall(r"GEO_(\w+)\((.*?)\)", body):
            arguments = [argument.strip() for argument in arguments.split(",")]
            if command == "OPEN_NODE":
                stack.append(last)
            elif command == "CLOSE_NODE":
                last = stack.pop()
            elif command == "ANIMATED_PART":
                parent = next((node for node in reversed(stack) if isinstance(node, int)), -1)
                drawn = [] if arguments[4] == "NULL" else [arguments[4]]
                last = len(pieces)
                pieces.append(Piece(parent, tuple(int(n) for n in arguments[1:4]), drawn))
            else:
                if command == "DISPLAY_LIST":
                    owner = next(node for node in reversed(stack) if isinstance(node, int))
                    pieces[owner].choices.append(arguments[1])
                last = command
        return pieces

    def draw(self, name, state=None):
        """[(textura ou None, repete, cor, vertices [3, 8])]: posicao, normal e uv de cada triangulo"""
        state = state if state is not None else {"on": False, "image": None, "color": np.ones(3), "loaded": {}, "wrap": False}
        triangles = []
        for command, arguments in re.findall(r"gs(\w+)\((.*?)\),?\s*\n", self.arrays[name] + "\n"):
            arguments = [argument.strip() for argument in arguments.split(",")]
            if command in ("SPDisplayList", "SPBranchList"):
                triangles += self.draw(arguments[0], state)
            elif command == "SPTexture":
                state["on"] = arguments[-1] == "G_ON"
            elif command == "DPSetTextureImage":
                state["image"] = self.textures[arguments[-1]]
            elif command == "DPSetTile" and arguments[4] == "G_TX_RENDERTILE":
                state["wrap"] = "WRAP" in arguments[9]  # So na horizontal
            elif command == "SPLight" and arguments[1] == "1":
                state["color"] = self.lights[arguments[0].strip("&").removesuffix(".l")]
            elif command == "SPVertex":
                rows = re.findall(r"\{\{\{(.*?)\}, *0, *\{(.*?)\}, *\{(.*?)\}\}\}", self.arrays[arguments[0]])
                for i, row in enumerate(rows[: int(arguments[1])]):
                    position, uv, normal = ([int(n, 0) for n in part.split(",")] for part in row)
                    normal = [n - 256 if n > 127 else n for n in normal[:3]]
                    state["loaded"][int(arguments[2]) + i] = np.array([*position, *normal, *(n / 32.0 for n in uv)], float)
            elif command in ("SP1Triangle", "SP2Triangles"):
                corners = [int(n, 0) for n in arguments]
                for start in range(0, len(corners), 4):
                    triangles.append((state["image"] if state["on"] else None, state["wrap"], tuple(state["color"]),
                                      np.array([state["loaded"][n] for n in corners[start : start + 3]])))
        return triangles


# --- Texturas ---------------------------------------------------------------


def bake(image, wrap, color, low, high):
    """O pedaco da textura que os triangulos usam, com as repeticoes, ampliado e ja colorido."""
    if image is None:
        return np.ones((4, 4, 4), np.float32) * [*color, 1.0]
    height, width = image.shape[:2]
    size = np.maximum(np.ceil((high - low) * TEXTURE_ZOOM).astype(int), 1)
    u = low[0] + (np.arange(size[0]) + 0.5) / TEXTURE_ZOOM - 0.5
    v = low[1] + (np.arange(size[1]) + 0.5) / TEXTURE_ZOOM - 0.5
    x, y = np.floor(u).astype(int), np.floor(v).astype(int)
    fx, fy = (u - x)[None, :, None], (v - y)[:, None, None]

    def texel(dy, dx):
        column = (x + dx) % width if wrap else np.clip(x + dx, 0, width - 1)
        return image[np.clip(y + dy, 0, height - 1)][:, column]

    pixels = (texel(0, 0) * (1 - fx) + texel(0, 1) * fx) * (1 - fy) + (texel(1, 0) * (1 - fx) + texel(1, 1) * fx) * fy
    pixels = pixels * [*color, 1.0]
    pixels[..., 3] = 1.0
    return pixels


def pack(cells):
    """Junta as imagens em uma so: (atlas, [canto de cada uma])"""
    order = sorted(range(len(cells)), key=lambda i: -cells[i].shape[0])
    width = 64
    while width < max(cell.shape[1] for cell in cells) + 2 * ATLAS_GAP or width ** 2 < 1.4 * sum(cell.shape[0] * cell.shape[1] for cell in cells):
        width *= 2
    corners, x, y, shelf = {}, 0, 0, 0
    for i in order:
        height, across = np.array(cells[i].shape[:2]) + 2 * ATLAS_GAP
        if x + across > width:
            x, y, shelf = 0, y + shelf, 0
        corners[i] = (x + ATLAS_GAP, y + ATLAS_GAP)
        x, shelf = x + across, max(shelf, height)
    height = 64
    while height < y + shelf:
        height *= 2
    atlas = np.ones((height, width, 4), np.float32)
    for i, cell in enumerate(cells):
        x, y = corners[i]
        # A borda se repete, para a cor da vizinha nao vazar com a distancia
        around = np.pad(cell, ((ATLAS_GAP, ATLAS_GAP), (ATLAS_GAP, ATLAS_GAP), (0, 0)), mode="edge")
        atlas[y - ATLAS_GAP : y - ATLAS_GAP + around.shape[0], x - ATLAS_GAP : x - ATLAS_GAP + around.shape[1]] = around
    return atlas, corners


# --- Pose -------------------------------------------------------------------


class Doll:
    """As pecas do SM64 em pe na pose de descanso do Odyssey, em centimetros."""

    def __init__(self, actor, size, bones):
        self.actor, self.size, self.bones = actor, size, {bone.name: bone.rest_world[:3, 3] for bone in bones}
        self.parents = [piece.parent for piece in actor.pieces]
        self.turns, self.places = Puppet([(piece.parent, piece.offset) for piece in actor.pieces], UNIT * size).pose(actor.animations[0], 0)
        self.stretch = np.ones(len(actor.pieces))

    def children(self, piece):
        found = [piece]
        for i, parent in enumerate(self.parents):
            if parent in found:
                found.append(i)
        return found

    def turn(self, piece, rotation):
        """Gira a peca e tudo o que ela segura."""
        for i in self.children(piece):
            self.places[i] = self.places[piece] + rotation @ (self.places[i] - self.places[piece])
            self.turns[i] = rotation @ self.turns[i]

    def move(self, piece, place):
        offset = np.array(place, float) - self.places[piece]
        for i in self.children(piece):
            self.places[i] = self.places[i] + offset

    def limb(self, pieces, places):
        """Estica um braco ou uma perna por estes pontos; a ultima peca segue reta."""
        first = pieces[0]
        self.turn(first, _turn_between(self.turns[first][:, 0], np.subtract(places[1], places[0])))
        for i, piece in enumerate(pieces):
            self.move(piece, places[i])
            self.turns[piece] = self.turns[first]
            if i + 1 < len(pieces):
                length = np.linalg.norm(np.multiply(self.actor.pieces[pieces[i + 1]].offset, UNIT * self.size))
                self.stretch[piece] = np.linalg.norm(np.subtract(places[i + 1], places[i])) / length

    def put(self, piece, points, normals):
        points = points * UNIT * self.size * [self.stretch[piece], 1, 1]
        normals = normals / [self.stretch[piece], 1, 1]
        return points @ self.turns[piece].T + self.places[piece], normals @ self.turns[piece].T


def tilt(degrees):
    """Para a frente"""
    return _turn(np.array([1.0, 0.0, 0.0]), np.radians(degrees))


WAIST_TOP = 101.0  # Onde a saia da Peach comeca
PEACH_BONES = {1: "Hip", 2: "Spine2", 3: "Head", 5: "Head", 6: "Head", 7: "Head", 9: "ArmL1", 10: "ArmL2", 11: "HandL", 12: "ArmL1",
               14: "ArmR1", 15: "ArmR2", 16: "HandR", 17: "ArmR1", 18: "Neck", 20: "Hip"}
YOSHI_BONES = {1: "Hip", 2: "Spine2", 3: "Head", 5: "Head", 7: "ArmL1", 8: "ArmL2", 9: "HandL", 11: "ArmR1", 12: "ArmR2", 13: "HandR",
               15: "LegL1", 16: "LegL2", 17: "FootL", 19: "Tail", 21: "LegR1", 22: "LegR2", 23: "FootR"}


def pose_peach(doll):
    bones = doll.bones
    doll.move(0, [0, doll.places[0][1], 0])
    for shoulder, pieces, skin, side in ((8, (9, 10, 11), 12, "L"), (13, (14, 15, 16), 17, "R")):
        doll.move(shoulder, bones["Arm" + side + "1"])
        doll.limb(pieces, [bones["Arm" + side + "1"], bones["Arm" + side + "2"], bones["Hand" + side]])
        doll.turns[skin], doll.places[skin], doll.stretch[skin] = (values[pieces[0]] for values in (doll.turns, doll.places, doll.stretch))


def pose_yoshi(doll):
    """O do SM64 anda deitado; o do Odyssey tem o corpo do Mario, em pe."""
    bones = doll.bones
    doll.move(0, [0, 58, -4])
    neck, tail = doll.turns[2].copy(), doll.turns[19].copy()
    feet = doll.turns[17].copy(), doll.turns[23].copy()
    doll.turn(1, tilt(-62))
    doll.turn(2, neck @ doll.turns[2].T)
    doll.turn(2, tilt(-12))
    doll.turn(3, tilt(12))
    ahead = doll.turns[3][:, 1]  # No primeiro quadro ele olha um pouco para o lado
    doll.turn(3, _turn(np.array([0.0, 1.0, 0.0]), -np.arctan2(ahead[0], ahead[2])))
    doll.turn(19, tail @ doll.turns[19].T)
    for pieces, side in (((7, 8, 9), "L"), ((11, 12, 13), "R")):
        doll.limb(pieces, [bones["Arm" + side + "1"], bones["Arm" + side + "2"], bones["Hand" + side]])
    for pieces, side, foot in (((15, 16, 17), "L", feet[0]), ((21, 22, 23), "R", feet[1])):
        hip, ankle = bones["Leg" + side + "1"] + [0, 6, 0], bones["Foot" + side] + [0, 7, 0]
        doll.limb(pieces, [hip, (hip + ankle) / 2, ankle])
        doll.turns[pieces[2]] = foot


ACTORS = {"peach": ("peach_geo_000098", 1.04, PEACH_BONES, pose_peach), "yoshi": ("yoshi_geo", 0.85, YOSHI_BONES, pose_yoshi)}


# --- Malhas -----------------------------------------------------------------


def borrow_weights(points, shape, near=6):
    """Os pesos dos vertices mais proximos de uma malha do Odyssey: (ossos, pesos)"""
    bones, weights = np.zeros((len(points), 4), int), np.zeros((len(points), 4))
    for i, point in enumerate(points):
        away = np.linalg.norm(shape.position - point, axis=1)
        closest = np.argsort(away)[:near]
        total = {}
        for vertex in closest:
            for bone, weight in zip(shape.bones[vertex], shape.weights[vertex]):
                total[bone] = total.get(bone, 0.0) + weight / (away[vertex] + 1.0)
        best = sorted(total, key=total.get)[-4:]
        for slot, bone in enumerate(best):
            bones[i, slot], weights[i, slot] = bone, total[bone]
    return bones, weights / weights.sum(1, keepdims=True)


def build_actor(name, bones, textures, skirt):
    """As malhas do SM64, por grupo; as texturas novas entram em textures com o nome de cada grupo."""
    layout, size, owners, pose = ACTORS[name]
    actor, images = Actor(name, layout), read_textures(name)
    doll = Doll(actor, size, bones)
    pose(doll)
    index = {bone.name: i for i, bone in enumerate(bones)}
    groups = {}
    for i, piece in enumerate(actor.pieces):
        drawn = [("Body", triangles) for triangles in map(actor.draw, piece.lists)]
        if piece.choices:
            drawn += [("Eyelid", actor.draw(piece.choices[0])), ("EyelidClosed", actor.draw(piece.choices[CLOSED_EYES[name]]))]
        for group, triangles in drawn:
            for image, wrap, color, corners in triangles:
                if image == "peach_crown_jewel":  # A coroa sai da cabeca quando ela a joga
                    if group == "EyelidClosed":
                        continue
                    group_here = "Cap"
                else:
                    group_here = group
                groups.setdefault(group_here, []).append((i, (image, wrap, color), corners))
    shapes = {}
    for group, triangles in groups.items():
        looks = {}
        for _, look, corners in triangles:
            low, high = looks.get(look, (np.full(2, np.inf), np.full(2, -np.inf)))
            looks[look] = (np.minimum(low, corners[:, 6:].min(0)), np.maximum(high, corners[:, 6:].max(0)))
        cells = [bake(images.get(image), wrap, color, *looks[image, wrap, color]) for image, wrap, color in looks]
        atlas, places = pack(cells)
        textures[f"{name}_{group}"] = atlas
        height, width = atlas.shape[:2]
        shape = {key: [] for key in ("position", "normal", "uv", "bones", "weights")}
        for i, look, corners in triangles:
            position, normal = doll.put(i, corners[:, :3], corners[:, 3:6])
            order = list(looks).index(look)
            if look[0] is None:
                uv = np.full((3, 2), 2.0)
            else:
                uv = (corners[:, 6:] - looks[look][0]) * TEXTURE_ZOOM
            shape["uv"].append((uv + places[order]) / [width, height])
            shape["position"].append(position)
            shape["normal"].append(normal / np.linalg.norm(normal, axis=1, keepdims=True))
            owner, weight = np.zeros((3, 4), int), np.zeros((3, 4))
            owner[:, 0], weight[:, 0] = index[owners[i]], 1.0
            if name == "yoshi" and i == 2:
                # O pescoco dobra: a base fica no peito e a ponta segue a cabeca
                along = np.clip((corners[:, 0] / actor.pieces[3].offset[0] - 0.1) / 0.6, 0, 1)
                owner[:, 1], weight[:, 0], weight[:, 1] = index["Head"], 1 - along, along
            elif name == "peach" and i in (1, 20):
                if i == 1:  # O quadril fica por dentro da saia, sem furar
                    position[:, [0, 2]] *= np.clip(1 - (WAIST_TOP - position[:, 1:2]) / 60, 0.7, 1)
                owner, weight = borrow_weights(position, skirt)
            shape["bones"].append(owner)
            shape["weights"].append(weight)
        count = len(triangles) * 3
        shapes[group] = [SimpleNamespace(**{key: np.concatenate(value) for key, value in shape.items()},
                                         triangles=np.arange(count).reshape(-1, 3))]
    return shapes


# --- Luigi ------------------------------------------------------------------

GREEN = np.array([0.02, 0.50, 0.08])
# Para cada osso do Mario de 64: o tamanho (largura, altura, fundo) no corpo do Luigi. Os
# pedacos de braco e perna ainda esticam ate a junta seguinte.
SLIM = {"Head": (0.93, 1.07, 0.95), "Hand": (0.94, 0.94, 0.94), "Foot": (0.96, 0.96, 1.0)}
CHAIN = {"LegL1": "LegL2", "LegL2": "FootL", "LegR1": "LegR2", "LegR2": "FootR",
         "ArmL1": "ArmL2", "ArmL2": "HandL", "ArmR1": "ArmR2", "ArmR2": "HandR"}
WAIST = 0.9
HEAD_LIFT = 5.0


def build_luigi(groups, source, bones):
    """O traje de Mario 64, ja montado no esqueleto dele, passa junta por junta para o do Luigi."""
    index = {bone.name: i for i, bone in enumerate(bones)}
    here = {bone.name: bone.rest_world[:3, 3] for bone in source}
    there = {bone.name: bone.rest_world[:3, 3] for bone in bones}
    maps, owners = [], []
    for bone in source:
        name = bone.name if bone.name in there else re.match(r"Head|HandL|HandR|(?=)", bone.name)[0] or "Spine2"
        size = np.array(next((value for start, value in SLIM.items() if name.startswith(start)), (WAIST, 1.0, WAIST)), float)
        if name in CHAIN:
            before, after = here[CHAIN[name]] - here[name], there[CHAIN[name]] - there[name]
            axis = np.argmax(np.abs(after))
            size[:] = WAIST
            size[axis] = after[axis] / before[axis]
        elif name in ("Hip", "JointRoot", "Spine1", "Spine2"):
            size[1] = (there["Spine2"] - there["LegL1"])[1] / (here["Spine2"] - here["LegL1"])[1]
        maps.append((here[name], size, there[name] + ([0, HEAD_LIFT, 0] if name == "Head" else 0)))
        owners.append(index[name])
    result = {}
    for group, shapes in groups.items():
        for shape in shapes:
            position, normal = np.zeros_like(shape.position, float), np.zeros_like(shape.normal, float)
            for slot in range(shape.bones.shape[1]):
                for bone in np.unique(shape.bones[:, slot]):
                    chosen = shape.bones[:, slot] == bone
                    weight = shape.weights[chosen, slot][:, None]
                    old, size, new = maps[bone]
                    position[chosen] += ((shape.position[chosen] - old) * size + new) * weight
                    normal[chosen] += shape.normal[chosen] / size * weight
            shape.position = position / shape.weights.sum(1, keepdims=True)
            shape.normal = normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
            shape.bones = np.array(owners)[shape.bones]
        result[group] = shapes
    return result


def dress_in_green(pixels):
    """So o vermelho vivo: o cabelo tambem e avermelhado, mas escuro."""
    red = np.clip((pixels[..., 0] - pixels[..., 1:3].max(2)) / 0.55, 0, 1) * (pixels[..., 0] > 0.42)
    out = pixels.copy()
    out[..., :3] += (GREEN * (pixels[..., :1] / 0.6) - pixels[..., :3]) * red[..., None]
    return out


def write_l(pixels, zoom=8):
    """Troca o M do bone por um L, desenhado aqui."""
    badge = pixels[17, 6].copy()
    out = np.kron(pixels, np.ones((zoom, zoom, 1), np.float32))
    y, x = np.mgrid[0 : out.shape[0], 0 : out.shape[1]] / zoom
    round_ = ((x - 16) / 13.1) ** 2 + ((y - 17) / 11.1) ** 2
    cloth = pixels[1, 16].copy()
    out[(x > 2) & (x < 30) & (y > 5) & (y < 29)] = cloth
    out[round_ < 1] = badge
    letter = ((x > 10.5) & (x < 14.5) & (y > 9.5) & (y < 24)) | ((x > 10.5) & (x < 22) & (y > 20.4) & (y < 24))
    out[letter] = cloth
    return out


def build(kind, bones, textures, load_costume, own):
    """As malhas de um dos tres, no esqueleto bones; own sao as malhas dele no Odyssey."""
    if kind == "luigi":
        groups, source, looks = load_costume("mario_64")
        textures.update(looks)
        textures["Mario64Body_alb"] = dress_in_green(textures["Mario64Body_alb"])
        textures["Mario64Cap_alb"] = write_l(dress_in_green(textures["Mario64Cap_alb"]))
        groups = build_luigi(groups, source, bones)
    else:
        groups = build_actor(kind, bones, textures, own["Body"][0] if kind == "peach" else None)
    for bone in bones:
        bone.used = False
    for shapes in groups.values():
        for shape in shapes:
            for i in np.unique(shape.bones[shape.weights > 0]):
                while i >= 0 and not bones[i].used:
                    bones[i].used = True
                    i = bones[i].parent
    return groups
