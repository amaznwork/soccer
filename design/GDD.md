# Documento de Diseño Técnico (GDD) — Proyecto Fútbol 3D (`amaznwork/soccer`)

## 1. Visión General

- **Género:** Fútbol 3D arcade-técnico en tercera persona.
- **Dirección artística:** Estética estilizada tipo Roblox (proporciones limpias, siluetas legibles, materiales vibrantes) elevada con iluminación cinematográfica de estadio (`WorldEnvironment` con ACES Filmic, sombras suaves, glow sutil y partículas reactivas).
- **Plataformas objetivo:** PC (teclado/ratón) y dispositivos móviles (controles táctiles multitouch) sobre **Godot 4.3 (`gl_compatibility`)**.
- **Pilar de experiencia:** Control inmediato y satisfactorio del balón (*dribbling* fluido) combinado con una mecánica de disparo profunda, expresiva y legible mediante física real (efecto Magnus 3D) y predicción exacta de trayectoria.

---

## 2. Especificación Técnica de las 5 Mecánicas Núcleo

### Mecánica 1: Movimiento 3D en Tercera Persona y Cámara Dinámica

- **Locomoción del jugador (`src/gameplay/`, `CharacterBody3D`):**
  - Movimiento relativo a la orientación horizontal (*yaw*) de la cámara, calculado desde el vector de entrada (`move_forward`, `move_back`, `move_left`, `move_right` o joystick virtual).
  - Dos regímenes de velocidad configurados en `PlayerMovementConfig`: velocidad base y `sprint`, con aceleración, desaceleración y velocidad de giro (*turn rate*) independientes y amortiguadas exponencialmente (`1.0 - exp(-rate * delta)`).
  - Giro suave del modelo visual hacia la dirección de desplazamiento (o hacia la dirección de apuntado cuando se carga un disparo).
- **Cámara dinámica (`src/camera/`):**
  - Rig jerárquico: `CameraPivot` (sigue al jugador con amortiguación exponencial en posición y *look-ahead* leve según velocidad) → `SpringArm3D` (colisión contra capa `World`, longitud y altura configurables) → `Camera3D`.
  - **FOV dinámico:** interpola suavemente entre `base_fov` (reposo/trote), `sprint_fov` (carrera) y un pulso breve de *FOV kick* al liberar disparos de alta potencia.
  - **Screen shake:** desplazamiento/rotación procedural con decaimiento exponencial disparado por señales de impacto (disparo potente, poste, volea).

### Mecánica 2: Conducción (*Dribbling*) Física con Atracción Magnética Suave

- **Objetivo:** Que el balón se sienta como un cuerpo físico real (`RigidBody3D` en capa `Ball`), pero sin la frustración de perderlo al girar bruscamente o correr.
- **Punto objetivo (*Dribble Anchor*):** Posición dinámica delante del pie dominante del jugador (`player_pos + forward * anchor_distance + right * lateral_offset`), proyectada sobre el plano del césped.
- **Atracción magnética suave (`src/gameplay/` + `src/physics/`):**
  - Activa cuando el jugador está en estado de conducción y la distancia entre el balón y el *Dribble Anchor* está dentro de `dribble_capture_radius` (y la altura del balón es menor al umbral de suelo).
  - Aplica una fuerza tipo resorte-amortiguador (*spring-damper*) acotada por `dribble_max_force`:
    $$\mathbf{F}_{\text{dribble}} = k_p (\mathbf{p}_{\text{anchor}} - \mathbf{p}_{\text{ball}}) - k_d (\mathbf{v}_{\text{ball}} - \mathbf{v}_{\text{player}})$$
  - Aplica rotación visual/física coherente con la rodadura ($\boldsymbol{\omega} = \frac{\mathbf{n}_{\text{ground}} \times \mathbf{v}_{\text{ball}}}{R}$) para que el balón gire naturalmente al conducir.
  - Al cambiar de dirección bruscamente, el resorte amortigua el desfase sin teletransportar el balón, permitiendo recortes fluidos y responsivos.
  - Se desactiva inmediatamente durante una ventana de enfriamiento (*cooldown*) tras disparar para no frenar la salida del tiro.

### Mecánica 3: Sistema de Disparo Avanzado, Efecto Magnus 3D y Arco Predictivo

