# Modelos 3D de personajes

Coloca aquí los archivos `.glb` / `.gltf` exportados de tus personajes. El proyecto
ya intenta cargarlos automáticamente al iniciar; si un archivo no está, se usa el
modelo procedural de respaldo y el juego sigue funcionando sin errores.

## Rutas estándar

| Personaje | Ruta |
| --- | --- |
| Steven | `res://assets/models/characters/steven.glb` |
| Garnet | `res://assets/models/characters/garnet.glb` |
| Amatista | `res://assets/models/characters/amethyst.glb` |
| Perla | `res://assets/models/characters/pearl.glb` |

## Notas

- Tras copiar un `.glb`, deja que Godot lo importe (puede hacer falta reiniciar el
  editor) para que `ResourceLoader.exists()` lo detecte.
- Los modelos deben mirar hacia **-Z** (convención del proyecto). Si el modelo
  exportado mira hacia +Z, gira el nodo `VisualRoot` 180° en el Inspector.
- Para ajustar tamaño u orientación sin tocar código:
  - Steven: nodo `Pivot/VisualRoot` → usa su `Scale` y `Rotation Degrees Y`
    (el script anima el hijo `MotionPivot`, así que nunca sobrescribe tus valores).
    En el script del jugador también están `Steven Model Path`,
    `Visual Lean Degrees` y el grupo `Salto Mario 64`.
  - Gemas: nodo `Gems/<personaje>/VisualRoot` → `Model Scale` y
    `Model Rotation Y Degrees`.
- Las animaciones se detectan sin distinguir mayúsculas: `Idle`, `Run`/`Walk`,
  `Jump`, `Fall` (también `idle`, `run`, `walk`, `jump`, `fall` y variantes).
