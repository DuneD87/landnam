"""Las animaciones del cuerpo de Tuna (gata negra de ojos dorados), con el motor de pet_anims.py.
Medidas en unidades del esqueleto (tuna_rig.py: la cruz a ~0,97; en el juego, escala ~0,26). Velocidades
de clip (SPEEDS) en unidades/s: en el juego, por la escala (tuna.tres *_clip_speed).

Lo que la hace gata y no perro:
- Paso: el mismo orden lateral de cuatro tiempos, pero bajo y deslizado, la trasera pisando casi donde
  pisó la delantera, los omóplatos rodando y la cabeza baja y quieta; la cola alta con la punta en gancho.
- Trote corto; la carrera a saltos (galope de felino: la columna se dobla y se estira mucho más).
- Las orejas van en los clips (atentas, giradas a un lado, aplastadas al bufar), no en una capa aparte;
  la cola, de seis vértebras, hace látigo en la punta.
- Sentada con la cola enroscada a las patas; tumbada como una esfinge; bufa de lado con el lomo arqueado;
  caza con un salto de acecho; no jadea.
- Sus cosas (clips de reposo para el juego): groom (lame la mano y se lava la cara), groom_flank (se lame
  el costado), stretch (se despereza), knead (amasa), circle_lie (da una vuelta y se tumba hecha un ovillo),
  curl (el ovillo, durmiendo) y stalk (agazapada, menea el trasero antes de saltar).

Vista previa sin ventana:
    ~/tools/blender-5.2.3-linux-x64/blender -b models/_pack/tuna/tuna_rig.blend --factory-startup \\
        -P tools/fauna/pet_anims.py -- --rig="Gata · rig" --anims=tools/fauna/tuna_anims.py \\
        --sheet=build/pet/tuna/anims --target=0,0,0.6 --zoom=2.4 [--clips=walk,sit] [--views=side,three]
"""

import math

from mathutils import Matrix, Vector

from pet_anims import FPS, Clip, Gait, keyed, wobble, bump, smooth

SPEC = {
    "pelvis": "Pelvis", "loin": "Lomo", "chest": "Pecho", "jaw": "Mandíbula",
    "neck_chain": ["Cuello", "Cabeza"],
    "tail": ["Cola.01", "Cola.02", "Cola.03", "Cola.04", "Cola.05", "Cola.06"],
    "straighten_tail": [],
    # Seis vértebras: la base levanta la cola, la curva va sobre todo a la punta (el gancho) y el meneo
    # crece hacia la punta (el látigo de gato, no el abanico del perro).
    "tail_dyn": {
        "weights": [0.24, 0.2, 0.17, 0.15, 0.13, 0.11],
        "freqs": [3.2, 2.9, 2.6, 2.3, 2.1, 1.9],
        "lag": 0.09,
        "up": [1.0, 0.25, 0.12, 0.05, 0.0, 0.0],
        "curl": [0.0, 0.05, 0.12, 0.22, 0.32, 0.4],
        "side": [1.0, 0.35, 0.25, 0.2, 0.15, 0.1],
        "wag": [0.25, 0.3, 0.38, 0.46, 0.55, 0.65],
    },
    "ears": {"L": ["Oreja.L", "Punta de oreja.L"], "R": ["Oreja.R", "Punta de oreja.R"]},
    "legs": {
        "FL": {"ik": "Pata delantera.L", "pole": "Codo.L", "upper": "Hombro.L", "lower": "Antebrazo.L", "foot": "Mano.L"},
        "FR": {"ik": "Pata delantera.R", "pole": "Codo.R", "upper": "Hombro.R", "lower": "Antebrazo.R", "foot": "Mano.R"},
        "HL": {"ik": "Pata trasera.L", "pole": "Rodilla.L", "upper": "Muslo.L", "lower": "Pierna.L", "foot": "Corvejón.L"},
        "HR": {"ik": "Pata trasera.R", "pole": "Rodilla.R", "upper": "Muslo.R", "lower": "Pierna.R", "foot": "Corvejón.R"},
    },
    "still": ["Raíz"],
    # Los clips sueltos empiezan con la cola ya en su sitio (sin el latigazo desde el reposo del modelo).
    "tail_settle": True,
    # De lado, la cola se dobla sobre el eje dorsal de cada vértebra (se enrosca sobre el suelo al sentarse).
    "tail_axes": "bone",
    # La cola erguida de gato al andar y correr (tail.erect): vertical desde la base, con la punta en un
    # gancho suave hacia delante. Grados sobre la horizontal, hacia atrás (90 = vertical).
    "tail_erect": [82.0, 90.0, 91.0, 93.0, 100.0, 115.0],
}

LEGS = ("FL", "FR", "HL", "HR")

# De pie, tranquila: la cola alta con la punta curvada (contenta), la cabeza algo baja, orejas al frente.
STAND = {"body.z": -0.02, "neck.p": -4.0, "head.p": 2.0, "tail.up": 55.0, "tail.curl": 40.0,
         "ears.out": 4.0}

# Orejas: atentas (al frente, juntas), relajadas (algo abiertas), aplastadas (miedo, enfado), de avión
# (molesta) y una girada a un lado (escucha algo).
EARS_ALERT = {"ears.back": -8.0, "ears.out": -4.0, "ears.turn": -6.0}
EARS_SOFT = {"ears.back": 6.0, "ears.out": 10.0, "ears.turn": 6.0}
EARS_FLAT = {"ears.back": 55.0, "ears.out": 30.0, "ears.turn": 25.0}
EARS_PLANE = {"ears.back": 22.0, "ears.out": 38.0, "ears.turn": 35.0}


def _ears(values):
    """Las tres de las dos orejas a la vez, sin tocar las de cada una."""
    return dict(values)


def _girdles(c, legs, yaw_k, roll_k, chest_yaw_k=None, chest_roll_k=None):
    """La cadera y la cruz giran hacia la pata de su lado que va delante y caen hacia la que vuela."""
    f = {leg: legs[leg][2] for leg in legs}
    z = {leg: legs[leg][3] for leg in legs}
    c["hips.yw"] = c.get("hips.yw", 0.0) - yaw_k * (f["HL"] - f["HR"])
    c["hips.r"] = c.get("hips.r", 0.0) - roll_k * (z["HL"] - z["HR"])
    c["chest.yw"] = c.get("chest.yw", 0.0) - (chest_yaw_k if chest_yaw_k is not None else yaw_k) * (f["FL"] - f["FR"])
    c["chest.r"] = c.get("chest.r", 0.0) - (chest_roll_k if chest_roll_k is not None else roll_k) * (z["FL"] - z["FR"])


def _add(c, name, v):
    c[name] = c.get(name, 0.0) + v


# --- Marchas --------------------------------------------------------------------------------------

def _walk_extra(s, c, legs):
    _girdles(c, legs, yaw_k=12.0, roll_k=30.0, chest_roll_k=45.0)
    # Los omóplatos ruedan: la cruz sube un poco al cargar cada mano; la cabeza, quieta (head.stab), con
    # un asentimiento pequeño que llega un poco tarde.
    _add(c, "neck.p", 1.5 * math.cos(2 * math.pi * (2 * s - 0.2)))
    _add(c, "head.ap", 1.2 * math.cos(2 * math.pi * (2 * s - 0.32)))
    _add(c, "neck.yw", 2.5 * math.sin(2 * math.pi * (s - 0.25)))
    _add(c, "body.x", 0.01 * math.sin(2 * math.pi * (s - 0.1)))
    # La columna ondula de lado: el lomo a contrapié de la cadera y la cruz.
    _add(c, "loin.yw", 3.0 * math.sin(2 * math.pi * (s - 0.05)))
    # La cola (erguida) rebota dos veces por vuelta (llega tarde al paso) y las orejas con ella.
    _add(c, "tail.up", 3.5 * math.cos(2 * math.pi * (2 * s - 0.4)))
    _add(c, "tail.curl", 4.0 * math.cos(2 * math.pi * (2 * s - 0.55)))
    _add(c, "ears.back", 2.5 * math.cos(2 * math.pi * (2 * s - 0.3)))
    # Las orejas se mueven sueltas con el paso.
    _add(c, "earL.turn", 4.0 * math.sin(2 * math.pi * (s + 0.1)))
    _add(c, "earR.turn", 4.0 * math.sin(2 * math.pi * (s + 0.6)))