- **Entradas de disparo:**
  1. **Carga de potencia (`0%–100%`):** Mantener `shoot_charge` (clic izquierdo o botón táctil de disparo) incrementa `power_ratio` de `0.0` a `1.0` según `shot_charge_time` en `PlayerMovementConfig`. Al soltar se ejecuta el golpeo.
  2. **Barra vertical de elevación (`Height`, `0.0–1.0`):** Controlada con `height_up` / `height_down` (rueda del ratón, teclas dedicadas o deslizador vertical táctil). Mapea al ángulo de lanzamiento vertical ($\theta \in [\theta_{\min}, \theta_{\max}]$).
  3. **Selector inferior de punto de golpeo (*Strike Point*, `Vector2` normalizado en disco unitario):** Controlado con `spin_left` / `spin_right` (o arrastre/pad táctil inferior).
     - Desplazamiento horizontal ($s_x \in [-1, 1]$) → genera *sidespin* alrededor del eje vertical ($\omega_y$), produciendo comba lateral izquierda/derecha.
     - Desplazamiento vertical ($s_y \in [-1, 1]$) → genera *topspin* (caída rápida) o *backspin* (efecto flotado) alrededor del eje lateral de disparo.
- **Ecuación física del balón en vuelo (`src/physics/`):**
  La aceleración total en cada paso fijo $\Delta t$ se calcula en una función pura compartida (`BallAerodynamics.compute_acceleration(vel, spin, config)`):
  $$\mathbf{a} = \mathbf{g} - \frac{c_d}{m} \|\mathbf{v}\| \mathbf{v} + \frac{c_M}{m} (\boldsymbol{\omega} \times \mathbf{v})$$
  Donde:
  - $\mathbf{g}$ es la gravedad (`(0, -9.81, 0)`).
  - $c_d$ es el coeficiente de arrastre aerodinámico (`air_drag_coefficient`).
  - $c_M$ es el coeficiente de efecto Magnus (`magnus_coefficient`).
  - $\boldsymbol{\omega}$ es la velocidad angular del balón (limitada por `max_angular_speed` y con decaimiento aerodinámico exponencial `spin_decay_rate`).
- **Arco de trayectoria amarillo predictivo en 3D (`src/vfx/`):**
  - Mientras `shoot_charge` está activo (o en modo apuntado), se simula hacia adelante un número fijo de pasos (ej. 45–60 pasos con $\Delta t = 1/60\,\text{s}$) usando **exactamente la misma función** `BallAerodynamics.step_simulation(...)` que aplica el `RigidBody3D` del balón.
  - Se renderiza como una cinta/tubo o secuencia de marcadores 3D en amarillo brillante emisivo con desvanecimiento por distancia, deteniéndose al intersectar `World` o `GoalFrame`/`GoalNet` mediante `PhysicsRayQueryParameters3D` por tramo.

### Mecánica 4: Remates Aéreos Contextuales (`AnimationTree`)

- **Detección contextual (`src/gameplay/`):**
  - Un volumen/consulta de proximidad alrededor del jugador evalúa si el balón está en el aire dentro de un radio alcanzable y a una altura relativa $h = y_{\text{ball}} - y_{\text{player}}$:
    - $h < 0.45\,\text{m}$: disparo raso / estándar en suelo.
    - $0.45\,\text{m} \le h < 1.25\,\text{m}$: **Volea / media volea**.
    - $h \ge 1.25\,\text{m}$ (y balón ligeramente por detrás o sobre el eje del jugador): **Chilena / tijera**.
- **Ejecución con `AnimationTree`:**
  - `AnimationNodeStateMachine` con estados `Locomotion` (BlendSpace2D), `KickGround`, `KickVolley` y `KickBicycle`.
  - Cuando el jugador pulsa `aerial_action` o suelta `shoot_charge` con el balón en zona aérea, se dispara la transición correspondiente en el `AnimationTree` y se alinea suavemente el *timing* de contacto (mediante ventana de *hit frame* o atracción breve de sincronización) para que el golpeo coincida visualmente con el pie.

### Mecánica 5: Controles Híbridos (PC + Móvil Multitouch) y *Game Feel*

- **Abstracción de entrada (`src/gameplay/` + `src/ui/`):**
  - Un proveedor unificado (`InputState`) consume tanto acciones de Godot `Input` (teclado/ratón) como eventos de UI táctil multitouch (`InputEventScreenTouch` / `InputEventScreenDrag`), sin condicionales dispersos en la física.
  - **PC:** WASD (movimiento), Shift (sprint), ratón (cámara), clic izquierdo (cargar/soltar disparo), rueda / Q-E o R-F (elevación `Height` y efecto `Spin`), Espacio (acción aérea).
  - **Móvil (Multitouch simultáneo):** Joystick virtual izquierdo (movimiento + umbral exterior de sprint), zona de arrastre derecha (rotación de cámara), botón de disparo con carga progresiva, control vertical lateral de `Height`, selector inferior táctil de punto de golpeo (*spin*), y botón contextual de remate aéreo (visible/resaltado cuando el balón entra en altura aérea).
