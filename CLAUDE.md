# Notas para el agente

## Motor: comprobar la versión en cada equipo

El juego usa un Godot 4.6 compilado con nuestro fork de Voxel Tools, y ese motor **no viene en este repo**:
al traer cambios aquí no se actualiza. El usuario trabaja en varios equipos (uno, el de Palamós).

**Versión que hace falta: commit `404d3fe7` del fork (22-12-2026).** Al empezar una sesión, comprueba:

    M=~/godot-build/godot_voxel; B=~/godot-build/godot/bin/godot.linuxbsd.editor.x86_64
    git -C "$M" merge-base --is-ancestor 404d3fe7 HEAD && echo "módulo al día" || echo "MÓDULO ANTIGUO"
    ls -l --time-style=long-iso "$B"

El ejecutable tiene que ser del 22-12-2026 a las 19:25 o posterior y, si en ese equipo el commit llegó con
un `pull`, posterior también a ese `pull` (`git -C "$M" reflog --date=iso | head`).

Si el módulo es antiguo, no está o el ejecutable es anterior, **avisa al usuario antes de nada: hay que
actualizar el motor también**. Las rutas pueden ser otras en ese equipo; si no lo encuentras, pregúntale.
Con un motor anterior el juego arranca, pero el terreno tarda ~30 s más y el jugador puede recibir el
control sin suelo y caer a través del planeta.

Para actualizarlo, con su permiso (unos 5-15 min con la CPU ocupada):

    git -C ~/godot-build/godot_voxel pull --ff-only    # rama mejoras-landnam
    ~/godot-build/godot_voxel/landnam/build.sh

- Compila con el editor y el juego cerrados, o en una copia del árbol de Godot (`GODOT_DIR=...`): enlazar
  sustituye el ejecutable en uso.
- Guarda antes el ejecutable anterior con otro nombre.
- Detalle, plantillas de exportación y medidas: `docs/engine_build.md`.

Al cambiar el fork, actualiza aquí el commit y la fecha en el mismo commit del juego que lo necesite.
