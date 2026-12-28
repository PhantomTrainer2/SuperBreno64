"""Modelos convertidos em lote: o conversor deduz os materiais pelos nomes das texturas.

    archive   .szs do modelo
    textures  .szs extras com texturas          anims_from  .szs com as animacoes
    hide      regex das malhas que ficam de fora
    anims     animacoes exportadas; sem elas o modelo e estatico (para MultiMesh)
    materials ajustes por material: tint, roughness, metal, emission, alpha; normal False = sem relevo
    crop      so o que esta na caixa: minimo, maximo e a nova origem, em metros
    crease    refaz as normais, com quina a partir deste angulo
    size      lado maximo das texturas
    skinned   mantem os ossos mesmo sem animacoes
    reaches   animacoes criadas aqui, de outra (base) e do caminho de uma das maos: [quadro a 60 por
              segundo, ponto em centimetros, ou None para onde a base a leva]; um ponto so repete
    rigid     ossos que nao esticam em certas animacoes, para nao deformar o que levam
    sm64      animacoes do proprio SM64; ver sm64_anims.py
"""

LEAVES = {"alpha": True, "roughness": 0.85, "metal": 0.0}

MODELS = {
    # Itens e cenario
    "coin": {"archive": "Coin", "materials": {"BodyMT": {"metal": 0.7, "tint": (1.25, 0.88, 0.5)}}},
    "star": {"archive": "PowerStar", "materials": {
        "BodyMT": {"roughness": 0.22, "metal": 0.55, "tint": (4.2, 2.0, 0.1)}, "EyeMT": {"roughness": 0.15, "tint": (0.02, 0.02, 0.02)}}},
    "pipe": {"archive": "Dokan", "size": 256},
    "heart": {"archive": "LifeUpItem", "size": 256, "materials": {"LifeUpItemMat00": {"tint": (0.9, 0.03, 0.03), "roughness": 0.25}}},
    "crate": {"archive": "FrailBox", "hide": "polySurface|BBox"},
    "sign": {"archive": "SignBoardNormal", "hide": "^SignX|^SignY"},
    "tree": {"archive": "PeachWorldHomeTree000", "textures": ["PeachWorldHomeStageTexture"], "materials": {"TreeLeaf00": LEAVES, "TreeLeaf01_rep": LEAVES}},
    "tree_big": {"archive": "PeachWorldHomeTree002", "textures": ["PeachWorldHomeStageTexture"], "materials": {
        name: LEAVES for name in ("TreeLeaf01", "TreeLeaf02", "TreeLeaf03", "GroundGrassCarpet02")}},
    "bush": {"archive": "PeachWorldBushC", "hide": "Ivy", "size": 256, "materials": {
        name: LEAVES for name in ("Flower00", "GrassPeachSet00", "Leaf00_SR1", "LeafSimple00", "ShrubberyPlants00")}},
    "flowers": {"archive": "PeachWorldBushB", "size": 256, "materials": {
        name: LEAVES for name in ("Flower01_SR", "LeafBase00_SR", "RoseLeaf00_SR")}},
    # A do torreao do castelo; a origem fica no meio dela, na face da parede
    "castle_window": {"archive": "PeachWorldHomeCastle", "textures": ["PeachWorldHomeStageTexture"], "size": 256,
                      "hide": "__(?!Stone00_AT$|BrickWindow01_SR$|Bronze00_SR$|GlassWindow00$)", "crease": 32,
                      "crop": ((-1.6, 30.4, 5.0), (1.6, 35.4, 6.5), (0.0, 32.485, 5.8)),
                      "materials": {"Stone00_AT": {"normal": False, "roughness": 0.8},
                                    "BrickWindow01_SR": {"normal": False, "roughness": 0.8},
                                    "GlassWindow00": {"normal": False, "roughness": 0.12, "tint": (0.2, 0.28, 0.45)}}},
    # Os olhos do Cappy, que o jogo poe no bone do Mario
    "cappy_eyes": {"archive": "CapManHeroEyes", "hide": "EyeClose|EyeHalf", "size": 256,
                   "materials": {"EyePupilLeftMT": {"alpha": True}, "EyePupilRightMT": {"alpha": True}}},
    # Os da Tiara, que faz as vezes do Cappy da Peach
    "tiara_eyes": {"archive": "CapManHeroineEyes", "hide": "EyeClose|EyeHalf", "size": 256,
                   "materials": {"EyePupilLeftMT": {"alpha": True}, "EyePupilRightMT": {"alpha": True}}},
    # Estica ao longo do z
    "yoshi_tongue": {"archive": "YoshiTongue", "size": 256, "skinned": True},
    "koopa_shell": {"archive": "NokonokoShell", "size": 256},
    "chomp_chain": {"archive": "WanwanChain", "size": 256},
    "chomp_post": {"archive": "WanwanPile", "size": 256},
    # Inimigos
    "koopa": {"archive": "NokonokoNpc", "hide": "EyeAngry|EyeClose|EyeHalf|EyeQuarter",
              "anims": ["Wait", "Turn", "Reaction", "ReactionCap", "JumpStart", "JumpEnd", "Talk", "ResultWin", "ResultLose"],
              "sm64": {"rig": "koopa", "base": "Wait", "life": True, "size": 0.55, "clips": [i for i in range(14) if i != 7]}},
    "chomp": {"archive": "Wanwan", "hide": "Mustache|eyeAO",
              "anims": ["Wait", "Attack", "AttackSign", "AttackPull", "Return", "Turn"]},
    "piranha": {"archive": "PackunPoison", "hide": "mustache|^Head2|^Head3",
                "anims": ["Wait", "Attack", "AttackSign", "Swoon", "PressDown", "BlowDown", "SwoonStart"],
                "rigid": {clip: ("Spin1", "Spin2", "Spin3", "Spin4") for clip in ("Swoon", "SwoonStart")}},
    "lakitu": {"archive": "Jugem", "hide": "Mustache|Blow|EyeAngry|EyeClose|EyeHalf|MarioEye|HandOpen|LensMT|Rod",
               "anims": ["Wait", "Reaction", "HackMove"],
               # O espinho que ele carrega e joga; o jogo o solta no quadro 2 dos 12 da animacao dele
               "reaches": {"Carry": {"base": "Wait", "bones": ("ArmR1", "ArmR2", "WristR"), "path": [(0, (-68, 101, 21))]},
                           "Throw": {"base": "Wait", "bones": ("ArmR1", "ArmR2", "WristR"),
                                     "path": [(0, (-68, 101, 21)), (4, (-66, 112, 26)), (10, (-22, 98, 100)), (15, (-20, 92, 98)), (24, None)]}}},
    "lakitu_cloud": {"archive": "JugemCloud", "anims": ["Wait", "Move", "Reaction"]},
    "spiny": {"archive": "Togezo", "hide": "EyeClose|EyeHarf", "anims": ["Wait", "Walk", "Run", "Fall", "Land", "BlowDown"]},
    "bullet_bill": {"archive": "Killer", "hide": "^Eye1|^Eye2", "anims": ["FlyWait", "Standby"]},
    "cheep_cheep": {"archive": "Pukupuku", "hide": "^Eye1|Mustache", "anims": ["Swim", "SwimWait", "Attack"]},
    "bowser": {"archive": "Koopa", "textures": ["KoopaTexture"], "anims_from": "KoopaAnimation", "size": 1024,
               "hide": "^Cap__|FaceCapOn",
               "anims": ["Angry", "AttackTail", "AttackTailSign", "DamageCollide", "DownLand", "DownLandEnd", "DownLandStart",
                         "DownJump", "FireBeam", "FireBeamSign", "FireBeamStart", "FireBeamEnd", "GuardFirst", "Guard1",
                         "HipDrop", "HipDropLand", "HipDropSign", "Jump", "JumpEnd", "Wait", "Move", "Swoon", "ThrowBallL"],
               "sm64": {"rig": "bowser", "base": "Wait", "life": True, "eyes_closed": "DownLand", "size": 0.86, "clips": [i for i in range(27) if i != 4]}},
    # Amigos
    "peach": {"archive": "Peach", "anims_from": "PeachAnimation", "hide": "EyeClose|EyeHalf|EyeSmile|Tiara",
              "anims": ["Wait", "Reaction", "TestFace"],
              "sm64": {"rig": "peach", "base": "Wait", "life": True, "size": 1.0, "clips": list(range(12))}},
    "toad": {"archive": "KinopioNpc", "hide": "^Eye0[1-9]|^Face0[1-9]", "anims": ["Wait", "Talk", "Reaction", "Surprise", "Scared"],
             "sm64": {"rig": "toad", "base": "Wait", "life": True, "size": 0.84, "clips": list(range(8))}},
    "yoshi": {"archive": "Yoshi", "hide": "^Eye[12]|Hand[LR]0[12]|Mustache|ShellModel",
              "anims": ["Wait", "Walk", "Run", "Jump", "Fall", "Land", "Turn"]},
    "dorrie": {"archive": "Doshi", "anims": ["Swim", "Wait", "Run", "Reaction"]},
    "rabbit": {"archive": "Rabbit", "hide": "EyeLib", "anims": ["Wait", "Run", "JumpStart", "JumpLoop", "JumpEnd", "SwoonLoop", "WaitSwoon"]},
}
