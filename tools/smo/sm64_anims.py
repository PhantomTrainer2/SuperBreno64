"""Transfere animacoes do SM64 para os esqueletos do Odyssey.

O Odyssey nao tem par para tudo que o Mario e o Bowser do SM64 fazem. Aqui as animacoes
locais de vendor/sm64ex viram clipes do modelo novo: cada osso copia o quanto o osso
correspondente girou desde uma pose de referencia, e o quadril copia o percurso.
"""

import os
import re
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from bfres_data import euler_to_matrix

SM64 = Path(os.environ.get("SM64EX_DIR") or Path(__file__).resolve().parents[2] / "vendor" / "sm64ex")
FPS = 30.0
NO_LOOP = 1
# Raiz da animacao: qual parte do percurso vale (ANIM_FLAG_HOR_TRANS, VERT_TRANS e 6)
ONLY_VERTICAL, ONLY_LATERAL, NO_TRANSLATION = 1 << 3, 1 << 4, 1 << 6


@dataclass
class Animation:
    flags: int
    loop_start: int
    length: int
    values: np.ndarray
    indices: np.ndarray

    def channel(self, index, frame):
        count, start = self.indices[index * 2], self.indices[index * 2 + 1]
        return self.values[start + min(frame, count - 1)]


def _numbers(text):
    values = np.array([int(n, 0) for n in re.findall(r"-?0x[0-9A-Fa-f]+|-?\b\d+\b", re.sub(r"//.*|/\*.*?\*/", "", text))])
    return np.where(values > 0x7FFF, values - 0x10000, values)


def read_animations(text):
    """nome -> Animation, de um .inc.c"""
    arrays = {name: body for name, body in re.findall(r"(\w+)\[\]\s*=\s*\{(.*?)\};", text, re.S)}
    result = {}
    for name, body in re.findall(r"struct Animation (\w+)(?:\[\])?\s*=\s*\{(.*?)\};", text, re.S):
        fields = [field.strip() for field in body.split(",")]
        flags, _, _, loop_start, length = (int(field, 0) for field in fields[:5])
        indices = _numbers(arrays[fields[7]]) & 0xFFFF
        result[name] = Animation(flags, loop_start, length, _numbers(arrays[fields[6]]), indices)
    return result


def mario_animations():
    """Numero da animacao (include/mario_animation_ids.h) -> Animation"""
    result = {}
    for path in (SM64 / "assets" / "anims").glob("anim_*.inc.c"):
        for name, animation in read_animations(path.read_text()).items():
            for number in re.findall(r"[0-9A-F]{2}", name):
                result[int(number, 16)] = animation
    return result


def bowser_animations():
    folder = SM64 / "actors" / "bowser" / "anims"
    found = {}
    for path in folder.glob("anim_*.inc.c"):
        found.update(read_animations(path.read_text()))
    order = re.findall(r"&(\w+)", (folder / "table.inc.c").read_text())
    return {i: found[name] for i, name in enumerate(order)}


class Puppet:
    """O esqueleto do SM64: as partes animadas, na ordem em que o jogo as percorre."""

    def __init__(self, parts, scale):
        self.parents = [parent for parent, _ in parts]
        self.offsets = np.array([offset for _, offset in parts], float)
        self.scale = scale

    def pose(self, animation, frame):
        """Giros [partes, 3, 3] e posicoes [partes, 3], no espaco do objeto, em metros."""
        count = len(self.parents)
        rotation, position = np.empty((count, 3, 3)), np.empty((count, 3))
        root = np.array([animation.channel(i, frame) for i in range(3)], float)
        if animation.flags & ONLY_VERTICAL:
            root[[0, 2]] = 0
        elif animation.flags & ONLY_LATERAL:
            root[1] = 0
        elif animation.flags & NO_TRANSLATION:
            root[:] = 0
        for i, parent in enumerate(self.parents):
            angles = [animation.channel(3 + i * 3 + axis, frame) for axis in range(3)]
            local = euler_to_matrix(np.array(angles, float) * np.pi / 0x8000)
            offset = self.offsets[i] * self.scale
            if parent < 0:
                rotation[i], position[i] = local, offset + root * self.scale
            else:
                rotation[i] = rotation[parent] @ local
                position[i] = position[parent] + rotation[parent] @ offset
        return rotation, position


