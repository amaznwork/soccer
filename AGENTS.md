# AGENTS.md — Reglas del Estudio (`amaznwork/soccer`)

Este documento define las normas obligatorias de ingeniería, arquitectura, dirección visual y control de calidad (QA) para el proyecto de fútbol 3D en tercera persona en **Godot 4.3**. Todo agente o desarrollador que trabaje en este repositorio debe cumplir estas reglas sin excepción.

---

## 1. Motor, Renderizador y Físicas

- **Versión del motor:** Godot **4.3** (`config_version=5`).
- **Renderizador:** `gl_compatibility` (`GL Compatibility`) para garantizar compatibilidad consistente entre dispositivos móviles, escritorios de gama media y renderizado/QA en la nube.
- **Física 3D de alta precisión:**
  - Tick de física fijo a **60 Hz** (`physics_ticks_per_second = 60`) o superior según validación, usando siempre amortiguación independiente del framerate (`v *= exp(-rate * delta)`).
  - Arquitectura preparada para migración limpia a **Godot Jolt**: evitar dependencias de comportamientos no documentados de GodotPhysics3D, usar colisionadores primitivos (`SphereShape3D`, `CapsuleShape3D`, `BoxShape3D`) en lugar de `ConcavePolygonShape3D` para objetos dinámicos y raycasts críticos, y encapsular toda fuerza personalizada (arrastre aerodinámico, efecto Magnus, fricción en césped) en módulos puros dentro de `src/physics/`.
- **Capas de física 3D (Physics Layers):**
  1. `World` (terreno, estadio, muros, límites)
  2. `Player` (cuerpo del jugador)
  3. `Ball` (balón)
  4. `GoalFrame` (postes y travesaño)
  5. `GoalNet` (malla/red de portería)
  6. `Trigger` (áreas de gol, zonas de detección aérea, sensores)

---

## 2. Estándar de Código (GDScript 100% Tipado Estáticamente)

El tipado estático es la principal barrera de compilación en GDScript. **No se permite código sin tipar.**

- **Declaraciones explícitas:** Toda variable, constante, parámetro de función y tipo de retorno debe declarar su tipo explícitamente (`var speed: float = 0.0`, `func compute_magnus(vel: Vector3, spin: Vector3) -> Vector3:`).
- **Tipado estricto en colecciones:** Usar arrays tipados (`Array[Vector3]`, `PackedVector3Array`) siempre que sea posible.
- **Evitar inferencia ambigua (`:=`):** No usar `:=` sobre expresiones que el parser no pueda tipar estáticamente (`load().instantiate()`, `abs()`, `clamp()`, `lerp()`, `min()`, `max()`, lecturas de `Dictionary` sin tipo). Usar anotación explícita o variantes tipadas (`absf`, `clampf`, `lerpf`, `mini`, `maxi`).
- **Señales tipadas y desacopladas:** Las capas de UI y VFX escuchan señales emitidas por `gameplay` o `physics`; nunca acceden ni mutan estado interno de física directamente.
- **Skills locales de referencia:** Consultar `.agents/skills/engine-guide/godot-gdscript.md` (trampas silenciosas de serialización `.tscn`, owners, `SurfaceTool`, captura headless) y `.agents/skills/asset-gen/SKILL.md` antes de generar escenas o assets.

---

## 3. Arquitectura Desacoplada y Balanceo Data-Driven

Separar estrictamente las responsabilidades por carpeta. Ningún módulo puede mezclar lógica de física con manipulación directa de nodos UI o cámara:

| Directorio | Responsabilidad estricta |
|---|---|
| `src/core/tuning/` | Clases `Resource` con `class_name` para parámetros ajustables (física del balón, movimiento del jugador, cámara, disparo). Sin lógica de nodos. |
| `src/physics/` | Ecuaciones y simuladores deterministas (aerodinámica, efecto Magnus 3D, integrador de trayectoria compartida, contacto balón-césped). |
| `src/gameplay/` | Controladores de jugador, estados de conducción (*dribbling*), carga de disparo, detección de remates aéreos, reglas de partido/gol. |
| `src/camera/` | Controlador de cámara en tercera persona (`SpringArm3D` suavizado, seguimiento predictivo, FOV dinámico, *FOV kick* y *screen shake*). |
| `src/ui/` | HUD, barra de potencia, barra vertical de elevación (`Height`), selector de punto de golpeo (*spin*), controles táctiles multitouch. Solo consume estado/señales. |
| `src/vfx/` | Partículas de césped, impacto de golpeo, estela (*ribbon/trail*) del balón, deformación/reacción visual de la red. |
| `resources/tuning/` | Instancias `.tres` de balanceo listas para editar en el Inspector sin tocar código. |
| `scenes/` | Escenas `.tscn` modulares (cancha, portería, jugador, balón, HUD, escena principal). |
| `assets/` | Únicamente archivos que el juego carga en runtime (`models/`, `materials/`, `audio/`). No guardar referencias ni borradores aquí. |
| `tests/qa/` | Escenas y scripts de QA automatizable por Sprint para validación física y visual. |

**Regla de ecuación única:** La predicción visual del arco amarillo 3D (`src/vfx/`) **debe** invocar la misma función matemática de integración que usa el balón real en `src/physics/`. Nunca duplicar constantes ni fórmulas en dos scripts distintos.

---

## 4. Estándar Visual y *Game Feel*

**Queda prohibido el aspecto plano de prototipo básico** (mallas grises sin luz, colores planos sin contraste ni profundidad, ausencia de feedback).

- **Estética objetivo:** Personajes y entorno estilizados tipo Roblox de alta calidad con iluminación y acabado cinematográfico de estadio.
- **Iluminación y entorno (`WorldEnvironment`):**
  - `Tonemap`: **ACES Filmic** con exposición y punto blanco calibrados.
  - `Glow`: sutil y controlado para reflejos de focos del estadio, estela de disparo cargado y arco predictivo.
  - Iluminación principal direccional (sol de atardecer o reflectores de estadio) con **sombras suaves** (`PCF`), más luz ambiental/hemisférica que evite sombras negras planas.
- **Materiales y legibilidad:** Césped con franjas de corte visibles, líneas nítidas, rugosidad y contraste claros entre jugador, balón y portería.
- **Feedback kinestésico (*Game Feel*):**
  - *FOV kick* breve y *screen shake* proporcional a la potencia del disparo.
  - Partículas de césped al esprintar, frenar bruscamente y patear.
  - Estela dinámica del balón activada por umbral de velocidad/efecto.
  - Respuesta visual de la red al impacto del balón.

---

## 5. Regla de Control de Calidad (QA) por Sprint

- **Escena de QA obligatoria:** Cada Sprint de gameplay debe entregar al menos una escena/script de prueba automatizable en `tests/qa/` (por ejemplo, `tests/qa/qa_sprint1_movement.gd`, `tests/qa/qa_sprint2_magnus.gd`).
- **Validación de código:** Todo script `.gd` nuevo o modificado debe pasar verificación de sintaxis y tipado sin errores (`godot --headless --check-only --script <archivo>.gd` cuando Godot esté disponible en el entorno).
- **Validación física y visual:** Las pruebas en `tests/qa/` deben poder ejecutarse de forma determinista (`--fixed-fps 30 --write-movie`) para generar capturas o video que verifiquen:
  - Ausencia de `SCRIPT ERROR` en consola.
  - Comportamiento físico esperado (trayectoria vs. predicción, colisiones sin *tunneling*, respuesta de cámara).
  - Calidad visual acorde al estándar del estudio (iluminación, sombras, legibilidad de UI).