WALK = Gait(
    cycle=0.72, speed=1.1,
    touch={"HL": 0.0, "FL": 0.26, "HR": 0.5, "FR": 0.76},
    duty={"HL": 0.64, "HR": 0.64, "FL": 0.64, "FR": 0.64},
    lift={"F": 0.06, "H": 0.055}, lift_peak={"F": 0.4, "H": 0.45},
    flex={"F": 85.0, "H": 38.0}, roll_off={"F": 22.0, "H": 16.0},
    reach_pad={"F": 0.04, "H": 0.0}, out={"F": -0.03, "H": -0.03},
    ext={"F": 0.93, "H": 0.9}, squash=0.03, pull_back=0.3, bob={"F": 0.5, "H": 0.5},
    extra=_walk_extra,
    defaults=dict(STAND, **{"body.z": -0.05, "neck.p": -10.0, "head.stab": 0.6, "head.ap": -4.0,
                            "tail.erect": 1.0, "tail.up": 0.0, "tail.curl": 0.0, "tail.wag": 1.5,
                            "tail.hz": 1 / 0.72, "tail.stiff": 2.4, "tail.inertia": 0.5}),
)


def _trot_extra(s, c, legs):
    _girdles(c, legs, yaw_k=6.0, roll_k=16.0)
    _add(c, "neck.p", 1.0 * math.cos(2 * math.pi * (2 * s - 0.3)))
    _add(c, "loin.yw", 2.0 * math.sin(2 * math.pi * (s - 0.05)))
    _add(c, "tail.up", 4.0 * math.cos(2 * math.pi * (2 * s - 0.45)))
    _add(c, "ears.back", 3.0 * math.cos(2 * math.pi * (2 * s - 0.35)))


TROT = Gait(
    cycle=0.46, speed=2.7,
    touch={"HL": 0.0, "FR": 0.03, "HR": 0.5, "FL": 0.53},
    duty={"HL": 0.45, "HR": 0.45, "FL": 0.43, "FR": 0.43},
    lift={"F": 0.1, "H": 0.08}, lift_peak={"F": 0.38, "H": 0.42},
    flex={"F": 100.0, "H": 45.0}, roll_off={"F": 24.0, "H": 18.0},
    reach_pad={"F": 0.07, "H": 0.02}, out={"F": -0.04, "H": -0.04},
    ext={"F": 0.94, "H": 0.9}, squash=0.04, pull_back=0.4, bob={"F": 0.6, "H": 0.6},
    extra=_trot_extra,
    defaults=dict(STAND, **{"body.z": -0.04, "neck.p": -8.0, "head.stab": 0.75, "head.ap": -2.0,
                            "tail.erect": 1.0, "tail.up": 0.0, "tail.curl": 0.0, "tail.wag": 1.0,
                            "tail.hz": 1 / 0.46, "tail.stiff": 2.8, "tail.inertia": 0.5,
                            "ears.back": 6.0}),
)


def _gallop_extra(s, c, legs):
    # Galope de felino: la columna se recoge (arqueada, las traseras por delante de las manos) y se estira
    # del todo al empujar con las traseras; el doble de lo que dobla Nuca.
    flex = math.cos(2 * math.pi * (s - 0.9))
    _add(c, "hips.p", 22.0 * flex)
    _add(c, "loin.p", 9.0 * flex)
    _add(c, "chest.p", -14.0 * flex)
    _add(c, "neck.p", -7.0 * math.cos(2 * math.pi * (s - 0.45)))
    # La cola, erguida: compensa casi todo el cabeceo de la cadera para seguir de pie.
    _add(c, "tail.up", 16.0 * flex)
    _add(c, "ears.back", 5.0 * math.cos(2 * math.pi * (s - 0.3)))
    _girdles(c, legs, yaw_k=3.0, roll_k=8.0)


GALLOP = Gait(
    cycle=0.36, speed=6.4,
    touch={"HL": 0.0, "HR": 0.07, "FL": 0.43, "FR": 0.5},
    duty={"HL": 0.28, "HR": 0.28, "FL": 0.26, "FR": 0.26},
    lift={"F": 0.17, "H": 0.15}, lift_peak={"F": 0.35, "H": 0.4},
    flex={"F": 125.0, "H": 70.0}, roll_off={"F": 30.0, "H": 25.0},
    reach_pad={"F": 0.17, "H": 0.14}, out={"F": -0.05, "H": -0.06},
    ext={"F": 0.95, "H": 0.9}, squash=0.07, pull_back=0.45, harmonics=5, bob={"F": 0.8, "H": 0.8},
    extra=_gallop_extra,
    defaults={"body.z": -0.06, "head.stab": 0.65, "head.ap": -8.0, "neck.p": -10.0, "tail.erect": 1.0,
              "tail.up": -6.0, "tail.curl": -10.0, "tail.wag": 1.0, "tail.hz": 1 / 0.36, "tail.stiff": 3.2,
              "tail.inertia": 0.12,
              "ears.back": 30.0, "ears.out": 12.0},
)


# --- Capas de vida ---------------------------------------------------------------------------------

def _hz(rate, loop):
    return max(1, round(rate * loop)) / loop if loop else rate


def _breath(rate=0.3, depth=1.0, loop=None):
    """Respira: el pecho sube y se abre; con [loop] cierra la vuelta."""
    def layer(t, c):
        b = math.sin(2 * math.pi * _hz(rate, loop) * t)
        _add(c, "chest.p", 0.8 * depth * b)
        _add(c, "body.z", 0.003 * depth * b)
        _add(c, "neck.p", -0.4 * depth * b)
    return layer


def _alive(seed, amount=1.0, loop=None):
    """Lo que nunca está quieto del todo: el peso, la cabeza, y cada oreja por su cuenta."""
    def layer(t, c):
        k = amount
        _add(c, "body.x", 0.006 * k * wobble(t, seed, 0.13, loop))
        _add(c, "body.f", 0.005 * k * wobble(t, seed + 1, 0.11, loop))
        _add(c, "head.yw", 2.5 * k * wobble(t, seed + 2, 0.22, loop))
        _add(c, "head.p", 1.5 * k * wobble(t, seed + 3, 0.2, loop))
        _add(c, "head.r", 1.5 * k * wobble(t, seed + 4, 0.17, loop))
        _add(c, "earL.turn", 6.0 * k * wobble(t, seed + 5, 0.3, loop))
        _add(c, "earR.turn", 6.0 * k * wobble(t, seed + 6, 0.27, loop))
    return layer


def _ear_life(seed, amount=1.0, loop=None):
    """Las orejas exploran solas: cada una gira y se inclina por su cuenta, despacio."""
    def layer(t, c):
        k = amount
        _add(c, "earL.back", 5.0 * k * wobble(t, seed + 11, 0.21, loop))
        _add(c, "earR.back", 5.0 * k * wobble(t, seed + 12, 0.19, loop))
        _add(c, "earL.out", 3.0 * k * wobble(t, seed + 13, 0.16, loop))
        _add(c, "earR.out", 3.0 * k * wobble(t, seed + 14, 0.15, loop))
    return layer


def _tail_life(seed, amount=1.0, loop=None):
    """La cola nunca está quieta: la curva de la punta y la base se mecen despacio."""
    def layer(t, c):
        k = amount
        _add(c, "tail.curl", 10.0 * k * wobble(t, seed + 21, 0.18, loop))
        _add(c, "tail.side", 5.0 * k * wobble(t, seed + 22, 0.12, loop))
        _add(c, "tail.up", 4.0 * k * wobble(t, seed + 23, 0.1, loop))
    return layer


def _ear_flick(times, side="L", amount=1.0):
    """Sacudidas rápidas de una oreja (algo le hace cosquillas): giro y vuelta en ~0,25 s."""
    def layer(t, c):
        for t0 in times:
            u = (t - t0) / 0.25
            if 0.0 < u < 1.0:
                k = bump(u, 0.3) * amount
                _add(c, "ear%s.turn" % side, 35.0 * k)
                _add(c, "ear%s.back" % side, 25.0 * k)
    return layer


