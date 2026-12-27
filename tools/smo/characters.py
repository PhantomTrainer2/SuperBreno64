"""O que compoe cada personagem: partes, malhas, materiais e animacoes.

As cores e canais dos materiais vem dos parametros alRenderMaterial do jogo.
"""

HEAD = {"bone": "Head", "rotate": (0, 270, 180)}
HAND_ROTATION = (0, 90, 0)
# Texturas de 256 pixels em partes que a camera ve de perto
CAP_LOOK = {"refine": 4, "metal_scale": 0.15}
# O branco original estoura na nossa luz e some com as costuras
GLOVE_LOOK = {"refine": 2, "tint": (0.66, 0.66, 0.66), "normal_strength": 0.7}

MARIO = {
    "parts": [
        {
            "archive": "Mario",
            "anims": "PlayerAnimation",
            "shapes": {"Mario__BodyMT": "Body"},
        },
        {
            "archive": "MarioHead", "textures": ["MarioHeadTexture"], "anims": "PlayerAnimationHead",
            "prefix": "Head_", **HEAD, "default_anim": "Wait",
            "shapes": {"Cap__CapMT": "Cap", "CapHair__HairMT": "Hair", "Hair__HairMT": "HairNoCap"},
        },
        {
            "archive": "MarioFace", "anims": "PlayerAnimationFace",
            "prefix": "Face_", **HEAD, "default_anim": "Wait",
            # No Odyssey ele anda e corre de boca aberta
            "replace_anims": {"Walk": "Wait", "Run": "Wait"},
            "shapes": {
                "face__FaceMT": "Face", "mario_tongue__FaceMT": "Face",
                "mario_tooth_bottom__FaceMT": "Face", "mario_tooth_up__FaceMT": "Face",
                "Eyeball__EyeMT": "Eyeball",
                "mario_brow_l__HairMT": "Mustache", "mario_brow_r__HairMT": "Mustache",
                "mario_mustache__HairMT": "Mustache",
            },
        },
        {
            "archive": "MarioEye", "anims": "PlayerAnimationEye",
            "prefix": "Eye_", **HEAD, "default_anim": "Wait",
            "shapes": {
                "Eyeball__EyePupilLeftMT": "Pupil", "Eyeball__EyePupilRightMT": "Pupil",
                "EyelidLeft__EyeMT": "Eyelid", "EyelidRight__EyeMT": "Eyelid",
                "EyelidCloseLeft__EyeMT": "EyelidClosed", "EyelidCloseRight__EyeMT": "EyelidClosed",
            },
        },
        {
            "archive": "MarioHandL", "textures": ["MarioHandTexture"], "anims": "PlayerAnimationHandL",
            "prefix": "HandL_", "bone": "HandL", "rotate": HAND_ROTATION, "default_anim": "Wait",
            "shapes": {"MarioHandL__HandMT": "Hands"},
        },
        {
            "archive": "MarioHandR", "anims": "PlayerAnimationHandR",
            "prefix": "HandR_", "bone": "HandR", "rotate": HAND_ROTATION, "default_anim": "Wait",
            "shapes": {"MarioHandR__HandMT": "Hands"},
        },
    ],
    "materials": {
        "Body": {"albedo": "MarioBody_alb", "roughness": "MarioBody_rgh", "metal": "MarioBody_mtl", "normal": "MarioBody_nrm"},
        "Cap": {"albedo": "MarioCap_alb", "roughness": "MarioCap_rgh", "metal": "MarioCap_mtl", "normal": "MarioCap_nrm",
                "mirror": {"MarioCap_alb": "y", "MarioCap_rgh": "y", "MarioCap_mtl": "y", "MarioCap_nrm": "y"}, **CAP_LOOK},
        "Hair": {"albedo": "MarioHair_alb", "roughness": "MarioHair_rgh", "normal": "MarioHair_nrm", "tint": (0.9, 0.9, 0.9)},
        "HairNoCap": {"albedo": "MarioHair_alb", "roughness": "MarioHair_rgh", "normal": "MarioHair_nrm", "tint": (0.9, 0.9, 0.9)},
        "Face": {"albedo": "MarioFace_alb", "roughness": "MarioFace_rgh", "tint": (1.06, 0.85, 0.70),
                 "mirror": {"MarioFace_alb": "x", "MarioFace_rgh": "xy"}},
        "Eyeball": {"albedo": "MarioEyeBall_alb", "roughness": "MarioEyeBall_rgh", "roughness_range": (0.08, 1.0),
                    "emission": "MarioEyeBall_emm"},
        "Mustache": {"albedo": "MarioHairFace_alb", "roughness": "MarioHairFace_rgh", "normal": "MarioHairFace_nrm"},
        "Pupil": {"albedo": "MarioEyePupil_alb", "roughness": "MarioEyePupil_rgh", "roughness_range": (0.08, 1.0),
                  "normal": "MarioEyePupil_nrm", "emission": "MarioEyePupil_emm", "alpha_mask": True},
        "Eyelid": {"albedo": "MarioEye_alb", "roughness": "MarioEye_rgh"},
        "EyelidClosed": {"albedo": "MarioEye_alb", "roughness": "MarioEye_rgh"},
        "Hands": {"albedo": "MarioHand_alb", "roughness": "MarioHand_rgh", "normal": "MarioHand_nrm", **GLOVE_LOOK},
    },
    # As que o Odyssey nao tem, vindas do proprio SM64; ver sm64_anims.py
    "sm64": {"rig": "mario", "base": "Wait", "size": 1.05, "clips": [
        1, 3, 10, 16, 21, 25, 26, 29, 30, 31, 32, 33, 34, 37, 38, 39, 40, 42, 44, 46, 47, 48, 49, 50, 54, 55, 56, 57, 62,
        64, 65, 66, 67, 68, 69, 70, 71, 74, 84, 85, 88, 89, 90, 91, 94, 95, 96, 97, 98, 99, 100, 101, 102, 107, 109,
        110, 113, 116, 117, 118, 119, 120, 121, 122, 123, 124, 126, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138,
        139, 140, 141, 143, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 170, 171, 173, 174, 175,
        176, 177, 179, 180, 181, 182, 183, 184, 185, 186, 200, 201, 205, 206]},
    # As citadas em godot_project/scripts/mario_animations.gd
    "anims": [
        "CarryFront", "CarryFrontThrow", "CatchCap", "Damage", "DashBrake", "DashFast", "Fall", "FireRun",
        "GrabCeilSwing", "GrabCeilWait", "HeadSliding", "HeadSlidingStart", "HipDrop", "HipDropLand", "HipDropStart",
        "Jump", "Jump2", "Jump3", "JumpBack", "JumpBroad", "JumpCapCatchCommon", "JumpHipDrop", "JumpTurn", "Kick",
        "KoopaCapPunchL", "KoopaCapPunchR", "Land", "LandJump3", "PoleClimb", "PoleHandStandEnd", "PoleHandStandStart",
        "PoleHandStandWait", "PoleWait", "Push", "Rolling", "RollingStart", "Run", "SlopeSlide", "SpinCapAirStart",
        "SpinCapAirStartDoubleDown", "SpinCapAirStartDoubleUp", "SpinCapAirStartLeft", "SpinCapStart",
        "SpinCapStartDoubleDown", "SpinCapStartDoubleRight", "SpinCapStartDoubleUp", "SpinGroundL",
        "SpinJumpDownFallL", "SpinJumpL", "SquatEnd", "SquatStart", "SquatWait", "SquatWalk",
        "SwimSurface", "SwimWait", "Turn", "Wait", "WaitCold", "Walk", "WallCatch", "WallCatchEnd", "WallCatchEndFast",
        "WallJump", "WallSlideL"
    ],
}

