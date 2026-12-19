import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../hex_grid.dart';
import '../kit/ch_kit.dart';

/// Fondo plano de la app: un solo tono y, opcionalmente, la rejilla hexagonal.
class ChAmbient extends StatelessWidget {
  const ChAmbient({
    super.key,
    required this.palette,
    required this.child,
    this.grid = false,
    this.intensity = 1,
  });

  final CyberHexPalette palette;
  final Widget child;
  final bool grid;
  final double intensity;

  /// Fondo limpio: un tono base y un brillo muy suave del acento arriba.
  /// La rejilla hexagonal queda apagada por defecto: ruido justo detrás del
  /// texto y más trabajo de pintado en software.
  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: palette.background),
        if (grid) HexGridBackground(palette: palette),
        child,
      ],
    );
  }
}

/// Superficie base sólida: un tono, borde fino y sin sombra ni desenfoque.
class ChGlass extends StatelessWidget {
  const ChGlass({
    super.key,
    required this.child,
    this.radius = ChRadius.lg,
    this.padding = EdgeInsets.zero,
    this.blur = 18,
    this.tint,
    this.onTap,
    this.borderOpacity = 0.5,
    this.elevated = true,
    this.clip = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final Color? tint;
  final VoidCallback? onTap;
  final double borderOpacity;
  final bool elevated;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final base = tint ?? palette.surface;
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: base,
        border: Border.all(color: palette.border),
      ),
      child: Padding(padding: padding, child: child),
    );
    final content = clip
        ? ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: decorated,
          )
        : decorated;
    if (onTap == null) return content;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }
}

/// Cabecera editorial: ceja, titular grande y línea de contexto.
class ChEditorialHeader extends StatelessWidget {
  const ChEditorialHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.palette,
    this.subtitle,
    this.trailing,
    this.titleSize = 34,
    this.gradientTitle = false,
  });

  final String eyebrow;
  final String title;
  final CyberHexPalette palette;
  final String? subtitle;
  final Widget? trailing;
  final double titleSize;
  final bool gradientTitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          eyebrow.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: chEyebrow(palette, size: 9.5, color: palette.accent),
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: chTitle(
                  palette,
                  size: titleSize,
                  weight: FontWeight.w700,
                  letterSpacing: -0.8,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: ChSpace.md),
              trailing!,
            ],
          ],
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: palette.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// Armazón de una página de primer nivel: fondo plano, cabecera editorial y
/// cuerpo, con el ancho máximo opcional.
class ChPageScaffold extends StatelessWidget {
  const ChPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.eyebrow = 'CyberHex',
    this.subtitle,
    this.actions = const <Widget>[],
    this.leading,
    this.maxWidth,
    this.titleSize = 30,
  });

  final String title;
  final Widget body;
  final String eyebrow;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;
  final double? maxWidth;
  final double titleSize;

  @override
  Widget build(BuildContext context) {
    final palette = paletteOf(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pad = wide ? 28.0 : 16.0;
    final trailing = actions.isEmpty
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: actions);
    // Las pantallas hijas vuelven con la flecha de la cabecera; la pantalla
    // raíz (onboarding al arrancar) no puede volver y no la pinta.
    final back = leading ??
        (Navigator.of(context).canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Volver',
                onPressed: () => Navigator.of(context).pop(),
              )
            : null);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ChAmbient(
        palette: palette,
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (back != null) ...<Widget>[
                      back,
                      const SizedBox(width: ChSpace.md),
                    ],
                    Expanded(
                      child: ChEditorialHeader(
                        eyebrow: eyebrow,
                        title: title,
                        palette: palette,
                        subtitle: subtitle,
                        trailing: trailing,
                        titleSize: titleSize,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: maxWidth == null
                    ? body
                    : ChContent(maxWidth: maxWidth!, child: body),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