def _tail_tip(rate=0.6, amount=8.0, loop=None):
    """La punta de la cola que va y viene sola (despacio) aunque la gata esté quieta."""
    def layer(t, c):
        _add(c, "tail.wrap", amount * math.sin(2 * math.pi * _hz(rate, loop) * t))
    return layer


# --- De pie ---------------------------------------------------------------------------------------

def idle_alert():
    """De pie, atenta: primero se giran las orejas hacia el ruido, luego la cabeza va de un golpe y se queda
    mirando; el peso pasa de un lado a otro; la punta de la cola va y viene."""
    L = 7.0
    base = dict(STAND, **{"tail.wag": 4.0, "tail.hz": 0.7})
    keys = [
        (0.0, base),
        (1.0, {"body.x": 0.0}),
        (1.12, {"earR.turn": 32.0, "earL.turn": 8.0}),
        (1.38, {"neck.yw": -16.0, "head.yw": -20.0, "head.r": -5.0, "neck.p": 0.0, "body.x": -0.012}),
        (2.5, {"neck.yw": -17.0, "head.yw": -23.0, "head.p": 3.0}),
        (2.8, {"neck.yw": -3.0, "head.yw": -4.0, "head.r": 0.0, "head.p": 2.0, "neck.p": -4.0,
               "earR.turn": 6.0, "earL.turn": 0.0}),
        (3.6, {"body.x": 0.01}),
        (3.7, {"earL.turn": 34.0, "earR.turn": -4.0}),
        (3.95, {"neck.yw": 14.0, "head.yw": 18.0, "head.r": 6.0, "neck.p": 2.0}),
        (4.5, {"head.p": -2.0}),
        (5.2, {"neck.yw": 15.0, "head.yw": 20.0, "head.p": 0.0, "tail.wag": 9.0}),
        (5.55, {"neck.yw": 0.0, "head.yw": 0.0, "head.r": 0.0, "neck.p": -4.0, "earL.turn": 0.0,
                "earR.turn": 0.0, "body.x": 0.0, "tail.wag": 4.0}),
    ]
    return keyed("idle_alert", L, keys, loop=True,
                 layers=[_breath(0.3, 0.7, L), _alive(1, 0.7, L), _ear_life(1, 1.0, L), _tail_life(1, 1.0, L),
                         _ear_flick([3.1], "R"), _ear_flick([6.3], "L", 0.7)])


# --- Sentada y tumbada ----------------------------------------------------------------------------

# Sentada: la grupa en el suelo, las manos rectas y juntas, los corvejones planos; la cola enroscada a
# las patas por la derecha.
SIT = {
    "body.p": 36.0, "body.z": -0.30, "body.f": 0.1, "hips.p": 8.0, "loin.p": -4.0,
    "neck.p": -6.0, "head.stab": 0.8, "head.ap": 2.0,
    "FL.f": -0.12, "FR.f": -0.12, "FL.out": -0.02, "FR.out": -0.02,
    "HL.f": 0.17, "HR.f": 0.17, "HL.out": 0.03, "HR.out": 0.03, "HL.flex": -42.0, "HR.flex": -42.0,
    "tail.up": 100.0, "tail.curl": -60.0, "tail.side": -40.0, "tail.wrap": -190.0, "tail.stiff": 1.4,
}

# Tumbada como una esfinge: el pecho en el suelo, los antebrazos delante, las traseras recogidas bajo
# la cadera; la cola por un lado.
LIE = {
    "body.z": -0.5, "body.p": 2.0, "body.f": 0.0, "body.r": 3.0, "hips.r": 8.0, "hips.yw": 3.0,
    "neck.p": 4.0, "head.stab": 0.85, "head.ap": -2.0,
    "FL.f": 0.17, "FR.f": 0.15, "FL.z": 0.0, "FR.z": 0.0, "FL.flex": -40.0, "FR.flex": -40.0,
    "FL.out": -0.01, "FR.out": -0.01,
    "HL.f": 0.2, "HR.f": 0.18, "HL.out": 0.1, "HR.out": 0.02, "HL.flex": -46.0, "HR.flex": -46.0,
    "tail.up": 58.0, "tail.side": -20.0, "tail.curl": -20.0, "tail.wrap": -70.0, "tail.stiff": 1.4,
}


def _first(clip):
    """La primera pose de un clip en bucle (con sus capas): donde acaba su entrada, para que empalmen."""
    return {k: v for k, v in clip.frames[0].items() if not k.startswith("tail.") or k.count(".") == 1}


def sit():
    """Sentada esperando: las orejas oyen algo y la cabeza va detrás, de golpe, y se queda mirando; la punta
    de la cola da golpecitos en el suelo; de vez en cuando entorna la cabeza (se relaja)."""
    L = 8.0
    base = dict(SIT, **EARS_SOFT)
    keys = [
        (0.0, base),
        (1.2, {}),
        (1.3, {"earL.turn": 30.0}),
        (1.55, {"neck.yw": 18.0, "head.yw": 16.0, "head.ar": 5.0, "head.ap": 5.0}),
        (2.9, {"neck.yw": 19.0, "head.yw": 18.0, "head.ap": 7.0}),
        (3.2, {"neck.yw": 0.0, "head.yw": 0.0, "head.ar": 0.0, "head.ap": 2.0, "earL.turn": 0.0}),
        (4.2, {}),
        # Se relaja: baja un poco la cabeza y abre las orejas; se recompone.
        (4.9, {"head.ap": -6.0, "neck.p": -9.0, "ears.out": 18.0}),
        (5.8, {"head.ap": -5.0}),
        (6.1, {"head.ap": 2.0, "neck.p": -6.0, "ears.out": 10.0}),
        (6.3, {"earR.turn": 28.0}),
        (6.55, {"neck.yw": -12.0, "head.yw": -12.0, "head.ar": -4.0}),
        (7.4, {"neck.yw": 0.0, "head.yw": 0.0, "head.ar": 0.0, "earR.turn": 0.0}),
    ]
    return keyed("sit", L, keys, loop=True,
                 layers=[_breath(0.3, 0.8, L), _alive(7, 0.5, L), _ear_life(7, 1.0, L), _tail_tip(4 / 8.0, 10.0, L),
                         _tail_life(7, 0.6, L), _ear_flick([3.8], "L")])


def sit_down():
    """De pie a sentada: la grupa baja doblando las traseras, la cola se recoge alrededor."""
    keys = [
        (0.0, dict(STAND, **{"tail.inertia": 0.3})),
        (0.15, {"body.f": 0.02, "neck.p": 0.0, "tail.up": 40.0}),
        (0.5, dict(SIT, **{"body.p": 30.0, "body.z": -0.29, "tail.up": 70.0, "tail.wrap": -40.0,
                           "head.ap": 0.0})),
        (0.7, dict(SIT, **{"body.z": -0.35, "tail.wrap": -100.0})),
        (1.0, _first(sit())),
    ]
    return keyed("sit_down", 1.0, keys, layers=[_breath(0.3, 0.6)])


def lie():
    """Tumbada: respira hondo y despacio; se le cierra la cabeza poco a poco (dormitando) y la levanta de
    golpe si algo suena; las orejas siguen escuchando; la punta de la cola se mueve."""
    L = 10.0
    base = dict(LIE, **EARS_SOFT)
    keys = [
        (0.0, base),
        (1.5, {}),
        (3.2, {"head.ap": -9.0, "neck.p": -2.0, "ears.out": 18.0}),
        (4.6, {"head.ap": -14.0, "neck.p": -6.0, "ears.out": 22.0}),
        (4.75, {"earR.turn": 32.0, "ears.out": 10.0}),
        (5.0, {"head.ap": 0.0, "neck.p": 6.0, "neck.yw": -12.0, "head.yw": -10.0}),
        (6.4, {"neck.yw": -13.0, "head.yw": -12.0}),
        (6.8, {"neck.yw": 0.0, "head.yw": 0.0, "earR.turn": 6.0, "neck.p": 4.0, "head.ap": -2.0}),
        (8.4, {"neck.yw": 10.0, "head.yw": 8.0}),
        (9.2, {"neck.yw": 0.0, "head.yw": 0.0}),
    ]
    return keyed("lie", L, keys, loop=True,
                 layers=[_breath(0.22, 1.3, L), _alive(11, 0.35, L), _ear_life(11, 0.8, L),
                         _tail_tip(3 / 10.0, 12.0, L), _tail_life(11, 0.5, L), _ear_flick([2.4], "L", 0.6)])


