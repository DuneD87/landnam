"""Las animaciones del cuerpo de Nuca (perro blanco pequeño-mediano), con el motor de pet_anims.py.
Medidas en unidades del esqueleto (el modelo va a escala 0,4 en el juego: 1 unidad = 0,4 m; la cruz a
~0,8). Velocidades de clip (SPEEDS) en unidades/s: en el juego, por 0,4 (nuca.tres *_clip_speed).

Marchas, como las de un perro de verdad:
- Paso: secuencia lateral de cuatro tiempos (trasera izquierda, delantera izquierda, trasera derecha,
  delantera derecha), cada pata apoyada ~63 % de la vuelta. La cadera y la cruz suben al pasar sobre la
  pata (péndulo invertido), giran con la pata que avanza y caen hacia la que vuela; la cabeza asiente.
- Trote: diagonales a la vez (con la delantera un pelo después), un momento en el aire en cada paso; el
  cuerpo se hunde a mitad de apoyo (muelle) y la cabeza va casi quieta.
- Galope: rotatorio (TI, TD, DD, DI) con la fase recogida en el aire; la columna se dobla y se estira.
"""

import math

from pet_anims import FPS, Clip, Gait, keyed, wobble, bump, smooth

SPEC = {
    "pelvis": "Pelvis", "loin": "Lomo", "chest": "Pecho", "jaw": "Mandíbula",
    "neck_chain": ["Cuello", "Cabeza"],
    "tail": ["Cola.01", "Cola.02", "Cola.03"],
    "straighten_tail": ["Cola.01", "Cola.02"],
    "legs": {
        "FL": {"ik": "Pata delantera.L", "pole": "Codo.L", "upper": "Hombro.L", "lower": "Antebrazo.L", "foot": "Mano.L"},
        "FR": {"ik": "Pata delantera.R", "pole": "Codo.R", "upper": "Hombro.R", "lower": "Antebrazo.R", "foot": "Mano.R"},
        "HL": {"ik": "Pata trasera.L", "pole": "Rodilla.L", "upper": "Muslo.L", "lower": "Pierna.L", "foot": "Corvejón.L"},
        "HR": {"ik": "Pata trasera.R", "pole": "Rodilla.R", "upper": "Muslo.R", "lower": "Pierna.R", "foot": "Corvejón.R"},
    },
    "still": ["Raíz", "Ajuste de grupa"],
}

# De pie, tranquilo: algo más bajo que el reposo del modelo y la cabeza un poco arriba.
STAND = {"body.z": -0.015, "neck.p": 4.0, "head.p": -2.0, "tail.up": 8.0, "tail.curl": 10.0}


def _girdles(c, legs, yaw_k, roll_k, chest_yaw_k=None, chest_roll_k=None):
    """La cadera y la cruz giran hacia la pata de su lado que va delante y caen hacia la que vuela."""
    f = {leg: legs[leg][2] for leg in legs}
    z = {leg: legs[leg][3] for leg in legs}
    c["hips.yw"] = c.get("hips.yw", 0.0) - yaw_k * (f["HL"] - f["HR"])
    c["hips.r"] = c.get("hips.r", 0.0) - roll_k * (z["HL"] - z["HR"])
    c["chest.yw"] = c.get("chest.yw", 0.0) - (chest_yaw_k if chest_yaw_k is not None else yaw_k) * (f["FL"] - f["FR"])
    c["chest.r"] = c.get("chest.r", 0.0) - (chest_roll_k if chest_roll_k is not None else roll_k) * (z["FL"] - z["FR"])


# --- Marchas --------------------------------------------------------------------------------------

def _walk_extra(s, c, legs):
    _girdles(c, legs, yaw_k=9.0, roll_k=35.0)
    # Asiente dos veces por vuelta, al cargar cada delantera.
    c["neck.p"] += 2.5 * math.cos(2 * math.pi * (2 * s - 0.15))
    c["head.p"] += -1.5 * math.cos(2 * math.pi * (2 * s - 0.05))
    # La cabeza acompaña un poco el giro de la cruz.
    c["neck.yw"] = c.get("neck.yw", 0.0) + 2.0 * math.sin(2 * math.pi * (s - 0.2))
    c["body.x"] = c.get("body.x", 0.0) + 0.008 * math.sin(2 * math.pi * (s - 0.1))


WALK = Gait(
    cycle=0.64, speed=1.3,
    touch={"HL": 0.0, "FL": 0.24, "HR": 0.5, "FR": 0.74},
    duty={"HL": 0.64, "HR": 0.64, "FL": 0.62, "FR": 0.62},
    lift={"F": 0.075, "H": 0.06}, lift_peak={"F": 0.38, "H": 0.45},
    flex={"F": 70.0, "H": 32.0}, roll_off={"F": 18.0, "H": 14.0},
    reach_pad={"F": -0.05, "H": 0.07}, out={"F": -0.015, "H": -0.02},
    ext={"F": 0.955, "H": 0.88}, squash=0.0, pull_back=0.35, bob={"F": 0.6, "H": 0.6},
    extra=_walk_extra,
    defaults=dict(STAND, **{"head.stab": 0.35, "head.ap": 2.0, "tail.up": 6.0, "tail.wag": 7.0,
                            "tail.hz": 1 / 0.64}),
)


