"""O que compoe cada personagem: partes, malhas, materiais e animacoes.

As cores e canais dos materiais vem dos parametros alRenderMaterial do jogo.
"""

HEAD = {"bone": "Head", "rotate": (0, 270, 180)}
HAND_ROTATION = (0, 90, 0)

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
                "mirror": {"MarioCap_alb": "y", "MarioCap_rgh": "y", "MarioCap_mtl": "y", "MarioCap_nrm": "y"}},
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
        "Hands": {"albedo": "MarioHand_alb", "roughness": "MarioHand_rgh", "normal": "MarioHand_nrm"},
    },
    # As citadas em godot_project/scripts/mario_animations.gd
    "anims": [
        "Carry", "CarryFront", "CarryFrontStart", "CarryFrontThrow", "Damage", "DamageLand",
        "DamageSwim", "DamageWait", "DashBrake", "DashFast", "DeadFall", "Fall", "FireRun", "GetShine",
        "GrabCeilSwing", "GrabCeilWait", "HeadSliding", "HeadSlidingStart", "HipDrop", "HipDropLand",
        "HipDropStart", "Jump", "Jump2", "Jump3", "JumpBack", "JumpBroad", "JumpTurn", "Kick", "Land",
        "LandJump3", "PoleClimb", "PoleHandStandStart", "PoleHandStandWait", "PoleWait", "KoopaCapPunchL", "KoopaCapPunchR",
        "Push", "Rolling", "Run", "Sleep", "Slide", "SlopeSlide", "Snooze", "SpinGroundL",
        "SpinJumpDownFallL", "SquatEnd", "SquatStart", "SquatWait", "SquatWalk", "SwimSurface",
        "SwimWait", "TurnPoint", "Wait", "WaitCold", "Walk", "WallCatch", "WallCatchEnd",
        "WallCatchEndFast", "WallJump", "WallSlideL"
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
    "anims": ["Wait", "Walk", "Run", "Dash", "Find", "Attack", "Jump", "Fall", "Land", "Turn", "BlowDown", "PressDown", "Swoon"],
}

CHARACTERS = {"mario": MARIO, "goomba": GOOMBA}
