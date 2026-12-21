# CyberHex — Design System

> **Fuente de verdad:** `lib/theme.dart` (tokens), `lib/ui/kit/ch_kit.dart`
> (componentes) y `lib/ui/design/ch_ambient.dart` (fondo y armazón).
> Este documento describe el sistema **implementado** y sustituye la propuesta
> generada el 2026-11-22 (rojo/ámbar, Poppins/Righteous), que ya no se usa.
>
> **Regla:** si existe `design-system/pages/[pantalla].md`, sus reglas
> prevalecen sobre este archivo.

---

**Proyecto:** CyberHex
**Actualizado:** 2026-12-21
**Base:** restyle Stitch, commit `227d890`

---

## Reglas globales

- Oscuro, plano y de alto contraste.
- **Prohibido:** degradados, sombras, transparencias y blur decorativos.
- Una sola familia tipográfica: **Manrope**.
- Acento turquesa reservado para acciones y estados activos.
- Radios 8/12/16/24/píldora; nada de esquinas mixtas dentro de un mismo bloque.
- Los mockups de Stitch son orientativos; la app solo muestra datos reales.

## Paleta

| Rol | Hex | Constante Dart |
|---|---|---|
| Fondo | `#0D1117` | `chBackground` |
| Superficie | `#161C24` | `chSurface` |
| Superficie alta | `#262A31` | `chSurfaceHigh` |
| Primario | `#003730` | `chPrimary` |
| Secundario | `#9FD0C6` | `chSecondary` |
| Acento | `#5EEAD4` | `chAccent` |
| Sobre acento | `#0D1117` | `chOnAccent` |
| Texto | `#F0F6FC` | `chForeground` |
| Texto apagado | `#8B949E` | `chMuted` |
| Borde | `#262F3D` | `chBorder` |
| Error | `#FFB4AB` | `chError` |

Uso:

- Fondo de pantalla: `palette.background`.
- Tarjetas y hojas: `palette.surface` con borde `palette.border`.
- Controles secundarios y chips: `palette.surfaceHigh`.
- Texto principal: `palette.foreground`; secundario: `palette.muted`.
- Acción primaria: `palette.accent` con `palette.onAccent`.

## Tipografía

| Estilo | Fuente | Peso | Uso |
|---|---|---|---|
| `chDisplay` | Manrope | 700 | Títulos grandes, cifras |
| `chTitle` | Manrope | 600/700 | Títulos de tarjeta y fila |
| `chEyebrow` | Manrope | 600, tracking 1.2 | Etiquetas de sección en mayúsculas |
| `chMono` | monoespaciada | 400/500 | URL, versión, tiempos |

- `ThemeData.fontFamily = 'Manrope'`.
- Pesos disponibles: 400, 500, 600 y 700 (`assets/fonts/Manrope-*.ttf`).
- Sin Poppins ni Righteous.

## Espaciado

`ChSpace` (valores reales en `lib/ui/kit/ch_kit.dart`):

| Token | Valor |
|---|---|
| `ChSpace.xxs` | 2 |
| `ChSpace.xs` | 4 |
| `ChSpace.sm` | 8 |
| `ChSpace.md` | 12 |
| `ChSpace.lg` | 18 |
| `ChSpace.xl` | 26 |
| `ChSpace.xxl` | 38 |

## Radios

`ChRadius`:

| Token | Valor | Uso |
|---|---|---|
| `sm` | 8 | Carátulas, chips pequeños |
| `md` | 12 | Filas, botones |
| `lg` | 16 | Tarjetas |
| `xl` | 24 | Hojas y contenedores grandes |
| `pill` | 999 | Botones de acción y chips de estado |

## Componentes

### Superficie (`ChSurface`)

```dart
ChSurface(
  radius: ChRadius.lg,
  padding: const EdgeInsets.all(ChSpace.md),
  child: Column(children: [...]),
)
```