def lie_down():
    """De sentada a tumbada: adelanta las manos una tras otra y baja el pecho."""
    keys = [
        (0.0, _first(sit())),
        (0.25, {"FL.f": -0.04, "FL.z": 0.05, "FL.flex": 30.0, "body.z": -0.36, "neck.p": -4.0}),
        (0.5, {"FL.f": 0.1, "FL.z": 0.0, "FL.flex": -20.0, "FR.f": -0.06, "FR.z": 0.05, "FR.flex": 30.0}),
        (0.75, dict(LIE, **{"body.z": -0.46, "FR.f": 0.1, "FR.z": 0.02})),
        (0.9, dict(LIE, **{"body.z": -0.52})),
        (1.05, _first(lie())),
    ]
    return keyed("lie_down", 1.05, keys)


# --- Malherida ------------------------------------------------------------------------------------

# Tumbada de costado (sobre el derecho), las patas sueltas hacia delante del vientre.
DOWN = {
    "body.r": 80.0, "body.z": -0.62, "body.x": -0.05, "body.p": 0.0, "loin.yw": 8.0, "chest.yw": 6.0,
    "neck.p": -4.0, "head.stab": 0.85, "head.ap": -4.0, "head.ar": 70.0, "head.ayw": 6.0,
    "FL.out": 0.36, "FL.f": 0.03, "FL.z": 0.12, "FL.flex": 25.0, "FL.r": 60.0,
    "FR.out": -0.66, "FR.f": -0.05, "FR.z": 0.02, "FR.flex": 35.0, "FR.r": -60.0,
    "HL.out": 0.32, "HL.f": 0.08, "HL.z": 0.14, "HL.flex": 30.0, "HL.r": 60.0,
    "HR.out": -0.6, "HR.f": -0.02, "HR.z": 0.02, "HR.flex": 30.0, "HR.r": -60.0,
    "tail.up": 20.0, "tail.side": 12.0, "tail.wrap": 25.0, "tail.curl": -30.0, "ears.back": 30.0,
    "ears.out": 25.0,
}


def down():
    """Cae malherida: se le doblan las manos, da con el pecho y se va de costado."""
    keys = [
        (0.0, STAND),
        (0.12, {"body.f": -0.03, "body.z": -0.04, "neck.p": -8.0, "head.p": -6.0, "tail.up": -5.0,
                "tail.curl": -10.0, "ears.back": 40.0}),
        (0.38, {"body.z": -0.22, "body.p": -12.0, "FL.f": 0.08, "FR.f": 0.06, "FL.flex": 20.0, "FR.flex": 20.0,
                "neck.p": -14.0, "head.p": -10.0}),
        (0.62, {"body.z": -0.38, "body.p": -6.0, "body.r": 12.0, "HL.f": 0.1, "HR.f": 0.08,
                "HL.flex": -30.0, "HR.flex": -30.0, "neck.p": -10.0}),
        (1.0, dict(DOWN, **{"body.r": 72.0, "body.z": -0.58, "head.ar": 40.0, "head.ap": 4.0})),
        (1.3, dict(DOWN, **{"body.r": 82.0, "body.z": -0.63})),
        (1.55, DOWN),
    ]
    return keyed("down", 1.55, keys)


def down_idle():
    """Malherida en el suelo: la respiración agitada, algún temblor y la punta de la cola."""
    L = 4.0

    def shiver(t, c):
        _add(c, "FL.flex", 3.0 * wobble(t, 3, 2.5, L))
        _add(c, "HL.flex", 2.0 * wobble(t, 5, 2.2, L))
        _add(c, "head.ap", 1.2 * wobble(t, 6, 0.4, L))
    return keyed("down_idle", L, [(0.0, DOWN)], loop=True,
                 layers=[_breath(0.75, 1.8, L), shiver, _tail_tip(2 / 4.0, 6.0, L), _ear_life(29, 0.5, L)])


def rise():
    """Se levanta despacio después de caer malherida."""
    keys = [
        (0.0, DOWN),
        (0.4, dict(DOWN, **{"head.ar": 10.0, "head.ap": 6.0, "neck.p": 4.0})),
        (0.8, dict(LIE, **{"body.z": -0.46, "head.ap": 2.0, "tail.up": 0.0, "tail.side": 0.0,
                           "tail.wrap": 0.0, "ears.back": 20.0})),
        (1.2, {"body.z": -0.22, "body.p": 14.0, "FL.f": 0.0, "FR.f": 0.0, "FL.flex": 0.0, "FR.flex": 0.0,
               "FL.z": 0.0, "FR.z": 0.0, "FL.out": 0.0, "FR.out": 0.0, "body.r": 2.0}),
        (1.6, dict(STAND, **{"body.z": -0.05, "body.p": 0.0, "body.r": 0.0, "hips.r": 0.0, "hips.yw": 0.0,
                             "HL.f": 0.0, "HR.f": 0.0, "HL.out": 0.0, "HR.out": 0.0, "HL.flex": 0.0,
                             "HR.flex": 0.0, "head.stab": 0.0, "neck.p": -6.0, "tail.up": 10.0,
                             "ears.back": 10.0})),
        (2.0, dict(STAND, **{"body.f": 0.0, "head.stab": 0.0, "ears.back": 0.0})),
    ]
    return keyed("rise", 2.0, keys)


def idle_hurt():
    """De pie y dolorida: agachada, las orejas caídas a los lados, la cola baja y una mano sin apoyar."""
    L = 5.0
    base = dict(STAND, **{
        "body.z": -0.08, "body.f": -0.02, "body.x": 0.015, "neck.p": -14.0, "head.p": -6.0,
        "FR.z": 0.035, "FR.f": 0.03, "FR.flex": 30.0, "FR.piv": 0.0,
        "tail.up": -10.0, "tail.curl": -6.0, "tail.wag": 0.0, "ears.back": 30.0, "ears.out": 30.0,
        "ears.turn": 25.0,
    })
    keys = [
        (0.0, base),
        (1.8, {}),
        (2.4, {"FR.z": 0.015, "FR.flex": 18.0, "body.x": 0.005}),
        (3.4, {}),
        (4.0, {"FR.z": 0.035, "FR.flex": 30.0, "body.x": 0.015}),
    ]

    def tremble(t, c):
        _add(c, "body.x", 0.002 * wobble(t, 9, 3.0, L))
        _add(c, "neck.p", 0.8 * wobble(t, 10, 2.7, L))
    return keyed("idle_hurt", L, keys, loop=True, layers=[_breath(0.55, 1.5, L), tremble, _alive(13, 0.4, L),
                                                         _ear_life(13, 0.6, L), _tail_life(13, 0.4, L)])


def hurt():
    """El respingo al recibir: se encoge y salta hacia atrás, orejas aplastadas, cola esponjada abajo."""
    keys = [
        (0.0, STAND),
        (0.06, dict(EARS_FLAT, **{"body.f": -0.08, "body.z": -0.1, "body.x": 0.03, "body.r": -6.0,
                                  "hips.p": 8.0, "neck.p": -12.0, "neck.yw": 14.0, "head.p": -8.0,
                                  "head.r": 10.0, "jaw": 2.0, "tail.up": -20.0, "tail.curl": -10.0,
                                  "FL.z": 0.05, "FL.flex": 40.0})),
        (0.2, {"body.f": -0.1, "body.z": -0.11, "neck.yw": 18.0, "FL.z": 0.0, "FL.f": -0.05, "FL.flex": 0.0,
               "jaw": 0.0}),
        (0.45, {"body.f": -0.04, "body.z": -0.05, "body.x": 0.01, "body.r": -2.0, "hips.p": 2.0,
                "neck.p": -5.0, "neck.yw": 4.0, "head.p": -3.0, "head.r": 2.0, "tail.up": 10.0,
                "ears.back": 30.0, "ears.out": 20.0, "ears.turn": 15.0}),
        (0.65, dict(STAND, **{"FL.f": -0.05, "ears.back": 0.0, "ears.turn": 0.0})),
    ]
    return keyed("hurt", 0.65, keys)


