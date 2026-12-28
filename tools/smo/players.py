"""Luigi, Peach e Yoshi como personagens jogaveis, cada um nas quatro cores do multiplayer.

As animacoes sao as do Mario, passadas por retarget.py, menos as que eles mesmos tem.
"""

from characters import CHARACTERS as OTHERS
from characters import GLOVE_LOOK, MARIO

EYE = {"roughness_range": (0.08, 1.0)}


def shapes(archive, **groups):
    return {"archive": archive, "shapes": {shape: group for group, names in groups.items() for shape in names}}


def moves(own=None, **config):
    """Tudo o que o Mario faz, no esqueleto de outro."""
    own = own or {}
    anims = [*MARIO["anims"], "JumpFlap", *(name for name in own if name not in MARIO["anims"])]
    return {"retarget": {"skeleton": "Mario", "from": "PlayerAnimation", "anims": anims, "base": "Wait", "own": own,
                         # As maos ficam onde as do Mario: na beirada, no teto e no poste
                         "grip": {"WallCatch": (1e6, 1e6 + 1), "GrabCeilWait": (1e6, 1e6 + 1), "GrabCeilSwing": (1e6, 1e6 + 1),
                                  "WallCatchEnd": (6, 34), "WallCatchEndFast": (4, 22)}, **config},
            "sm64": {**MARIO["sm64"], "size": 1.0}, "anims": [], "skinned": True}