# (pai, deslocamento), de actors/mario/geo.inc.c e actors/bowser/geo.inc.c
MARIO_PARTS = [
    (-1, (0, 0, 0)), (0, (0, 0, 0)), (1, (68, 0, 0)), (2, (87, 0, 0)),
    (2, (67, -10, 79)), (4, (0, 0, 0)), (5, (65, 0, 0)), (6, (60, 0, 0)),
    (2, (68, -10, -79)), (8, (0, 0, 0)), (9, (65, 0, 0)), (10, (60, 0, 0)),
    (1, (13, -8, 42)), (12, (0, 0, 0)), (13, (89, 0, 0)), (14, (67, 0, 0)),
    (1, (13, -8, -42)), (16, (0, 0, 0)), (17, (89, 0, 0)), (18, (67, 0, 0)),
]
BOWSER_PARTS = [
    (-1, (0, 0, 0)),
    (0, (-89, -2, -18)), (1, (0, 0, 0)), (2, (69, 0, 0)), (3, (85, 0, 0)), (4, (0, 0, 0)), (3, (0, 0, 0)),
    (0, (0, -32, -112)), (7, (0, 0, 0)), (8, (0, 0, 0)),
    (0, (118, 67, 105)), (10, (0, 0, 0)), (11, (65, 0, 0)), (12, (49, 0, 0)), (13, (0, 0, 0)), (12, (0, 0, 0)), (11, (0, 0, 0)),
    (0, (0, 136, 130)), (17, (0, 0, 0)), (18, (61, 0, 0)), (19, (-13, 258, 0)), (18, (0, 0, 0)),
    (0, (-118, 67, 105)), (22, (0, 0, 0)), (23, (65, 0, 0)), (24, (49, 0, 0)), (25, (0, 0, 0)), (24, (0, 0, 0)), (23, (0, 0, 0)),
    (0, (89, -2, -18)), (29, (0, 0, 0)), (30, (69, 0, 0)), (31, (85, 0, 0)), (32, (0, 0, 0)), (31, (0, 0, 0)),
]

# osso do Odyssey: (parte do SM64, como alinhar as duas poses de referencia)
#   (a, b)    a direcao da parte a para a b, no SM64, com a do osso para o proximo da lista
#   "flat"    so o giro em torno do eixo vertical, para os pes
#   "same"    o mesmo ajuste do osso anterior da lista
#   None      as duas ja olham para o mesmo lado
#   graus     o mesmo, mais uma inclinacao para a frente
# A parte pode ser (a, b): a media das duas.
MARIO_MAP = {
    "JointRoot": (1, None), "Hip": (1, None), "Spine1": ((1, 2), None), "Spine2": (2, None), "Head": (3, None),
    "ShoulderL": (4, None), "ArmL1": (5, (5, 6)), "ArmL2": (6, (6, 7)), "HandL": (7, "same"),
    "ShoulderR": (8, None), "ArmR1": (9, (9, 10)), "ArmR2": (10, (10, 11)), "HandR": (11, "same"),
    "LegL1": (13, (13, 14)), "LegL2": (14, (14, 15)), "FootL": (15, None),
    "LegR1": (17, (17, 18)), "LegR2": (18, (18, 19)), "FootR": (19, None),
}
BOWSER_MAP = {
    "Center": (0, None), "Hip1": (0, 5.0), "Spine": (0, 17.0), "Neck": ((0, 18), 9.0), "Face": (18, None), "Mouth1": (19, None),
    "Tail1": (8, None),
    "ArmL1": (11, (11, 12)), "ArmL2": (12, (12, 13)), "WristL": (13, "same"),
    "ArmR1": (23, (23, 24)), "ArmR2": (24, (24, 25)), "WristR": (25, "same"),
    "LegL1": (30, (30, 31)), "LegL2": (31, (31, 32)), "FootL1": (32, "flat"),
    "LegR1": (2, (2, 3)), "LegR2": (3, (3, 4)), "FootR1": (4, "flat"),
}