# --- Ataque y carácter ----------------------------------------------------------------------------

def growl(rig):
    """Bufa: se pone de lado, arquea el lomo sobre las patas tiesas, la cola en alto y las orejas
    aplastadas; amaga un zarpazo y vuelve."""
    L = 2.6
    arch = dict(EARS_FLAT, **{
        "body.z": -0.03, "body.yw": 28.0, "hips.p": 20.0, "loin.p": 6.0, "chest.p": -16.0,
        "neck.yw": -32.0, "neck.p": -10.0, "head.p": 2.0, "head.yw": -8.0, "jaw": 4.0,
        "FL.out": 0.03, "FR.out": 0.03, "HL.out": 0.03, "HR.out": 0.03,
        "tail.up": 92.0, "tail.curl": -30.0, "tail.side": 8.0, "tail.stiff": 2.0, "tail.wag": 1.0,
        "tail.hz": 3.0,
    })
    keys = [
        (0.0, STAND),
        (0.3, arch),
        (1.25, {}),
        (1.38, {"FL.rel": 0.6, "FL.f": 0.12, "FL.z": 0.14, "FL.flex": 60.0, "jaw": 7.0, "body.f": 0.03,
                "neck.p": -6.0}),
        (1.52, {"FL.rel": 0.3, "FL.f": 0.1, "FL.z": 0.02, "FL.flex": 10.0, "jaw": 4.0}),
        (1.7, {"FL.rel": 0.0, "FL.f": 0.0, "FL.z": 0.0, "FL.flex": 0.0, "body.f": 0.0, "neck.p": -10.0}),
        (2.1, {}),
        (L, STAND),
    ]

    def hiss(t, c):
        # El bufido: un temblor en la boca y en el pecho.
        k = smooth((t - 0.25) / 0.2) * (1.0 - smooth((t - 2.1) / 0.3))
        _add(c, "jaw", 0.6 * k * math.sin(2 * math.pi * 13.0 * t))
        _add(c, "chest.p", 0.5 * k * math.sin(2 * math.pi * 13.0 * t + 1.0))
    return keyed("growl", L, keys, layers=[hiss, _feet_follow_yaw(rig)])


def bite():
    """Zarpazo y mordisco corto: se alza un poco, golpea con la mano, muerde (al 45 %) y vuelve."""
    L = 0.6
    keys = [
        (0.0, STAND),
        (0.1, dict(EARS_PLANE, **{"body.f": -0.04, "body.z": -0.05, "body.p": 6.0, "neck.p": 4.0,
                                  "head.p": 6.0, "jaw": 2.0, "FL.rel": 0.7, "FL.f": 0.06, "FL.z": 0.16,
                                  "FL.flex": 80.0, "tail.up": 30.0, "tail.stiff": 1.5})),
        (0.2, {"body.f": 0.08, "body.z": -0.07, "body.p": -6.0, "neck.p": -16.0, "head.p": -2.0, "jaw": 8.0,
               "FL.f": 0.2, "FL.z": 0.02, "FL.flex": 0.0}),
        (0.27, {"body.f": 0.1, "neck.p": -20.0, "head.p": -8.0, "jaw": 0.0, "FL.rel": 0.0, "FL.f": 0.12,
                "FL.z": 0.0}),
        (0.36, {"neck.yw": 9.0, "head.r": -14.0}),
        (0.44, {"neck.yw": -7.0, "head.r": 12.0}),
        (0.5, {"neck.yw": 0.0, "head.r": 0.0, "body.f": 0.03, "neck.p": -6.0, "head.p": 0.0, "FL.f": 0.03}),
        (L, dict(STAND, **{"ears.back": 0.0, "ears.turn": 0.0})),
    ]
    return keyed("bite", L, keys)


def bite_leap():
    """El salto de caza (el salto lo da el juego al empezar): se estira en el aire con las manos abiertas
    por delante, cae sobre la presa con las dos (al 55 %) y la muerde."""
    L = 0.85
    keys = [
        (0.0, dict(STAND, **EARS_ALERT)),
        (0.05, {"body.z": -0.1, "body.p": 6.0, "HL.f": -0.05, "HR.f": -0.05, "neck.p": -6.0}),
        (0.16, {"body.z": 0.0, "body.p": 14.0, "FL.rel": 1.0, "FR.rel": 1.0, "HL.rel": 1.0, "HR.rel": 1.0,
                "FL.f": 0.3, "FR.f": 0.28, "FL.z": 0.18, "FR.z": 0.2, "FL.flex": -10.0, "FR.flex": -8.0,
                "HL.f": -0.3, "HR.f": -0.32, "HL.z": 0.08, "HR.z": 0.06, "HL.flex": 20.0, "HR.flex": 20.0,
                "neck.p": -4.0, "head.p": 4.0, "jaw": 3.0, "tail.up": 15.0, "tail.stiff": 1.4,
                "tail.inertia": 0.4}),
        (0.36, {"body.p": -6.0, "FL.f": 0.34, "FR.f": 0.32, "FL.z": 0.04, "FR.z": 0.05, "FL.flex": -20.0,
                "FR.flex": -18.0, "HL.f": -0.1, "HR.f": -0.12, "HL.z": 0.14, "HR.z": 0.12, "HL.flex": 50.0,
                "HR.flex": 50.0, "neck.p": -14.0, "head.p": -4.0, "jaw": 6.0}),
        (0.47, {"FL.rel": 0.0, "FR.rel": 0.0, "FL.f": 0.22, "FR.f": 0.2, "FL.z": 0.0, "FR.z": 0.0,
                "FL.flex": -10.0, "FR.flex": -10.0, "body.z": -0.12, "body.p": -12.0, "neck.p": -22.0,
                "head.p": -10.0, "jaw": 6.0}),
        (0.55, {"jaw": 0.0, "neck.p": -26.0, "head.p": -12.0}),
        (0.68, {"HL.rel": 0.0, "HR.rel": 0.0, "HL.f": 0.1, "HR.f": 0.08, "HL.z": 0.0, "HR.z": 0.0,
                "HL.flex": 0.0, "HR.flex": 0.0, "body.z": -0.1, "body.p": -6.0, "neck.yw": 7.0,
                "head.r": -10.0}),
        (L, dict(STAND, **{"FL.f": 0.06, "FR.f": 0.05, "HL.f": 0.0, "HR.f": 0.0, "neck.yw": 0.0,
                           "head.r": 0.0, "tail.inertia": 1.0, "ears.back": 0.0, "ears.out": 4.0,
                           "ears.turn": 0.0})),
    ]
    return keyed("bite_leap", L, keys)


def sniff():
    """Olfatea el suelo: baja el hocico despacio, lo pasea, avanza una mano con cuidado, las orejas al frente."""
    L = 3.6
    low = dict(EARS_ALERT, **{"body.f": 0.02, "body.z": -0.08, "body.p": -6.0, "neck.p": -34.0,
                              "head.p": -14.0, "tail.up": 30.0, "tail.curl": 30.0, "tail.wag": 6.0,
                              "tail.hz": 0.8})
    keys = [
        (0.0, STAND),
        (0.6, dict(low, **{"neck.yw": 8.0, "head.yw": 6.0})),
        (1.2, {"neck.yw": -4.0, "head.yw": -6.0, "body.f": 0.05, "FL.f": 0.08, "FL.z": 0.0}),
        (1.35, {}),
        (1.9, {"neck.yw": -14.0, "head.yw": -10.0, "head.r": 6.0}),
        (2.5, {"neck.yw": 2.0, "head.yw": 0.0, "head.r": 0.0, "neck.p": -28.0}),
        (3.1, dict(STAND, **{"body.f": 0.02, "FL.f": 0.08})),
        (L, dict(STAND, **{"body.f": 0.0, "FL.f": 0.08})),
    ]

    def step(t, c):
        u = (t - 0.9) / 0.4
        if 0.0 < u < 1.0:
            _add(c, "FL.z", 0.05 * bump(u, 0.4))
            _add(c, "FL.flex", 45.0 * bump(u, 0.35))
        down_k = smooth((t - 0.45) / 0.2) * (1.0 - smooth((t - 2.6) / 0.3))
        _add(c, "head.p", 1.5 * down_k * math.sin(2 * math.pi * 5.0 * t))
    return keyed("sniff", L, keys, layers=[step, _breath(0.35, 0.5), _ear_life(3, 0.8), _tail_life(3, 0.6),
                                           _ear_flick([2.2], "R", 0.6)])