LUIGI = {
    "parts": [shapes(
        "Luigi", Body=["Body__BodyMT"], Eyeball=["Body__EyeMT"], Face=["Body__FaceMT", "JoeNormal__FaceMT"],
        Mustache=["Body__FaceHareMT", "EyeBrow00__FaceHareMT"], Cap=["Cap__CapMT"], Hair=["HairCapOff__HareMT"],
        HairNoCap=["HairOn__HareMT"], Pupil=["EyePupil__EyePupilLeftMT", "EyePupil__EyePupilRightMT"],
        # Aberto, o olho dele nao usa palpebra: 00 a 02 sao fechada, quase e meio aberta, e 03, a do sorriso
        EyelidClosed=["Eyelid00__EyelidMT"], Hands=["HandL00__HandMT", "HandR00__HandMT"])],
    "materials": {
        "Body": {"albedo": "LuigiBody_alb", "roughness": "LuigiBody_rgh", "metal": "LuigiBody_mtl", "normal": "LuigiBody_nrm"},
        "Cap": {"albedo": "LuigiCap_alb", "roughness": "LuigiCap_rgh", "normal": "LuigiCap_nrm", "refine": 4,
                "fold": "y"},
        "Hair": {"albedo": "LuigiHair_alb", "roughness": "LuigiHair_rgh", "normal": "LuigiHair_nrm"},
        "HairNoCap": {"albedo": "LuigiHair_alb", "roughness": "LuigiHair_rgh", "normal": "LuigiHair_nrm"},
        "Face": {"albedo": "LuigiFace_alb", "roughness": "LuigiFace_rgh", "normal": "LuigiFace_nrm",
                 "mirror": {"LuigiFace_alb": "x", "LuigiFace_rgh": "x", "LuigiFace_nrm": "x"}},
        "Mustache": {"albedo": "LuigiHairFace_alb", "roughness": "LuigiHairFace_rgh", "normal": "LuigiHairFace_nrm", "fold": "x"},
        "Eyeball": {"albedo": "LuigiEyeBall_alb", "roughness": "LuigiEyeBall_rgh", "emission": "LuigiEyeBall_emm", "fold": "x", **EYE},
        "Pupil": {"albedo": "LuigiEyePupil_alb", "roughness": "LuigiEyePupil_rgh", "normal": "LuigiEyePupil_Left_nrm",
                  "emission": "LuigiEyePupil_emm", "alpha_mask": True, **EYE},
        "EyelidClosed": {"albedo": "LuigiEyelid_alb", "roughness": "LuigiEyelid_rgh"},
        "Hands": {"albedo": "MarioHand_alb", "roughness": "MarioHand_rgh", "normal": "MarioHand_nrm", **GLOVE_LOOK},
    },
    **moves(),
}
PEACH = {
    "parts": [{**shapes(
        "Peach", Body=["Peach__DressMT"], Broach=["Peach__BroachMT"], Earring=["Peach__EarringMT"], Eyeball=["Peach__EyeMT"],
        Pupil=["Peach__EyeLeftMT"], PupilRight=["Peach__EyeRightMT"], Hair=["Peach__HairMT"], Face=["Peach__SkinMT"],
        Crown=["Crown__DressMT"], CrownGem=["Crown__BroachMT"], Cap=["Tiara__TiaraMT"],
        Eyelid=["EyeOpenL__SkinMT", "EyeOpenR__SkinMT"], EyelidClosed=["EyeCloseL__SkinMT", "EyeCloseR__SkinMT"]),
        "anims": "PeachAnimation"}],
    "materials": {
        "Body": {"albedo": "PeachDress_alb", "roughness": "PeachDress_rgh", "metal": "PeachDress_mtl", "normal": "PeachDress_nrm"},
        "Broach": {"albedo": "PeachDress_alb", "roughness": 0.1, "normal": "PeachDress_nrm"},
        "Earring": {"albedo": "PeachEarring_alb", "roughness": 0.1},
        "Crown": {"albedo": "PeachDress_alb", "roughness": "PeachDress_rgh", "metal": "PeachDress_mtl", "normal": "PeachDress_nrm"},
        "CrownGem": {"albedo": "PeachDress_alb", "roughness": 0.1},
        "Cap": {"albedo": "PeachTiara_alb", "roughness": "PeachTiara_rgh", "metal": "PeachTiara_mtl", "normal": "PeachTiara_nrm"},
        "Hair": {"albedo": "PeachNormalHair_alb", "roughness": "PeachNormalHair_rgh", "normal": "PeachNormalHair_nrm"},
        "Face": {"albedo": "PeachSkin_alb", "roughness": "PeachSkin_rgh", "normal": "PeachSkin_nrm"},
        "Eyelid": {"albedo": "PeachSkin_alb", "roughness": "PeachSkin_rgh", "normal": "PeachSkin_nrm"},
        "EyelidClosed": {"albedo": "PeachSkin_alb", "roughness": "PeachSkin_rgh", "normal": "PeachSkin_nrm"},
        "Eyeball": {"albedo": "PeachEye_alb", "roughness": "PeachEye_rgh", "emission": "PeachEye_emm", **EYE},
        "Pupil": {"albedo": "PeachEyeLeft_alb", "roughness": "PeachEyeLeft_rgh", "normal": "PeachEyeLeft_nrm", "emission": "PeachEyeLeft_emm", "alpha_mask": True, **EYE},
        "PupilRight": {"albedo": "PeachEyeRight_alb", "roughness": "PeachEyeRight_rgh", "normal": "PeachEyeRight_nrm", "emission": "PeachEyeRight_emm", "alpha_mask": True, **EYE},
    },
    **moves(skirt={"Skirt1": 0.2, "Skirt2": 0.5, "Skirt3": 0.8, "Skirt4": 0.9, "Skirt5": 1.0, "Skirt6": 1.0,
                   "LoinsL1": 0.8, "LoinsL2": 0.8, "LoinsR1": 0.8, "LoinsR2": 0.8},
            strides=("Run", "DashFast", "FireRun"),
            # Sentada, deitada ou escorregando: a saia toca o chao
            seated=(1, 3, 16, 44, 46, 47, 50, 90, 101, 116, 117, 123, 124, 132, 133, 134, 135, 137, 138, 139, 140, 141, 143,
                    181, 182, 183, 184, 200, 201, "SlopeSlide", "HeadSliding", "HeadSlidingStart", "HipDropLand"),
            loose={"Skirt4": 0.6, "Skirt5": 0.5, "Skirt6": 0.45, "Loins": 0.55, "Hair": 0.45, "Pony": 0.5, "Hane": 0.6, "Earring": 0.4}),
}
SKIN = {"albedo": "YohsiBody_alb", "roughness": "YohsiBody_rgh", "normal": "YohsiBody_nrm"}
YOSHI = {
    "parts": [shapes(
        "Yoshi", Body=["Yoshi__SkinMT", "Yoshi__BodyMT", "ShellModel__BodyMT"], Pupil=["Eye0__EyeMT"], Eyelid=["Eye0__SkinMT"], EyelidClosed=["Eye2__SkinMT"],
        Hands=["HandL00__SkinMT", "HandR00__SkinMT"])],
    "materials": {
        "Body": SKIN, "Hands": SKIN, "Eyelid": SKIN, "EyelidClosed": SKIN,
        "Pupil": {"albedo": "YoshiEye_alb.0", "roughness": "YoshiEye_rgh.0", "normal": "YoshiEye_nrm.0", "emission": "YoshiEye_emm.0", **EYE},
    },
    **moves({name: name for name in ("Wait", "Walk", "Run", "DashFast", "Jump", "JumpFlap", "Fall", "Land", "Kick",
                                       "JumpTongue", "JumpTongueLoop", "EatStart", "Eat", "EatEnd")}, loose={"Tail": 0.5}),
}