def _trot_extra(s, c, legs):
    _girdles(c, legs, yaw_k=5.0, roll_k=18.0)
    c["neck.p"] += 1.2 * math.cos(2 * math.pi * (2 * s - 0.3))


TROT = Gait(
    cycle=0.47, speed=3.2,
    touch={"HL": 0.0, "FR": 0.025, "HR": 0.5, "FL": 0.525},
    duty={"HL": 0.43, "HR": 0.43, "FL": 0.41, "FR": 0.41},
    lift={"F": 0.13, "H": 0.095}, lift_peak={"F": 0.38, "H": 0.42},
    flex={"F": 105.0, "H": 48.0}, roll_off={"F": 24.0, "H": 18.0},
    reach_pad={"F": -0.03, "H": 0.08}, out={"F": -0.05, "H": -0.05},
    ext={"F": 0.965, "H": 0.89}, squash=0.04, pull_back=0.4, bob={"F": 0.7, "H": 0.7},
    extra=_trot_extra,
    defaults=dict(STAND, **{"body.z": 0.0, "neck.p": 0.0, "head.stab": 0.75, "head.ap": 0.0,
                            "tail.up": 14.0, "tail.curl": 14.0, "tail.wag": 5.0, "tail.hz": 1 / 0.47}),
)


def _gallop_extra(s, c, legs):
    # La columna: recogida (arqueada) con las traseras bajo el cuerpo, estirada al empujar con ellas.
    flex = math.cos(2 * math.pi * (s - 0.93))
    c["hips.p"] = c.get("hips.p", 0.0) + 13.0 * flex
    c["loin.p"] = c.get("loin.p", 0.0) + 4.0 * flex
    c["chest.p"] = c.get("chest.p", 0.0) - 9.0 * flex
    c["neck.p"] = c.get("neck.p", 0.0) - 6.0 * math.cos(2 * math.pi * (s - 0.45))
    _girdles(c, legs, yaw_k=4.0, roll_k=10.0)


GALLOP = Gait(
    cycle=0.4, speed=6.2,
    touch={"HL": 0.0, "HR": 0.09, "FR": 0.41, "FL": 0.5},
    duty={"HL": 0.3, "HR": 0.3, "FL": 0.27, "FR": 0.27},
    lift={"F": 0.2, "H": 0.17}, lift_peak={"F": 0.35, "H": 0.4},
    flex={"F": 125.0, "H": 65.0}, roll_off={"F": 30.0, "H": 25.0},
    reach_pad={"F": 0.02, "H": 0.12}, out={"F": -0.06, "H": -0.07},
    ext={"F": 0.97, "H": 0.9}, squash=0.06, pull_back=0.45, harmonics=5, bob={"F": 0.8, "H": 0.8},
    extra=_gallop_extra,
    defaults={"head.stab": 0.6, "head.ap": -6.0, "neck.p": -6.0, "tail.up": 4.0, "tail.curl": 6.0,
              "tail.wag": 3.0, "tail.hz": 1 / 0.4, "tail.stiff": 1.3, "tail.inertia": 0.3},
)


# --- Quieto ---------------------------------------------------------------------------------------

def _breath(rate=0.35, depth=1.0, loop=None):
    """Respira: el pecho sube y se abre; con [loop] cierra la vuelta."""
    def layer(t, c):
        hz = rate
        if loop:
            hz = max(1, round(rate * loop)) / loop
        b = math.sin(2 * math.pi * hz * t)
        c["chest.p"] = c.get("chest.p", 0.0) + 0.9 * depth * b
        c["body.z"] = c.get("body.z", 0.0) + 0.003 * depth * b
        c["neck.p"] = c.get("neck.p", 0.0) - 0.5 * depth * b
    return layer


def _pant(rate=3.2, depth=1.0, loop=None):
    """Jadeo: el pecho bombea deprisa (la boca no: el modelo no tiene boca por dentro y se ve a través)."""
    def layer(t, c):
        hz = rate
        if loop:
            hz = max(1, round(rate * loop)) / loop
        b = math.sin(2 * math.pi * hz * t)
        c["chest.p"] = c.get("chest.p", 0.0) + 0.5 * depth * b
        c["body.z"] = c.get("body.z", 0.0) + 0.0015 * depth * b
    return layer