- Fondo `palette.surface`, borde de 1 px `palette.border`, sin sombra.
- Envuelve el contenido en `Material(type: MaterialType.transparency)` para que
  los `ListTile` conserven su splash.
- Con `onTap`, usa `Ink` + `InkWell` con el mismo radio.

### Pulsable (`ChPressable`)

- Escala 0.97 al pulsar y 1.012 al pasar el ratón (120 ms, `easeOut`).
- Respeta `MediaQuery.disableAnimationsOf` (movimiento reducido).
- Cursor de mano y `Semantics(button: true)`.

### Botón de reproducción (`ChPlayButton`)

- Círculo `palette.accent` con icono `palette.onAccent`; 72 px por defecto.
- Estado ocupado: `CircularProgressIndicator` de 2.5 px.
- Sin glow ni sombra.

### Carátula (`ChCoverThumb`)

- Cuadrada, radio 8, sin recorte hexagonal.
- Tamaño típico de fila: 48 px; en historial, 36 px.

### Filas y tarjetas

- Fila de pista: 64 px de alto, carátula de 48 px, título `chTitle`, subtítulo
  `palette.muted`.
- Tarjeta de servidor/emisora: icono de acento, nombre, URL monoespaciada
  truncada, chip de tipo y menú.
- Secciones de ajustes: una `ChSurface` por bloque, con separadores de 1 px.

### Cabeceras

- `ChPageScaffold`: flecha atrás automática cuando `Navigator.canPop()` y no se
  pasa `leading`; título grande y acciones en píldora.
- `ChEditorialHeader` para cabeceras editoriales.
- `ChSectionHeader` para secciones internas.

### Hojas y diálogos

- `showModalBottomSheet` con `showDragHandle: true`, fondo `palette.surface`,
  radio superior `ChRadius.xl`.
- Diálogos con `palette.surface`, borde y sin sombra.
- `ChSheetHeader` para el título de la hoja.

## Patrones de pantalla

- **Hija:** flecha atrás + título grande + acción primaria en píldora.
- **Lista:** tarjetas sólidas separadas por 8 px; sin divisores dentro de la
  tarjeta salvo `ChHairline`.
- **Ajustes:** secciones con `_Section` + tarjeta; controles densos.
- **Estados vacíos:** `ChEmptyState` con icono, texto y acción opcional.
- **Ancho:** `wide = width >= 900 && width > height`; contenido centrado con
  `ChContent` en escritorio.

## Movimiento

- 120–200 ms, `Curves.easeOut`; sin rebotes decorativos.
- Respetar `MediaQuery.disableAnimationsOf`.
- El vinilo del tocadiscos conserva un `SweepGradient` para simular los surcos;
  es la única excepción a la regla de degradados.

## Accesibilidad

- Contraste mínimo 4.5:1 para texto y 3:1 para elementos grandes.
- Todo control pulsable con `Semantics`/tooltip y cursor de mano.
- Objetivos táctiles de al menos 48×48 px.
- No usar emojis como iconos; usar `Icons` de Material.
- No ocultar acciones solo en hover.

## Anti-patrones

- ❌ Degradados, sombras, `BackdropFilter` o transparencias decorativas.
- ❌ Mezclar Poppins/Righteous con Manrope.
- ❌ Esquinas de 4 px o menores en tarjetas.
- ❌ Texto gris claro sobre superficie clara o acento sobre fondo claro.
- ❌ Botones sin estado deshabilitado visible.
- ❌ Colores fuera de la paleta (usar `palette.*`).

## Checklist antes de entregar UI

- [ ] Solo tokens de `palette` y estilos `ch*`.
- [ ] Sin degradados, sombras ni blur nuevos.
- [ ] Manrope en todo el texto.
- [ ] Radios de la escala 8/12/16/24/píldora.
- [ ] Flecha atrás en páginas hijas.
- [ ] Acción primaria en píldora turquesa.
- [ ] Contraste y objetivos táctiles revisados.
- [ ] Movimiento reducido respetado.
- [ ] `flutter analyze` sin errores nuevos.