RIGS = {
    # reference: animacao cujo primeiro quadro e a pose de referencia
    # root: osso que recebe o percurso; legs: as juntas das duas coxas, e a perna para a escala
    "mario": {"animations": mario_animations, "parts": MARIO_PARTS, "unit": 0.0025, "map": MARIO_MAP, "reference": 14,
              "root": "JointRoot", "legs": (13, 17), "leg": (13, 14, 15), "leg_bones": ("LegL1", "LegL2", "FootL"),
              "leg_joints": ("LegL1", "LegR1")},
    "bowser": {"animations": bowser_animations, "parts": BOWSER_PARTS, "unit": 0.01, "map": BOWSER_MAP, "reference": 12,
               "root": "Center", "legs": (2, 30), "leg": (30, 31, 32), "leg_bones": ("LegL1", "LegL2", "FootL1"),
               "leg_joints": ("LegL1", "LegR1"),
              # Acompanham parte do giro do braco, em relacao ao tronco: {osso: (tronco, braco, quanto)}
              "shoulders": {"ShoulderL": (0, 11, 0.3), "ShoulderR1": (0, 23, 0.3)},
              # Pendem do corpo e chegam atrasados: {comeco do nome: quanto do caminho fazem por quadro}
              "loose": {"Tail2": 0.45, "Tail3": 0.35, "BackL": 0.4, "BackR": 0.4, "Hair": 0.5, "Ribbon": 0.45}},
}
LOOSE_LIMIT = np.radians(28.0)
LOOSE_ROUNDS = 6
BLINK_EVERY, BLINK = 75, (0.6, 1.0, 1.0, 0.5)


def _unit(vector):
    return vector / max(np.linalg.norm(vector), 1e-9)


def _turn_between(start, end):
    """O menor giro que leva uma direcao a outra."""
    start, end = _unit(start), _unit(end)
    axis, cosine = np.cross(start, end), float(start @ end)
    if cosine < -0.9999:
        axis = _unit(np.cross(start, [0.0, 1.0, 0.0]))
        return 2 * np.outer(axis, axis) - np.eye(3)
    skew = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + skew + skew @ skew / (1 + cosine)


def _average(a, b):
    left, _, right = np.linalg.svd(a + b)
    return left @ right


def _axis_angle(turn):
    angle = np.arccos(np.clip((np.trace(turn) - 1) / 2, -1.0, 1.0))
    axis = np.array([turn[2, 1] - turn[1, 2], turn[0, 2] - turn[2, 0], turn[1, 0] - turn[0, 1]])
    return (_unit(axis), angle) if angle > 1e-5 else (np.array([1.0, 0.0, 0.0]), 0.0)


def _turn(axis, angle):
    skew = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(angle) * skew + (1 - np.cos(angle)) * skew @ skew


def _part_way(turn, amount):
    axis, angle = _axis_angle(turn)
    return _turn(axis, angle * amount)