GOOMBA = {
    "parts": [
        {
            "archive": "Kuribo",
            "shapes": {
                "Body__BodyMT": "Body", "EyeBrow__BodyMT": "Body",
                "EyeOpen__BodyMT": "EyeOpen", "EyeOpen__EyeLMT": "Pupil", "EyeOpen__EyeRMT": "Pupil",
                "EyeClose__BodyMT": "EyeClosed",
            },
        },
    ],
    "materials": {
        "Body": {"albedo": "KuriboBody_alb", "roughness": "KuriboBody_rgh", "normal": "KuriboBody_nrm"},
        "EyeOpen": {"albedo": "KuriboBody_alb", "roughness": "KuriboBody_rgh", "normal": "KuriboBody_nrm"},
        "EyeClosed": {"albedo": "KuriboBody_alb", "roughness": "KuriboBody_rgh", "normal": "KuriboBody_nrm"},
        "Pupil": {"albedo": "KuriboEye_alb.0", "roughness": "KuriboEye_rgh.0", "roughness_range": (0.08, 1.0),
                  "normal": "KuriboEye_nrm.0"},
    },
    # O SM64 ja move o goomba para cima nestas; aqui fica so a pose
    "grounded": ["Find", "BlowDown"],
    "anims": ["Wait", "Walk", "Run", "Dash", "Find", "Attack", "Jump", "Fall", "Land", "Turn", "BlowDown", "PressDown"],
}