def _alive(seed, amount=1.0, loop=None):
    """Lo que nunca está quieto del todo: el peso que pasa de una pata a otra, la cabeza que se mueve."""
    def layer(t, c):
        k = amount
        c["body.x"] = c.get("body.x", 0.0) + 0.008 * k * wobble(t, seed, 0.13, loop)
        c["body.f"] = c.get("body.f", 0.0) + 0.006 * k * wobble(t, seed + 1, 0.11, loop)
        c["head.yw"] = c.get("head.yw", 0.0) + 3.0 * k * wobble(t, seed + 2, 0.25, loop)
        c["head.p"] = c.get("head.p", 0.0) + 2.0 * k * wobble(t, seed + 3, 0.22, loop)
        c["head.r"] = c.get("head.r", 0.0) + 2.0 * k * wobble(t, seed + 4, 0.18, loop)
    return layer


def idle_alert():
    """De pie, atento al jugador: mira a un lado, al otro, jadea un poco y menea la cola despacio."""
    L = 6.0
    base = dict(STAND, **{"tail.wag": 9.0, "tail.hz": 1.1})
    keys = [
        (0.0, base),
        (0.9, {}),
        (1.3, {"neck.yw": 14.0, "head.yw": 16.0, "head.r": 6.0, "neck.p": 7.0}),
        (2.3, {"neck.yw": 16.0, "head.yw": 18.0, "head.r": 4.0}),
        (2.7, {"neck.yw": 0.0, "head.yw": 0.0, "head.r": 0.0, "neck.p": 4.0}),
        (3.9, {"neck.yw": -10.0, "head.yw": -12.0, "head.p": 3.0, "head.r": -5.0, "tail.wag": 4.0}),
        (4.8, {"neck.yw": -9.0, "head.yw": -14.0}),
        (5.3, {"neck.yw": 0.0, "head.yw": 0.0, "head.p": -2.0, "head.r": 0.0, "tail.wag": 9.0}),
    ]
    return keyed("idle_alert", L, keys, loop=True,
                 layers=[_breath(0.3, 0.6, L), _pant(3.0, 1.0, L), _alive(1, 1.0, L)])


# --- Sentado y tumbado ----------------------------------------------------------------------------

# Sentado: la grupa en el suelo, las delanteras rectas bajo los hombros, los corvejones planos en el suelo.
SIT = {
    "body.p": 33.0, "body.z": -0.27, "body.f": 0.0, "hips.p": 6.0, "loin.p": -3.0,
    "neck.p": -12.0, "head.stab": 0.75, "head.ap": 4.0,
    "FL.f": -0.09, "FR.f": -0.09, "FL.out": -0.01, "FR.out": -0.01,
    "HL.f": 0.40, "HR.f": 0.40, "HL.out": 0.04, "HR.out": 0.04, "HL.flex": -57.0, "HR.flex": -57.0,
    "tail.up": 34.0, "tail.curl": -8.0, "tail.side": 12.0,
}

# Tumbado como una esfinge: el pecho en el suelo, las manos delante, las traseras recogidas al lado.
LIE = {
    "body.z": -0.36, "body.p": 3.0, "body.f": 0.0, "body.r": 6.0, "hips.r": 10.0, "hips.yw": 4.0,
    "neck.p": 8.0, "head.stab": 0.8, "head.ap": -2.0,
    "FL.f": 0.36, "FR.f": 0.32, "FL.z": 0.0, "FR.z": 0.0, "FL.flex": -36.0, "FR.flex": -34.0,
    "FL.out": -0.02, "FR.out": -0.03,
    "HL.f": 0.22, "HR.f": 0.20, "HL.out": 0.10, "HR.out": 0.02, "HL.flex": -57.0, "HR.flex": -57.0,
    "tail.up": 20.0, "tail.side": 22.0, "tail.curl": -6.0,
}


def _first(clip):
    """La primera pose de un clip en bucle (con sus capas): donde acaba su entrada, para que empalmen."""
    return {k: v for k, v in clip.frames[0].items() if not k.startswith("tail.") or k.count(".") == 1}


def sit():
    """Sentado esperando: respira, jadea, mira alrededor y barre el suelo con la cola de vez en cuando."""
    L = 7.0
    base = dict(SIT, **{"tail.wag": 3.0, "tail.hz": 0.9})
    keys = [
        (0.0, base),
        (1.4, {}),
        (1.9, {"neck.yw": -16.0, "head.yw": -14.0, "head.ar": -6.0, "head.ap": 8.0}),
        (3.0, {"neck.yw": -14.0, "head.yw": -16.0}),
        (3.5, {"neck.yw": 0.0, "head.yw": 0.0, "head.ar": 6.0, "head.ap": 2.0, "tail.wag": 9.0}),
        (4.6, {"head.ar": 0.0, "head.ap": 4.0, "tail.wag": 3.0}),
        (5.2, {"neck.yw": 10.0, "head.yw": 12.0}),
        (6.3, {"neck.yw": 0.0, "head.yw": 0.0}),
    ]
    return keyed("sit", L, keys, loop=True,
                 layers=[_breath(0.3, 0.8, L), _pant(3.0, 1.0, L), _alive(7, 0.6, L)])