- ***Game Feel* (`src/vfx/` + `src/camera/`):**
  - **Partículas de césped:** `GPUParticles3D` ligeras compatibles con `gl_compatibility` al arrancar sprint, frenar y patear.
  - **Estela del balón:** malla procedural de cinta (*trail*) que cambia de opacidad/color según potencia y magnitud de efecto Magnus.
  - **Reacción visual de la red:** shader de vértices (o deformación por impulso localizado en el punto de impacto) que ondula la malla de la portería al recibir un gol, acompañado de efecto sonoro y pulso de cámara.

---

## 3. Roadmap de Sprints (1 a 4) y Criterios de Aceptación

### Sprint 1 — Estadio Base, Jugador, Cámara Dinámica y Conducción (*Dribbling*)
- **Alcance:**
  - Escena de cancha y porterías con iluminación de estadio, `WorldEnvironment` (ACES Filmic, glow sutil, sombras suaves) y colisionadores por capas (`World`, `GoalFrame`, `GoalNet`, `Trigger`).
  - Jugador estilizado 3D con locomoción suave (`PlayerMovementConfig`), cámara `SpringArm3D` + FOV dinámico.
  - Balón `RigidBody3D` (`BallPhysicsConfig`) con conducción magnética suave y rodadura realista.
- **Criterios de aceptación:**
  - El jugador corre, gira 180° y esprinta manteniendo el balón pegado al pie sin teletransportes ni bloqueos.
  - La cámara no atraviesa muros ni gradas y varía el FOV suavemente al esprintar.
  - Escena QA `tests/qa/qa_sprint1_dribble.gd` genera capturas/video verificando iluminación cinematográfica y conducción continua sin `SCRIPT ERROR`.

### Sprint 2 — Sistema de Disparo Avanzado, Efecto Magnus 3D y Arco Predictivo
- **Alcance:**
  - Módulo puro `src/physics/ball_aerodynamics.gd` con arrastre y efecto Magnus 3D.
  - Carga de potencia (`0%–100%`), barra de elevación (`Height`) y selector de punto de golpeo (*spin*).
  - Arco amarillo 3D predictivo calculado con la misma ecuación de vuelo y cortado por colisión.
  - HUD funcional para potencia, elevación y punto de golpeo.
- **Criterios de aceptación:**
  - Disparos con comba izquierda/derecha y topspin/backspin siguen el arco amarillo predictivo con un error menor al 5% en el punto de impacto.
  - No existe *tunneling* del balón a través de postes, travesaño o césped a potencia 100%.
  - Escena QA `tests/qa/qa_sprint2_magnus.gd` compara visualmente el arco predictivo contra la trayectoria real del balón en múltiples ángulos y niveles de efecto.

### Sprint 3 — Remates Aéreos Contextuales (`AnimationTree`) y *Game Feel* Cinematográfico
- **Alcance:**
  - Detección contextual de altura de balón y máquina de estados en `AnimationTree` (suelo, volea, chilena).
  - Partículas de césped, estela dinámica del balón, *FOV kick*, *screen shake* y reacción visual por shader/impulso en la red al anotar gol.
  - Sonido base de golpeo, bote, poste y red.
- **Criterios de aceptación:**
  - Al lanzar el balón al aire y activar remate, se dispara correctamente volea o chilena según umbral de altura y el balón sale impulsado en sincronía.
  - Al anotar un gol, la red se deforma visualmente en el punto de impacto y se activa el feedback de cámara/VFX.
  - Escena QA `tests/qa/qa_sprint3_aerial_vfx.gd` captura volea, chilena y gol con reacción de red sin `SCRIPT ERROR`.

### Sprint 4 — Controles Híbridos Multitouch, Pulido Móvil y Optimización `gl_compatibility`
- **Alcance:**
  - Capa unificada de entrada híbrida PC + móvil multitouch (joystick virtual, cámara táctil, disparo + `Height` + selector de *spin* + botón contextual aéreo).
  - Ajuste de rendimiento y legibilidad para `gl_compatibility` (presupuesto de draw calls, sombras, escalado de UI en resoluciones verticales/horizontales).
  - Modo de práctica/desafío completo (tiros libres con barrera o objetivos en la portería) listo para jugar.
- **Criterios de aceptación:**
  - Todas las acciones núcleo son operables simultáneamente con entrada táctil multitouch (mover + girar cámara + ajustar efecto/altura + disparar) y con teclado/ratón.
  - Rendimiento estable (objetivo 60 FPS en escritorio / 30–60 FPS estables en móvil) sin errores ni fugas en headless.
  - Escena QA `tests/qa/qa_sprint4_e2e.gd` ejecuta un recorrido completo de gameplay (conducción → centro/elevación → disparo con comba → gol) y valida HUD y físicas.