def costume(archive, hands=None, cap_metal=True, hand_textures=("", "")):
    """Traje do Mario: so as malhas que mudam. O jogo as troca no mario.glb, que
    empresta o esqueleto e as animacoes; por isso os ossos tem os mesmos nomes."""
    parts = [
        {"archive": archive, "shapes": {"Mario__BodyMT": "Body"}},
        {"archive": archive + "Head", "textures": [archive + "HeadTexture"], "prefix": "Head_", **HEAD,
         "shapes": {"Cap__CapMT": "Cap"}},
    ]
    cap = {key: f"{archive}Cap_{suffix}" for key, suffix in (("albedo", "alb"), ("roughness", "rgh"), ("normal", "nrm"))}
    if cap_metal:
        cap["metal"] = archive + "Cap_mtl"
    cap = {**cap, "mirror": {texture: "y" for texture in cap.values()}, **CAP_LOOK}
    body = {key: f"{archive}Body_{suffix}" for key, suffix in
            (("albedo", "alb"), ("roughness", "rgh"), ("metal", "mtl"), ("normal", "nrm"))}
    materials = {"Body": body, "Cap": cap}
    for side, texture in zip("LR", hand_textures) if hands else ():
        group = "Hands" if side == "L" or texture == "" else "HandsRight"
        parts.append({
            "archive": f"{hands}Hand{side}", "textures": [hands + "HandTexture"], "prefix": f"Hand{side}_",
            "bone": f"Hand{side}", "rotate": HAND_ROTATION, "shapes": {f"{hands}Hand{side}__HandMT": group}})
        materials[group] = {key: f"{hands}Hand{texture}_{suffix}" for key, suffix in
                            (("albedo", "alb"), ("roughness", "rgh"), ("normal", "nrm"))}
        materials[group].update(GLOVE_LOOK)
    return {"parts": parts, "materials": materials, "anims": [], "skinned": True, "size": 512}


def costume_64(archive, head, closed_eyes=None):
    """O traje de Mario 64 do Odyssey troca o Mario inteiro, do rosto as luvas."""
    parts = [
        {"archive": archive, "shapes": {"Mario__BodyMT": "Body"}},
        {"archive": head, "textures": ["Mario64HeadTexture"], "prefix": "Head_", **HEAD,
         "shapes": {"Cap__CapMT": "Cap", "CapHair__HairMT": "Hair", "Hair__HairMT": "HairNoCap"}},
        {"archive": archive + "Face", "prefix": "Face_", **HEAD, "weld": True, "shapes": {"Face__FaceMT": "Face"}},
    ]
    for side in "LR":
        shape = "MarioHandR" if (archive, side) == ("Mario64", "R") else f"{archive}Hand{side}"
        parts.append({"archive": f"{archive}Hand{side}", "prefix": f"Hand{side}_", "bone": f"Hand{side}",
                      "rotate": HAND_ROTATION, "weld": True, "shapes": {shape + "__BodyMT": "Hands"}})
    materials = {group: {"albedo": None, "roughness": 0.6} for group in ("Body", "Cap", "Hair", "HairNoCap", "Face", "Hands")}
    if closed_eyes:
        for group, texture in (("Eyelid", "Mario64Eye_alb.0"), ("EyelidClosed", closed_eyes)):
            parts.append({"archive": "Mario64Eye", "prefix": group + "_", **HEAD, "weld": True, "shapes": {"MarioEye__EyeMT": group}})
            materials[group] = {"albedo": texture, "roughness": 0.6}
        materials["Body"]["albedo"] = "Mario64Body_alb"
        for group in ("Cap", "Hair", "HairNoCap"):
            materials[group].update(albedo="Mario64Cap_alb", clamp=True)
        materials["Face"].update(albedo="Mario64Face_alb", mirror={"Mario64Face_alb": "x"})
        materials["Hands"]["tint"] = GLOVE_LOOK["tint"]
    return {"parts": parts, "materials": materials, "anims": [], "skinned": True}


CHARACTERS = {"mario": MARIO, "goomba": GOOMBA,
              "mario_64": costume_64("Mario64", "Mario64Head", closed_eyes="Mario64Eye_alb.2"),
              # O jogo o reveste com um reflexo, sem nenhuma textura
              "mario_metal": costume_64("Mario64Metal", "Mario64MetalHeadMetal"),
              "mario_green": costume("MarioColorLuigi"),
              "mario_yellow": costume("MarioColorWario", "MarioColorWario", cap_metal=False),
              "mario_purple": costume("MarioColorWaluigi", "MarioColorWaluigi", hand_textures=("_L", "_R"))}