def sit_down():
    """De pie a sentado: baja la grupa doblando las traseras, las manos se quedan."""
    keys = [
        (0.0, dict(STAND, **{"tail.wag": 4.0, "tail.inertia": 0.25})),
        (0.12, {"body.f": -0.02, "neck.p": 6.0, "tail.up": 24.0}),
        (0.45, dict(SIT, **{"body.p": 26.0, "body.z": -0.24, "tail.up": 44.0, "head.ap": 2.0})),
        (0.62, dict(SIT, **{"body.z": -0.30})),
        (0.8, _first(sit())),
    ]
    return keyed("sit_down", 0.8, keys, layers=[_breath(0.3, 0.6)])


def lie():
    """Tumbado: respira hondo y despacio, a ratos apoya la cabeza, a ratos mira."""
    L = 9.0
    base = dict(LIE, **{"tail.wag": 0.0})
    keys = [
        (0.0, base),
        (2.0, {}),
        (2.8, {"head.ap": -14.0, "neck.p": -6.0}),
        (5.2, {}),
        (6.0, {"head.ap": -2.0, "neck.p": 8.0, "neck.yw": 12.0, "head.yw": 10.0, "tail.wag": 5.0}),
        (7.4, {"neck.yw": 0.0, "head.yw": 0.0, "tail.wag": 0.0}),
    ]
    return keyed("lie", L, keys, loop=True, layers=[_breath(0.22, 1.4, L), _alive(11, 0.4, L)])


def lie_down():
    """De sentado a tumbado: adelanta las manos y baja el pecho."""
    keys = [
        (0.0, _first(sit())),
        (0.25, {"FL.f": 0.05, "FL.z": 0.05, "FL.flex": 30.0, "body.z": -0.31, "neck.p": -6.0}),
        (0.45, {"FL.f": 0.18, "FL.z": 0.0, "FL.flex": -20.0, "FR.f": 0.02, "FR.z": 0.05, "FR.flex": 30.0}),
        (0.65, dict(LIE, **{"body.z": -0.33, "FR.f": 0.15, "FR.z": 0.02})),
        (0.9, _first(lie())),
    ]
    return keyed("lie_down", 0.9, keys)


# --- Malherido ----------------------------------------------------------------------------------

# Tumbado de costado (sobre el derecho), las patas sueltas hacia delante del vientre.
DOWN = {
    "body.r": 78.0, "body.z": -0.56, "body.x": -0.05, "body.p": 0.0, "loin.yw": 6.0, "chest.yw": 4.0,
    "neck.p": -6.0, "neck.r": 0.0, "head.stab": 0.85, "head.ap": -4.0, "head.ar": 70.0, "head.ayw": 6.0,
    "FL.out": 0.34, "FL.f": 0.10, "FL.z": 0.10, "FL.flex": 25.0, "FL.r": 60.0,
    "FR.out": -0.62, "FR.f": 0.02, "FR.z": 0.02, "FR.flex": 35.0, "FR.r": -60.0,
    "HL.out": 0.30, "HL.f": 0.06, "HL.z": 0.12, "HL.flex": 30.0, "HL.r": 60.0,
    "HR.out": -0.58, "HR.f": -0.04, "HR.z": 0.02, "HR.flex": 30.0, "HR.r": -60.0,
    "tail.up": 10.0, "tail.side": -8.0,
}


def down():
    """Cae malherido: se le doblan las manos, da con el pecho y se va de costado."""
    keys = [
        (0.0, STAND),
        (0.12, {"body.f": -0.03, "body.z": -0.03, "neck.p": -8.0, "head.p": -6.0, "tail.up": -10.0,
                "tail.curl": -10.0}),
        (0.38, {"body.z": -0.2, "body.p": -12.0, "FL.f": 0.08, "FR.f": 0.06, "FL.flex": 20.0, "FR.flex": 20.0,
                "neck.p": -14.0, "head.p": -10.0}),
        (0.62, {"body.z": -0.34, "body.p": -6.0, "body.r": 12.0, "HL.f": 0.1, "HR.f": 0.08,
                "HL.flex": -30.0, "HR.flex": -30.0, "neck.p": -10.0}),
        (1.0, dict(DOWN, **{"body.r": 70.0, "body.z": -0.53, "head.ar": 40.0, "head.ap": 4.0})),
        (1.3, dict(DOWN, **{"body.r": 80.0, "body.z": -0.57})),
        (1.55, DOWN),
    ]
    return keyed("down", 1.55, keys)