# Agachada sobre las cuatro patas (para comer o acechar): el vientre casi en el suelo.
CROUCH = {"body.z": -0.3, "body.p": -3.0, "body.f": 0.04,
          "FL.f": -0.03, "FR.f": -0.03, "FL.flex": -30.0, "FR.flex": -30.0, "FL.out": 0.02, "FR.out": 0.02,
          "HL.f": 0.14, "HR.f": 0.14, "HL.flex": -40.0, "HR.flex": -40.0, "HL.out": 0.04, "HR.out": 0.04}


def eat():
    """Come del suelo agachada: la cabeza abajo, ladeada para masticar con las muelas, tira de la comida."""
    L = 3.0
    low = dict(CROUCH, **EARS_SOFT, **{"neck.p": -30.0, "head.p": -14.0, "tail.up": 45.0,
                                       "tail.side": -20.0, "tail.wrap": -60.0, "tail.curl": -15.0})
    keys = [
        (0.0, low),
        (0.6, {"neck.p": -26.0, "head.p": -6.0, "head.r": 16.0, "body.f": 0.02}),
        (0.9, {"neck.p": -30.0, "head.p": -14.0, "head.r": 10.0, "body.f": 0.04}),
        (1.8, {"neck.yw": 6.0, "head.r": 14.0}),
        (2.2, {"neck.p": -24.0, "head.p": -4.0, "head.r": -12.0, "neck.yw": 0.0, "body.f": 0.0}),
        (2.5, {"neck.p": -30.0, "head.p": -14.0, "head.r": 0.0, "body.f": 0.04}),
    ]

    def chew(t, c):
        _add(c, "jaw", 1.0 + 1.0 * math.sin(2 * math.pi * 3.5 * t))
        _add(c, "head.p", 1.2 * math.sin(2 * math.pi * 3.5 * t + 1.2))
    return keyed("eat", L, keys, loop=True, layers=[chew, _breath(0.33, 0.6, L), _tail_tip(1 / 3.0, 10.0, L),
                                                   _ear_life(5, 1.0, L), _tail_life(5, 0.6, L)])


# --- Saltos ---------------------------------------------------------------------------------------

AIR = {"FL.rel": 1.0, "FR.rel": 1.0, "HL.rel": 1.0, "HR.rel": 1.0}


def jump():
    """Salto: se agacha mirando arriba, se estira entera al empujar con las traseras, recoge en el aire y
    cae sobre las manos, suave."""
    L = 1.0
    keys = [
        (0.0, STAND),
        (0.2, dict(EARS_ALERT, **{"body.z": -0.18, "body.p": 6.0, "hips.p": -6.0, "neck.p": 8.0,
                                  "head.p": 6.0, "tail.up": 10.0, "HL.flex": -10.0, "HR.flex": -10.0})),
        (0.32, dict(AIR, **{"body.z": 0.08, "body.p": 26.0, "hips.p": 6.0, "FL.f": 0.3, "FR.f": 0.28,
                            "FL.z": 0.34, "FR.z": 0.36, "FL.flex": 15.0, "FR.flex": 20.0, "HL.f": -0.28,
                            "HR.f": -0.28, "HL.z": 0.0, "HR.z": 0.0, "HL.flex": 10.0, "HR.flex": 10.0,
                            "neck.p": 6.0, "tail.up": 0.0})),
        (0.52, {"body.p": 4.0, "hips.p": 0.0, "FL.f": 0.26, "FR.f": 0.24, "FL.z": 0.14, "FR.z": 0.16,
                "FL.flex": -5.0, "FR.flex": 0.0, "HL.f": 0.14, "HR.f": 0.14, "HL.z": 0.16, "HR.z": 0.16,
                "HL.flex": 60.0, "HR.flex": 60.0, "tail.up": 20.0}),
        (0.68, {"body.p": -10.0, "FL.f": 0.2, "FR.f": 0.18, "FL.z": 0.0, "FR.z": 0.0, "FL.flex": -8.0,
                "FR.flex": -5.0, "HL.f": 0.02, "HR.f": 0.02, "HL.z": 0.1, "HR.z": 0.1, "neck.p": -2.0}),
        (0.76, {"FL.rel": 0.0, "FR.rel": 0.0, "FL.f": 0.12, "FR.f": 0.11, "FL.flex": 0.0, "FR.flex": 0.0,
                "body.z": -0.14, "body.p": -8.0, "neck.p": -10.0}),
        (0.86, {"HL.rel": 0.0, "HR.rel": 0.0, "HL.f": 0.04, "HR.f": 0.04, "HL.z": 0.0, "HR.z": 0.0,
                "HL.flex": 0.0, "HR.flex": 0.0, "body.z": -0.08, "body.p": -2.0}),
        (L, dict(STAND, **{"FL.f": 0.04, "FR.f": 0.03, "HL.f": 0.0, "HR.f": 0.0, "ears.back": 0.0,
                           "ears.out": 4.0, "ears.turn": 0.0})),
    ]
    return keyed("jump", L, keys)


def fall_land():
    """En el aire (cae de algo): las manos estiradas hacia el suelo, el lomo algo arqueado, la cola de
    contrapeso; se queda así."""
    hang = dict(AIR, **{"body.p": -12.0, "loin.p": 4.0, "FL.f": 0.24, "FR.f": 0.22, "FL.z": 0.0,
                        "FR.z": 0.0, "FL.flex": -10.0, "FR.flex": -5.0, "HL.f": 0.06, "HR.f": 0.04,
                        "HL.z": 0.08, "HR.z": 0.1, "HL.flex": 30.0, "HR.flex": 30.0, "neck.p": 10.0,
                        "head.stab": 0.7, "head.ap": -14.0, "tail.up": 40.0, "tail.curl": 10.0,
                        "tail.inertia": 0.0, "ears.back": 20.0, "ears.out": 20.0})
    keys = [(0.0, STAND), (0.3, hang), (0.5, dict(hang, **{"FL.f": 0.26, "FR.f": 0.25}))]
    return keyed("fall_land", 0.5, keys)


# --- Agua -----------------------------------------------------------------------------------------

def _paddle(cycle, reach, lift, flex, kick, pitch, name, seconds):
    """Nada a disgusto: brazadas cortas y rápidas, la cabeza muy alta y las orejas aplastadas atrás."""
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
            c[leg + ".f"] = r * math.cos(th) + (0.06 if fore else -0.3)
            c[leg + ".z"] = hgt * math.sin(th) + (0.12 if fore else 0.26)
            c[leg + ".flex"] = (flex if fore else flex * 0.6) * max(0.0, math.sin(th + 0.6)) - 8.0
        c["body.r"] = 3.0 * math.sin(2 * math.pi * hz * t)
        c["neck.yw"] = 2.0 * math.sin(2 * math.pi * hz * t + 0.5)
    base = {"body.p": pitch, "body.z": 0.02, "hips.p": -4.0, "head.stab": 0.9, "head.ap": 14.0, "neck.p": 18.0,
            "tail.up": pitch * 0.8, "tail.curl": -4.0, "tail.wag": 8.0, "tail.hz": 1.2,
            "tail.inertia": 0.5, "ears.back": 45.0, "ears.out": 30.0, "ears.turn": 25.0}
    return keyed(name, seconds, [(0.0, base)], loop=True, layers=[stroke, _breath(0.6, 0.9, loop)])


def swim():
    return _paddle(0.45, 0.13, 0.1, 70.0, 0.7, 24.0, "swim", 0.9)


def swim_idle():
    return _paddle(0.75, 0.08, 0.06, 50.0, 0.5, 20.0, "swim_idle", 1.5)


# --- Sus cosas ------------------------------------------------------------------------------------

# La mano izquierda en la boca, sentada (relativa al pecho: con el cuerpo inclinado de la pose SIT).
PAW_AT_MOUTH = {"FL.rel": 1.0, "FL.piv": 0.0, "FL.f": 0.21, "FL.z": 0.5, "FL.out": -0.06, "FL.flex": 95.0}