def _add_life(names, local, frames, life, mapped):
    """Os ossos que o SM64 nao tem respiram como no Odyssey, e os olhos piscam."""
    idle, closed = life["idle"], life["closed"]
    cycles = max(1, round(len(frames) / FPS / (idle.shape[1] / 60.0)))
    phase = np.arange(len(frames)) * cycles * idle.shape[1] / max(len(frames) - 1, 1)
    for i, name in enumerate(names):
        if name in mapped:
            continue
        local[i] = idle[i, np.round(phase).astype(int) % idle.shape[1]]
        if name.startswith("EyeLid"):
            for start in range(BLINK_EVERY // 3, len(frames) - len(BLINK), BLINK_EVERY):
                for step, amount in enumerate(BLINK):
                    opened = local[i, start + step, :3, :3].copy()
                    local[i, start + step, :3, :3] = opened @ _part_way(opened.T @ closed[i, :3, :3], amount)


def _loosen(names, parents, worlds, local, loose, loops):
    """O que pende do corpo segue o osso de cima com atraso."""
    speed = {i: value for i, name in enumerate(names) for start, value in loose.items() if name.startswith(start)}
    lag = {}
    rounds = LOOSE_ROUNDS if loops else 1
    for repeat in range(rounds):  # Depois de algumas voltas, o comeco emenda com o fim
        for f in range(1 if repeat else 0, local.shape[1]):  # O primeiro quadro e o ultimo, de novo
            for i, amount in speed.items():
                above = worlds[f, parents[i]]
                target = above @ local[i, f]
                goal = target[:3, :3]
                if i in lag:
                    axis, angle = _axis_angle(goal @ lag[i].T)
                    left = min(angle * (1 - amount), LOOSE_LIMIT)
                    goal = _turn(axis, -left) @ goal
                lag[i] = goal
                target[:3, :3] = goal
                worlds[f, i] = target
                if repeat == rounds - 1:
                    local[i, f] = np.linalg.inv(above) @ target
    if loops:
        for i in speed:
            local[i, 0] = local[i, -1]


def transfer(rig_name, numbers, names, parents, rest_world, base_local, size=1.0, life=None):
    """Gera os clipes: {numero: (tempos, matrizes locais [ossos, quadros, 4, 4], repete)}.

    names, parents e rest_world descrevem o esqueleto do Odyssey, em centimetros; base_local
    e a pose dos ossos sem par no SM64. size: a escala com que o Godot desenha o modelo.
    """
    rig = RIGS[rig_name]
    animations, puppet = rig["animations"](), Puppet(rig["parts"], rig["unit"] * 100.0)
    index = {name: i for i, name in enumerate(names)}
    source_turn, source_place = puppet.pose(animations[rig["reference"]], 0)
    rest_turn = np.array([np.linalg.qr(world[:3, :3])[0] for world in rest_world])
    for i, world in enumerate(rest_world):
        rest_turn[i] *= np.sign(np.einsum("ij,ij->j", rest_turn[i], world[:3, :3]))

    def source_part(turns, part):
        return _average(turns[part[0]], turns[part[1]]) if isinstance(part, tuple) else turns[part]

    order, offsets, bones = list(rig["map"]), {}, rig["map"]
    adjust = np.eye(3)
    for place, name in enumerate(order):
        part, align = bones[name]
        if align is None:
            adjust = np.eye(3)
        elif isinstance(align, float):
            adjust = _turn(np.array([1.0, 0.0, 0.0]), np.radians(align))
        elif align == "flat":
            toe = source_turn[part][:, 0] * [1, 0, 1]
            adjust = _turn_between(np.array([0.0, 0.0, 1.0]), toe)
        elif align != "same":
            following = index[order[place + 1]]
            adjust = _turn_between(rest_world[following][:3, 3] - rest_world[index[name]][:3, 3],
                                   source_place[align[1]] - source_place[align[0]])
        offsets[name] = source_part(source_turn, part).T @ adjust @ rest_turn[index[name]]

    def reach(points):
        return np.linalg.norm(points[1] - points[0]) + np.linalg.norm(points[2] - points[1]) + points[2][1]

    scale = reach([rest_world[index[name]][:3, 3] for name in rig["leg_bones"]]) / reach([source_place[i] for i in rig["leg"]])
    joints = [index[name] for name in rig["leg_joints"]]
    root = index[rig["root"]]
    result = {}
    for number in numbers:
        animation = animations[number]
        if len(animation.indices) < (len(puppet.parents) + 1) * 6:
            raise SystemExit(f"a animacao {number} do SM64 nao e deste personagem")
        loops = not animation.flags & NO_LOOP
        frames = list(range(animation.length)) + ([animation.loop_start] if loops else [])
        local = np.repeat(base_local[:, None], len(frames), 1)
        shoulders = rig.get("shoulders", {}) if life else {}
        if life:
            _add_life(names, local, frames, life, {*bones, *shoulders})
        worlds = np.empty((len(frames), len(names), 4, 4))
        for f, frame in enumerate(frames):
            turns, places = puppet.pose(animation, frame)
            world = np.empty((len(names), 4, 4))
            for i, parent in enumerate(parents):
                above = np.eye(4) if parent < 0 else world[parent]
                here = above @ local[i, f]
                if names[i] in bones:
                    here[:3, :3] = source_part(turns, bones[names[i]][0]) @ offsets[names[i]]
                elif names[i] in shoulders:
                    body, arm, amount = shoulders[names[i]]
                    body_turn, arm_turn = (turns[part] @ source_turn[part].T for part in (body, arm))
                    here[:3, :3] = body_turn @ _part_way(body_turn.T @ arm_turn, amount) @ body_turn.T @ here[:3, :3]
                world[i] = here
                local[i, f] = np.linalg.inv(above) @ here
            # O percurso leva o meio das duas coxas ao mesmo lugar que no SM64
            goal = (places[rig["legs"][0]] + places[rig["legs"][1]]) / 2 * [1 / size, scale, 1 / size]
            offset = np.zeros(4)
            offset[:3] = goal - (world[joints[0]][:3, 3] + world[joints[1]][:3, 3]) / 2
            above = np.eye(4) if parents[root] < 0 else world[parents[root]]
            local[root, f, :, 3] += np.linalg.inv(above) @ offset
            worlds[f] = world
        if life:
            _loosen(names, parents, worlds, local, rig["loose"], loops)
        result[number] = (np.arange(len(frames)) / FPS, local, loops)
    return result