def down_idle():
    """Malherido en el suelo: la respiración agitada y algún temblor."""
    L = 4.0

    def shiver(t, c):
        c["FL.flex"] = c.get("FL.flex", 0.0) + 3.0 * wobble(t, 3, 2.5, L)
        c["HL.flex"] = c.get("HL.flex", 0.0) + 2.0 * wobble(t, 5, 2.2, L)
        c["head.ap"] = c.get("head.ap", 0.0) + 1.2 * wobble(t, 6, 0.4, L)
    return keyed("down_idle", L, [(0.0, DOWN)], loop=True, layers=[_breath(0.75, 1.8, L), shiver])


def rise():
    """Se levanta despacio después de caer malherido."""
    keys = [
        (0.0, DOWN),
        (0.4, dict(DOWN, **{"head.ar": 10.0, "head.ap": 6.0, "neck.p": 4.0})),
        (0.8, dict(LIE, **{"body.z": -0.36, "head.ap": 2.0, "tail.up": 0.0, "tail.side": 0.0})),
        (1.2, {"body.z": -0.2, "body.p": 14.0, "FL.f": 0.0, "FR.f": 0.0, "FL.flex": 0.0, "FR.flex": 0.0,
               "FL.z": 0.0, "FR.z": 0.0, "FL.out": 0.0, "FR.out": 0.0, "body.r": 2.0}),
        (1.6, dict(STAND, **{"body.z": -0.05, "body.p": 0.0, "body.r": 0.0, "hips.r": 0.0, "hips.yw": 0.0,
                             "HL.f": 0.0, "HR.f": 0.0, "HL.out": 0.0, "HR.out": 0.0, "HL.flex": 0.0,
                             "HR.flex": 0.0, "head.stab": 0.0, "neck.p": -4.0, "tail.up": -6.0})),
        (2.0, dict(STAND, **{"body.f": 0.0, "head.stab": 0.0})),
    ]
    return keyed("rise", 2.0, keys)


def idle_hurt():
    """De pie y dolorido: la cabeza baja, la cola recogida y sin apoyar del todo una mano."""
    L = 5.0
    base = dict(STAND, **{
        "body.z": -0.05, "body.f": -0.02, "body.x": 0.015, "neck.p": -12.0, "head.p": -6.0,
        "FR.z": 0.035, "FR.f": 0.03, "FR.flex": 28.0, "FR.piv": 0.0,
        "tail.up": -22.0, "tail.curl": -12.0, "tail.wag": 0.0,
    })
    keys = [
        (0.0, base),
        (1.8, {}),
        (2.4, {"FR.z": 0.015, "FR.flex": 18.0, "body.x": 0.005}),
        (3.4, {}),
        (4.0, {"FR.z": 0.035, "FR.flex": 28.0, "body.x": 0.015}),
    ]

    def tremble(t, c):
        c["body.x"] = c.get("body.x", 0.0) + 0.002 * wobble(t, 9, 3.0, L)
        c["neck.p"] = c.get("neck.p", 0.0) + 0.8 * wobble(t, 10, 2.7, L)
    return keyed("idle_hurt", L, keys, loop=True, layers=[_breath(0.55, 1.5, L), tremble, _alive(13, 0.4, L)])


def hurt():
    """El respingo al recibir: encoge el cuerpo, aparta la cabeza, la cola entre las patas y se rehace."""
    keys = [
        (0.0, STAND),
        (0.06, {"body.f": -0.06, "body.z": -0.06, "body.x": 0.03, "body.r": -5.0, "hips.p": 6.0,
                "neck.p": -10.0, "neck.yw": 14.0, "head.p": -8.0, "head.r": 10.0, "jaw": 2.5,
                "tail.up": -30.0, "tail.curl": -15.0, "FL.z": 0.04, "FL.flex": 30.0}),
        (0.2, {"body.f": -0.08, "body.z": -0.08, "neck.yw": 18.0, "FL.z": 0.0, "FL.f": -0.04, "FL.flex": 0.0,
               "jaw": 0.0}),
        (0.45, {"body.f": -0.03, "body.z": -0.04, "body.x": 0.01, "body.r": -2.0, "hips.p": 2.0,
                "neck.p": -4.0, "neck.yw": 4.0, "head.p": -3.0, "head.r": 2.0, "tail.up": -12.0}),
        (0.65, dict(STAND, **{"FL.f": -0.04})),
    ]
    return keyed("hurt", 0.65, keys)


# --- Ataque y carácter ----------------------------------------------------------------------------