def groom():
    """Se lava la cara: sentada, sube la mano, la lame (la lengua no se ve: el hocico la recorre) y se la
    pasa por la cara y por detrás de la oreja, dos veces; vuelve a apoyarla."""
    L = 6.5
    sit0 = _first(sit())
    up = dict(PAW_AT_MOUTH, **{"neck.p": -16.0, "head.stab": 0.0, "head.p": -14.0, "head.yw": 8.0,
                               "head.r": -6.0, "ears.out": 14.0, "ears.back": 8.0})
    keys = [
        (0.0, sit0),
        (0.5, up),
        (2.1, {}),
        # Se la pasa por la cara: la mano sube por el hocico hasta la oreja con la cabeza ladeada hacia ella.
        (2.45, {"FL.f": 0.27, "FL.z": 0.62, "FL.out": -0.02, "head.p": -26.0, "head.r": 22.0, "head.yw": 14.0,
                "neck.p": -18.0, "earL.back": 40.0, "earL.out": 20.0}),
        (2.8, {"FL.f": 0.17, "FL.z": 0.72, "FL.out": 0.06, "head.p": -34.0, "head.r": 30.0,
               "earL.back": 55.0}),
        (3.1, up),
        (3.6, {}),
        (3.95, {"FL.f": 0.27, "FL.z": 0.62, "FL.out": -0.02, "head.p": -26.0, "head.r": 22.0, "head.yw": 14.0,
                "neck.p": -18.0, "earL.back": 40.0, "earL.out": 20.0}),
        (4.3, {"FL.f": 0.17, "FL.z": 0.72, "FL.out": 0.06, "head.p": -34.0, "head.r": 30.0,
               "earL.back": 55.0}),
        (4.7, dict(up, **{"earL.back": 0.0, "earL.out": 0.0, "head.r": -6.0})),
        (5.6, dict(sit0, **{"FL.rel": 0.0, "FL.piv": 1.0, "head.stab": 0.8, "earL.back": 0.0,
                            "earL.out": 0.0})),
        (L, sit0),
    ]

    def lick(t, c):
        # Lametones: el hocico recorre la mano de abajo arriba, 3 por segundo, mientras la tiene en la boca.
        k = smooth((t - 0.6) / 0.2) * (1.0 - smooth((t - 2.05) / 0.15))
        k += smooth((t - 3.15) / 0.15) * (1.0 - smooth((t - 3.6) / 0.15))
        ph = (t * 3.0) % 1.0
        _add(c, "head.p", k * (7.0 * bump(ph, 0.6) - 3.0))
        _add(c, "jaw", k * 1.5 * bump(ph, 0.5))
    return keyed("groom", L, keys, layers=[lick, _breath(0.3, 0.6), _tail_tip(0.4, 8.0)])


def groom_flank():
    """Se lame el costado: sentada, gira el cuello hasta el hombro izquierdo y se lame a lametones largos."""
    L = 5.0
    sit0 = _first(sit())
    turned = {"neck.yw": 50.0, "neck.p": -18.0, "head.stab": 0.0, "head.yw": 34.0, "head.p": -20.0,
              "head.r": -14.0, "chest.yw": 18.0, "loin.yw": 10.0, "body.r": -4.0, "ears.out": 12.0,
              "ears.back": 10.0}
    keys = [
        (0.0, sit0),
        (0.7, turned),
        (4.0, {}),
        (4.6, dict(sit0, **{"head.stab": 0.8})),
        (L, sit0),
    ]

    def lick(t, c):
        k = smooth((t - 0.8) / 0.2) * (1.0 - smooth((t - 3.9) / 0.2))
        ph = (t * 1.8) % 1.0
        _add(c, "neck.p", k * (8.0 * bump(ph, 0.7) - 4.0))
        _add(c, "head.p", k * (6.0 * bump(ph, 0.7) - 3.0))
        _add(c, "jaw", k * 1.2 * bump(ph, 0.6))
    return keyed("groom_flank", L, keys, layers=[lick, _breath(0.3, 0.6), _tail_tip(0.5, 10.0)])


def stretch():
    """Se despereza: estira las manos muy por delante con el pecho al suelo y la grupa en alto (abre las
    manos), después echa el peso adelante y estira cada trasera hacia atrás."""
    L = 4.2
    bow = dict(EARS_SOFT, **{"body.f": -0.06, "body.z": -0.12, "body.p": -24.0, "chest.p": -8.0, "loin.p": -4.0,
                             "hips.p": -6.0, "neck.p": 14.0, "head.stab": 0.0, "head.p": 6.0,
                             "FL.f": 0.24, "FR.f": 0.26, "FL.flex": -30.0, "FR.flex": -30.0, "FL.out": 0.02,
                             "FR.out": 0.02, "HL.f": -0.04, "HR.f": -0.04, "tail.up": 70.0, "tail.curl": 10.0,
                             "tail.wag": 0.0, "jaw": 3.0})
    forward = dict(EARS_SOFT, **{"body.f": 0.16, "body.z": -0.04, "body.p": 6.0, "chest.p": 2.0, "loin.p": 4.0,
                                 "hips.p": 0.0, "neck.p": 2.0, "head.p": 4.0, "FL.f": 0.0, "FR.f": 0.0,
                                 "FL.flex": 0.0, "FR.flex": 0.0, "FL.out": 0.0, "FR.out": 0.0, "HL.f": 0.0,
                                 "HR.f": 0.0, "jaw": 0.0, "tail.up": 30.0, "tail.curl": 20.0})
    keys = [
        (0.0, STAND),
        (0.5, dict(bow, **{"FL.f": 0.14, "FR.f": 0.04, "body.p": -12.0})),
        (1.0, bow),
        (1.9, dict(bow, **{"FL.f": 0.27, "FR.f": 0.29, "FL.out": 0.05, "FR.out": 0.05, "body.z": -0.15,
                           "jaw": 5.0})),
        (2.4, forward),
        (2.65, {"HL.rel": 0.0, "HL.f": -0.27, "HL.z": 0.1, "HL.flex": -20.0, "body.r": -3.0}),
        (3.1, {"HL.f": -0.27, "HL.z": 0.04}),
        (3.3, {"HL.f": -0.02, "HL.z": 0.0, "HL.flex": 0.0, "HR.f": -0.26, "HR.z": 0.1, "HR.flex": -20.0,
               "body.r": 3.0}),
        (3.75, {"HR.f": -0.26, "HR.z": 0.04}),
        (L, dict(STAND, **{"body.r": 0.0, "HL.f": 0.0, "HR.f": 0.0, "HR.z": 0.0, "HR.flex": 0.0,
                           "head.stab": 0.0})),
    ]

    def hind_step(t, c):
        # Los pies se levantan un poco al irse atrás y al volver.
        for leg, t0 in (("HL", 2.4), ("HR", 3.1)):
            u = (t - t0) / 0.3
            if 0.0 < u < 1.0:
                _add(c, leg + ".z", 0.04 * bump(u, 0.5))
    return keyed("stretch", L, keys, layers=[hind_step, _breath(0.3, 0.8)])


def knead():
    """Amasa: de pie y algo agachada, empuja con una mano y con la otra, despacio, los ojos entornados
    (la cabeza baja), la cola alta y quieta."""
    L = 2.4
    base = dict(EARS_SOFT, **{"body.z": -0.08, "body.f": -0.02, "body.p": 2.0, "neck.p": -8.0,
                              "head.p": -6.0, "tail.up": 60.0, "tail.curl": 35.0, "tail.wag": 2.0,
                              "tail.hz": 0.8})
    keys = [(0.0, base)]

    def press(t, c):
        # Cada mano: se levanta (dobla), baja, empuja (los dedos abiertos: la mano se aplana) y la otra.
        for leg, phase in (("FL", 0.0), ("FR", 0.5)):
            u = (t / L * 2 - phase) % 1.0  # dos pasos por mano en el clip
            lift = bump(u / 0.45, 0.4) if u < 0.45 else 0.0
            pushk = bump((u - 0.45) / 0.4, 0.5) if 0.45 <= u < 0.85 else 0.0
            _add(c, leg + ".z", 0.06 * lift)
            _add(c, leg + ".flex", 55.0 * lift - 10.0 * pushk)
            _add(c, leg + ".f", 0.02 * lift)
            _add(c, "chest.r", (4.0 if leg == "FL" else -4.0) * lift)
            _add(c, "body.z", -0.01 * pushk)
    return keyed("knead", L, keys, loop=True, layers=[press, _breath(0.42, 0.7, L), _alive(17, 0.4, L),
                                                     _ear_life(17, 0.8, L), _tail_life(17, 0.5, L)])