def dyed(character, groups, **dyes):
    """Outra cor: so as malhas que mudam, como os trajes do Mario.

    dyes: {textura: [(matiz de origem, largura, novo matiz, saturacao, brilho)]}, em graus e fatores.
    """
    parts = []
    for part in character["parts"]:
        kept = {shape: group for shape, group in part["shapes"].items() if group in groups}
        parts.append({"archive": part["archive"], "shapes": kept})
    return {"parts": parts, "materials": {group: character["materials"][group] for group in groups},
            "anims": [], "skinned": True, "dye": dyes}


def luigi(hue, saturation, value, overalls=()):
    shirt = (110, 45, hue, saturation, value)
    return dyed(LUIGI, ("Body", "Cap"), LuigiBody_alb=[shirt, *overalls], LuigiCap_alb=[shirt])


def peach(hue, saturation, value, hair=None):
    dress = (338, 26, hue, saturation, value)
    dyes = {"PeachDress_alb": [dress], "PeachTiara_alb": [dress]}
    if hair:
        dyes.update(PeachNormalHair_alb=[hair], PeachSkin_alb=[(52, 16, *hair[2:])])
    return dyed(PEACH, ("Body", "Cap", *(("Hair", "Face", "Eyelid", "EyelidClosed") if hair else ())), **dyes)


def yoshi(hue, saturation, value):
    return dyed(YOSHI, ("Body", "Hands", "Eyelid", "EyelidClosed"), YohsiBody_alb=[(120, 45, hue, saturation, value)])


def classic(kind, character, *groups):
    """O traje do Mario 64 de cada um; ver classics.py. O corpo do Odyssey so ensina a saia a se mexer."""
    part = {key: value for key, value in character["parts"][0].items() if key != "anims"}
    part["shapes"] = {shape: group for shape, group in part["shapes"].items() if group == "Body"}
    return {"classic": kind, "parts": [part], "anims": [], "skinned": True,
            "materials": {group: {"albedo": f"{kind}_{group}", "roughness": 0.6} for group in groups}}


DENIM = (220, 45)
PLAYERS = {
    "luigi_64": {**classic("luigi", LUIGI), "materials": OTHERS["mario_64"]["materials"]},
    "peach_64": classic("peach", PEACH, "Body", "Cap", "Eyelid", "EyelidClosed"),
    "yoshi_64": classic("yoshi", YOSHI, "Body", "Eyelid", "EyelidClosed"),
    "luigi": LUIGI, "peach_player": PEACH, "yoshi_player": YOSHI,
    "luigi_red": luigi(358, 1.05, 1.2),
    "luigi_yellow": luigi(48, 1.0, 1.55, [(*DENIM, 268, 0.75, 1.1)]),
    "luigi_purple": luigi(276, 0.85, 1.05, [(*DENIM, 230, 0.35, 0.75)]),
    "peach_green": peach(142, 0.95, 0.85),
    # As cores da Daisy
    "peach_yellow": peach(44, 1.25, 1.02, hair=(54, 30, 22, 0.8, 0.66)),
    "peach_purple": peach(268, 0.85, 0.92),
    "yoshi_red": yoshi(356, 0.98, 1.3),
    "yoshi_yellow": yoshi(48, 1.0, 1.55),
    "yoshi_purple": yoshi(276, 0.75, 1.2),
}
CHARACTERS = {**OTHERS, **PLAYERS}