def growl():
    """Gruñe con recelo: baja la cabeza, carga el peso delante, enseña los dientes y avisa con un amago."""
    L = 2.4
    tense = {"body.f": 0.04, "body.z": -0.04, "body.p": -4.0, "neck.p": -14.0, "head.p": 6.0, "jaw": 0.5,
             "FL.out": 0.03, "FR.out": 0.03, "FL.f": 0.03, "FR.f": 0.03, "tail.up": 26.0, "tail.curl": 4.0,
             "tail.stiff": 1.6, "tail.wag": 1.5, "tail.hz": 4.0}
    keys = [
        (0.0, STAND),
        (0.35, tense),
        (1.3, {}),
        (1.45, {"body.f": 0.09, "neck.p": -8.0, "head.p": 2.0, "jaw": 6.0}),
        (1.6, {"body.f": 0.05, "neck.p": -14.0, "head.p": 6.0, "jaw": 0.5}),
        (2.0, {}),
        (L, STAND),
    ]

    def rumble(t, c):
        # El gruñido le hace vibrar el pecho y los labios.
        c["jaw"] = c.get("jaw", 0.0) + 0.3 * math.sin(2 * math.pi * 11.0 * t)
        c["chest.p"] = c.get("chest.p", 0.0) + 0.4 * math.sin(2 * math.pi * 11.0 * t + 1.0)
    return keyed("growl", L, keys, layers=[rumble])


def bite():
    """Mordisco corto: recoge, se lanza con el cuello, cierra (al 45 %) y sacude."""
    L = 0.6
    keys = [
        (0.0, STAND),
        (0.1, {"body.f": -0.04, "body.z": -0.04, "neck.p": 6.0, "head.p": 8.0, "jaw": 2.0,
               "tail.up": 20.0, "tail.stiff": 1.5}),
        (0.2, {"body.f": 0.1, "body.z": -0.06, "body.p": -6.0, "neck.p": -18.0, "head.p": -2.0, "jaw": 9.0,
               "FL.f": 0.03, "FR.f": 0.03}),
        (0.27, {"body.f": 0.12, "neck.p": -22.0, "head.p": -8.0, "jaw": 0.0}),
        (0.36, {"neck.yw": 10.0, "head.r": -16.0}),
        (0.44, {"neck.yw": -8.0, "head.r": 14.0}),
        (0.5, {"neck.yw": 0.0, "head.r": 0.0, "body.f": 0.04, "neck.p": -6.0, "head.p": 0.0}),
        (L, STAND),
    ]
    return keyed("bite", L, keys)


def bite_leap():
    """Mordisco con salto (el salto lo da el juego al empezar): se estira en el aire con la boca abierta,
    muerde al 55 % y cae sobre las manos."""
    L = 0.85
    keys = [
        (0.0, STAND),
        (0.05, {"body.z": -0.05, "body.p": 8.0, "HL.f": -0.05, "HR.f": -0.05, "neck.p": 4.0, "jaw": 1.5}),
        (0.16, {"body.z": 0.0, "body.p": 4.0, "FL.rel": 1.0, "FR.rel": 1.0, "HL.rel": 1.0, "HR.rel": 1.0,
                "FL.f": 0.22, "FR.f": 0.18, "FL.z": 0.1, "FR.z": 0.12, "FL.flex": 15.0, "FR.flex": 20.0,
                "HL.f": -0.22, "HR.f": -0.25, "HL.z": 0.06, "HR.z": 0.04, "HL.flex": 30.0, "HR.flex": 30.0,
                "neck.p": -6.0, "head.p": 4.0, "jaw": 8.0, "tail.up": 10.0, "tail.stiff": 1.4,
                "tail.inertia": 0.4}),
        (0.36, {"body.p": -4.0, "FL.f": 0.28, "FR.f": 0.26, "FL.z": 0.02, "FR.z": 0.04, "FL.flex": -5.0,
                "FR.flex": 0.0, "HL.f": -0.08, "HR.f": -0.1, "HL.z": 0.12, "HR.z": 0.1, "HL.flex": 45.0,
                "HR.flex": 45.0, "neck.p": -18.0, "head.p": -6.0, "jaw": 9.0}),
        (0.47, {"jaw": 0.0, "neck.p": -22.0, "head.p": -10.0, "body.p": -8.0}),
        (0.58, {"FL.rel": 0.0, "FR.rel": 0.0, "FL.f": 0.12, "FR.f": 0.1, "FL.z": 0.0, "FR.z": 0.0,
                "FL.flex": 0.0, "FR.flex": 0.0, "body.z": -0.08, "body.p": -10.0, "neck.p": -10.0,
                "neck.yw": 8.0, "head.r": -12.0}),
        (0.68, {"HL.rel": 0.0, "HR.rel": 0.0, "HL.f": 0.08, "HR.f": 0.06, "HL.z": 0.0, "HR.z": 0.0,
                "HL.flex": 0.0, "HR.flex": 0.0, "body.z": -0.06, "body.p": -3.0, "neck.yw": -6.0,
                "head.r": 10.0}),
        (L, dict(STAND, **{"FL.f": 0.0, "FR.f": 0.0, "HL.f": 0.0, "HR.f": 0.0, "neck.yw": 0.0, "head.r": 0.0,
                           "tail.inertia": 1.0})),
    ]
    return keyed("bite_leap", L, keys)