# El ovillo: tumbada sobre el costado derecho, enroscada (la columna doblada hacia el vientre: estando de
# costado, eso es cabeceo, no guiñada), la cabeza entre las manos y la cola rodeándola hasta la nariz.
CURL = {
    "body.z": -0.54, "body.r": 72.0, "body.x": -0.04, "body.f": -0.02,
    "chest.p": -22.0, "loin.p": -14.0, "hips.p": 30.0,
    "neck.p": -38.0, "head.stab": 0.0, "head.p": -28.0, "head.r": -26.0, "neck.r": -10.0,
    "FL.rel": 1.0, "FR.rel": 1.0, "HL.rel": 1.0, "HR.rel": 1.0,
    "FL.f": -0.13, "FL.z": 0.42, "FL.flex": 110.0, "FL.out": -0.02,
    "FR.f": -0.09, "FR.z": 0.38, "FR.flex": 100.0, "FR.out": 0.0,
    "HL.f": 0.26, "HL.z": 0.32, "HL.flex": -30.0, "HL.out": 0.02,
    "HR.f": 0.3, "HR.z": 0.26, "HR.flex": -30.0, "HR.out": 0.0,
    "tail.up": -45.0, "tail.side": 0.0, "tail.wrap": 0.0, "tail.curl": -70.0, "tail.stiff": 1.5,
    "ears.back": 14.0, "ears.out": 18.0, "ears.turn": 10.0,
}


def curl():
    """Duerme hecha un ovillo: respira hondo y lento, alguna oreja se mueve y la punta de la cola tiembla."""
    L = 8.0
    return keyed("curl", L, [(0.0, CURL)], loop=True,
                 layers=[_breath(0.2, 1.6, L), _ear_flick([5.1], "L", 0.6), _ear_flick([1.7], "R", 0.4),
                         _tail_tip(1 / 8.0, 5.0, L), _ear_life(23, 0.4, L)])


def _place_turned(rig, leg, a, c, k=1.0):
    """La pata [leg] apoyada donde la deja el cuerpo girado [a] grados (guiñada) alrededor de su centro."""
    toe = rig.legs[leg]["toe"]
    side = rig.legs[leg]["side"]
    g = Matrix.Rotation(math.radians(a), 3, "Z") @ (toe - rig.pivot) + rig.pivot
    _add(c, leg + ".out", k * side * (g.x - toe.x))
    _add(c, leg + ".f", -k * (g.y - toe.y))
    _add(c, leg + ".yw", k * side * a)


def _feet_follow_yaw(rig):
    """Si el cuerpo se gira (body.yw, p. ej. para ponerse de lado), las patas apoyadas se van con él."""
    def layer(t, c):
        a = c.get("body.yw", 0.0)
        if abs(a) > 1e-4:
            for leg in LEGS:
                _place_turned(rig, leg, a, c, 1.0 - c.get(leg + ".rel", 0.0))
    return layer


def _turn_layer(rig, t0, t1, turns=1.0, steps=5):
    """Da [turns] vueltas sobre sí misma (a su izquierda) entre [t0] y [t1]: el cuerpo gira alrededor de
    su centro y cada pata pisa [steps] veces, en el orden del paso, en su sitio girado."""
    total = 360.0 * turns
    order = {"HL": 0.0, "FL": 0.25, "HR": 0.5, "FR": 0.75}

    def ang_at(t):
        return total * smooth((t - t0) / (t1 - t0))

    def layer(t, c):
        if t <= t0:
            return
        a = ang_at(min(t, t1))
        _add(c, "body.yw", a)
        span = (t1 - t0) / steps
        for leg in LEGS:
            # Cada pata pisa al final de cada uno de sus tramos (desfasados), con el ángulo de entonces.
            u = (t - t0) / span - order[leg] * 0.5
            k = math.floor(u)
            w = u - k
            a0 = ang_at(t0 + (k + order[leg] * 0.5) * span) if k >= 0 else 0.0
            a1 = ang_at(min(t1, t0 + (k + 1 + order[leg] * 0.5) * span))
            if t >= t1 + span:
                a0 = a1 = total
            swing = w < 0.55 and k >= 0 and t < t1 + span * 0.6
            aa = a0 + (a1 - a0) * (smooth(w / 0.55) if swing else 1.0) if k >= 0 else 0.0
            _place_turned(rig, leg, aa, c)
            if swing:
                _add(c, leg + ".z", 0.05 * bump(w / 0.55, 0.45))
                _add(c, leg + ".flex", 50.0 * bump(w / 0.55, 0.4))
    return layer


def circle_lie(rig):
    """Da una vuelta sobre sí misma mirando el sitio (la cabeza baja, olfateando) y se deja caer hecha un
    ovillo."""
    t_turn0, t_turn1 = 0.4, 2.6
    keys = [
        (0.0, STAND),
        (0.4, dict(EARS_SOFT, **{"neck.p": -22.0, "head.p": -10.0, "neck.yw": 14.0, "body.z": -0.05,
                                 "tail.up": 40.0})),
        (2.6, {"neck.yw": 10.0}),
        (2.9, {"neck.yw": 0.0, "body.z": -0.2, "HL.f": 0.1, "HR.f": 0.1, "HL.flex": -20.0, "HR.flex": -20.0,
               "FL.f": 0.0, "FR.f": 0.0}),
        (3.4, dict(LIE, **{"body.z": -0.47, "tail.up": 40.0, "tail.wrap": 0.0, "tail.side": 0.0})),
        (3.75, dict(LIE, **{"body.z": -0.5, "body.r": 30.0, "hips.r": 20.0, "neck.p": -10.0,
                            "tail.up": 10.0, "tail.curl": -30.0})),
        (4.2, dict(CURL, **{"neck.p": -20.0, "head.p": -16.0})),
        (4.8, _first(curl())),
    ]
    return keyed("circle_lie", 4.8, keys, layers=[_turn_layer(rig, t_turn0, t_turn1, 1.0, 5)])


def stalk():
    """Al acecho: agachada, la vista clavada al frente, menea el trasero dos veces (prepara el salto) y la
    punta de la cola se agita."""
    L = 2.4
    low = dict(CROUCH, **EARS_ALERT, **{"body.z": -0.4, "body.p": -5.0, "body.f": 0.06, "neck.p": 4.0,
                                        "head.stab": 0.9, "head.ap": -4.0, "tail.up": 30.0, "tail.curl": 0.0,
                                        "tail.wag": 10.0, "tail.hz": 3.0, "FL.f": 0.05, "FR.f": 0.05,
                                        "FL.flex": -40.0, "FR.flex": -40.0, "HL.f": 0.22, "HR.f": 0.22,
                                        "HL.flex": -46.0, "HR.flex": -46.0})
    keys = [(0.0, low)]

    def wiggle(t, c):
        # El meneo de la grupa: la cadera se balancea de lado a lado (y las traseras se cargan alternas).
        k = math.sin(2 * math.pi * (3 / L) * t)
        _add(c, "hips.yw", 7.0 * k)
        _add(c, "hips.r", 6.0 * k)
        _add(c, "body.x", 0.008 * k)
        _add(c, "HL.flex", 6.0 * max(0.0, k))
        _add(c, "HR.flex", 6.0 * max(0.0, -k))
    def track(t, c):
        # Los ojos siguen a la presa: la cabeza corrige a saltitos, el resto quieto.
        _add(c, "head.ayw", 3.0 * wobble(t, 31, 0.5, L))
        _add(c, "head.ap", 1.5 * wobble(t, 32, 0.4, L))
    return keyed("stalk", L, keys, loop=True, layers=[wiggle, track, _breath(0.6, 0.6, L)])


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
        growl(rig), bite(), bite_leap(), sniff(), eat(),
        jump(), fall_land(),
        swim(), swim_idle(),
        groom(), groom_flank(), stretch(), knead(), circle_lie(rig), curl(), stalk(),
    ]