def sniff():
    """Olfatea el suelo: baja el hocico, lo pasea de un lado a otro con resoplidos cortos y avanza una mano."""
    L = 3.4
    low = {"body.f": 0.02, "body.z": -0.06, "body.p": -7.0, "neck.p": -38.0, "head.p": -14.0, "jaw": 0.0,
           "tail.up": 14.0, "tail.wag": 6.0, "tail.hz": 1.6}
    keys = [
        (0.0, STAND),
        (0.5, dict(low, **{"neck.yw": 8.0, "head.yw": 6.0})),
        (1.1, {"neck.yw": -4.0, "head.yw": -6.0, "body.f": 0.05, "FL.f": 0.07, "FL.z": 0.0}),
        (1.25, {}),
        (1.8, {"neck.yw": -14.0, "head.yw": -10.0, "head.r": 6.0}),
        (2.4, {"neck.yw": 2.0, "head.yw": 0.0, "head.r": 0.0, "neck.p": -30.0}),
        (2.9, dict(STAND, **{"body.f": 0.02, "FL.f": 0.07})),
        (L, dict(STAND, **{"body.f": 0.0, "FL.f": 0.07})),
    ]

    def step(t, c):
        # La mano izquierda se adelanta un paso (levantándose) entre 0,8 y 1,2 s.
        u = (t - 0.8) / 0.35
        if 0.0 < u < 1.0:
            c["FL.z"] = c.get("FL.z", 0.0) + 0.06 * bump(u, 0.4)
            c["FL.flex"] = c.get("FL.flex", 0.0) + 40.0 * bump(u, 0.35)
        # Resoplidos: el hocico da toquecitos rápidos mientras está abajo.
        down_k = smooth((t - 0.35) / 0.2) * (1.0 - smooth((t - 2.5) / 0.3))
        sn = math.sin(2 * math.pi * 6.0 * t)
        c["head.p"] = c.get("head.p", 0.0) + 2.2 * down_k * sn
    return keyed("sniff", L, keys, layers=[step, _breath(0.35, 0.5)])


def eat():
    """Come del suelo: la cabeza abajo, tira de la comida, mastica."""
    L = 3.0
    low = {"body.f": 0.02, "body.z": -0.07, "body.p": -8.0, "neck.p": -40.0, "head.p": -12.0,
           "FL.out": 0.03, "FR.out": 0.03, "tail.up": 4.0, "tail.wag": 4.0, "tail.hz": 1.0}
    keys = [
        (0.0, low),
        (0.6, {"neck.p": -36.0, "head.p": -4.0, "head.r": 8.0, "body.f": -0.01}),
        (0.9, {"neck.p": -40.0, "head.p": -12.0, "head.r": 0.0, "body.f": 0.02}),
        (1.8, {"neck.yw": 6.0}),
        (2.2, {"neck.p": -34.0, "head.p": -2.0, "head.r": -10.0, "neck.yw": 0.0, "body.f": -0.02}),
        (2.5, {"neck.p": -40.0, "head.p": -12.0, "head.r": 0.0, "body.f": 0.02}),
    ]

    def chew(t, c):
        c["jaw"] = c.get("jaw", 0.0) + 1.0 + 1.0 * math.sin(2 * math.pi * 3.0 * t)
        c["head.p"] = c.get("head.p", 0.0) + 1.5 * math.sin(2 * math.pi * 3.0 * t + 1.2)
    return keyed("eat", L, keys, loop=True, layers=[chew, _breath(0.33, 0.6, L)])


# --- Saltos ---------------------------------------------------------------------------------------

AIR = {"FL.rel": 1.0, "FR.rel": 1.0, "HL.rel": 1.0, "HR.rel": 1.0}


def jump():
    """Salto en el sitio: se agacha, empuja con las traseras, recoge en el aire y cae sobre las manos."""
    L = 1.0
    keys = [
        (0.0, STAND),
        (0.18, {"body.z": -0.12, "body.p": -4.0, "hips.p": -4.0, "neck.p": -6.0, "tail.up": -6.0}),
        (0.3, dict(AIR, **{"body.z": 0.07, "body.p": 18.0, "FL.f": 0.05, "FR.f": 0.05, "FL.z": 0.16, "FR.z": 0.18,
                           "FL.flex": 90.0, "FR.flex": 95.0, "HL.f": -0.2, "HR.f": -0.2, "HL.z": 0.02,
                           "HR.z": 0.02, "HL.flex": 20.0, "HR.flex": 20.0, "neck.p": 4.0, "tail.up": 10.0})),
        (0.5, {"body.p": 2.0, "FL.f": 0.12, "FR.f": 0.12, "FL.z": 0.12, "FR.z": 0.12, "FL.flex": 40.0,
               "FR.flex": 40.0, "HL.f": 0.12, "HR.f": 0.12, "HL.z": 0.14, "HR.z": 0.14, "HL.flex": 60.0,
               "HR.flex": 60.0}),
        (0.66, {"body.p": -10.0, "FL.f": 0.16, "FR.f": 0.16, "FL.z": 0.0, "FR.z": 0.0, "FL.flex": -5.0,
                "FR.flex": -5.0, "HL.f": 0.0, "HR.f": 0.0, "HL.z": 0.1, "HR.z": 0.1, "neck.p": -4.0}),
        (0.74, {"FL.rel": 0.0, "FR.rel": 0.0, "FL.f": 0.1, "FR.f": 0.1, "FL.flex": 0.0, "FR.flex": 0.0,
                "body.z": -0.1, "body.p": -8.0, "neck.p": -10.0}),
        (0.84, {"HL.rel": 0.0, "HR.rel": 0.0, "HL.f": 0.04, "HR.f": 0.04, "HL.z": 0.0, "HR.z": 0.0,
                "HL.flex": 0.0, "HR.flex": 0.0, "body.z": -0.07, "body.p": -2.0}),
        (L, dict(STAND, **{"FL.f": 0.0, "FR.f": 0.0, "HL.f": 0.0, "HR.f": 0.0})),
    ]
    return keyed("jump", L, keys)


def fall_land():
    """En el aire (cae de algo): estira las manos hacia el suelo, recoge las traseras; se queda así."""
    hang = dict(AIR, **{"body.p": -10.0, "FL.f": 0.14, "FR.f": 0.12, "FL.z": -0.02, "FR.z": 0.0,
                        "FL.flex": -10.0, "FR.flex": -5.0, "HL.f": 0.05, "HR.f": 0.03, "HL.z": 0.1, "HR.z": 0.12,
                        "HL.flex": 40.0, "HR.flex": 40.0, "neck.p": 10.0, "head.stab": 0.6, "head.ap": -12.0,
                        "tail.up": 24.0, "tail.inertia": 0.0})
    keys = [(0.0, STAND), (0.3, hang), (0.5, dict(hang, **{"FL.f": 0.16, "FR.f": 0.15}))]
    return keyed("fall_land", 0.5, keys)


# --- Agua -----------------------------------------------------------------------------------------

def _paddle(cycle, reach, lift, flex, kick, pitch, name, seconds):
    """Nado de perro: las manos dan vueltas delante del pecho (la brazada hacia abajo y atrás, la vuelta
    doblada), en diagonal con las traseras que patean menos. El cuerpo inclinado y la cabeza fuera."""
    loop = seconds
    hz = max(1, round(loop / cycle)) / loop

    def stroke(t, c):
        for leg, phase in (("FL", 0.0), ("FR", 0.5), ("HL", 0.5), ("HR", 0.0)):
            th = 2 * math.pi * (hz * t - phase)
            fore = leg[0] == "F"
            r = reach if fore else reach * kick
            hgt = lift if fore else lift * kick
            c[leg + ".rel"] = 1.0
            c[leg + ".piv"] = 0.0
            c[leg + ".f"] = r * math.cos(th) + (0.06 if fore else -0.34)
            c[leg + ".z"] = hgt * math.sin(th) + (0.1 if fore else 0.26)
            # Doblada al volver (cuando sube y va hacia delante), plana al empujar.
            c[leg + ".flex"] = (flex if fore else flex * 0.6) * max(0.0, math.sin(th + 0.6)) - 8.0
        c["body.r"] = 3.0 * math.sin(2 * math.pi * hz * t)
        c["neck.yw"] = 2.0 * math.sin(2 * math.pi * hz * t + 0.5)
    base = {"body.p": pitch, "body.z": 0.02, "hips.p": -4.0, "head.stab": 0.85, "head.ap": 8.0, "neck.p": 10.0,
            "tail.up": pitch * 0.9, "tail.curl": -6.0, "tail.wag": 5.0, "tail.hz": 0.8,
            "tail.inertia": 0.5}
    return keyed(name, seconds, [(0.0, base)], loop=True, layers=[stroke, _breath(0.5, 0.8, loop)])


def swim():
    return _paddle(0.55, 0.15, 0.11, 70.0, 0.7, 20.0, "swim", 1.1)


def swim_idle():
    return _paddle(0.9, 0.09, 0.07, 50.0, 0.5, 16.0, "swim_idle", 1.8)


# --- Todo ---------------------------------------------------------------------------------------

SPEEDS = {"walk": WALK.speed, "trot": TROT.speed, "gallop": GALLOP.speed}


def clips(rig):
    return [
        WALK.build(rig, "walk"),
        TROT.build(rig, "trot"),
        GALLOP.build(rig, "gallop"),
        idle_alert(), idle_hurt(),
        sit(), sit_down(), lie(), lie_down(),
        down(), down_idle(), rise(), hurt(),
        growl(), bite(), bite_leap(), sniff(), eat(),
        jump(), fall_land(),
        swim(), swim_idle(),
    ]
