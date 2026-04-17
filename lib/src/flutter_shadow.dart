import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

FragmentProgram? _cachedProgram;
const String _shadowShaderAssetKey =
    'packages/flutter_shadow/shaders/shadow.frag';

/// The number of floats used to encode one shadow layer's geometric params.
@visibleForTesting
const int shadowShaderLayerFloatCount = 4;

/// The number of floats used to encode one shadow layer's premultiplied color.
@visibleForTesting
const int shadowShaderColorFloatCount = 4;

/// Packs [shadows] directly into flat shader uniform buffers.
///
/// The method writes at most [maxShadowLayers] entries, zero-fills all unused
/// slots, and returns the number of shadow layers that should be rendered.
@visibleForTesting
int writeShadowUniformBuffers({
  required Iterable<Shadow> shadows,
  required List<double> params,
  required List<double> colors,
  int maxShadowLayers = ShadowImage.maxShaderLayers,
}) {
  final int requiredParamsLength =
      maxShadowLayers * shadowShaderLayerFloatCount;
  final int requiredColorsLength =
      maxShadowLayers * shadowShaderColorFloatCount;
  if (params.length < requiredParamsLength) {
    throw ArgumentError.value(
      params.length,
      'params.length',
      'Expected at least $requiredParamsLength float slots.',
    );
  }
  if (colors.length < requiredColorsLength) {
    throw ArgumentError.value(
      colors.length,
      'colors.length',
      'Expected at least $requiredColorsLength float slots.',
    );
  }

  params.fillRange(0, requiredParamsLength, 0);
  colors.fillRange(0, requiredColorsLength, 0);

  int shadowCount = 0;
  for (final Shadow shadow in shadows) {
    if (shadowCount >= maxShadowLayers) {
      break;
    }

    final int paramStart = shadowCount * shadowShaderLayerFloatCount;
    final int colorStart = shadowCount * shadowShaderColorFloatCount;

    final double offsetX = _finiteOrZero(shadow.offset.dx);
    final double offsetY = _finiteOrZero(shadow.offset.dy);
    final double blur = math.max(0, _finiteOrZero(shadow.blur));
    final double spread = _finiteOrZero(shadow.spread);
    final double alpha = shadow.color.a;

    params[paramStart + 0] = offsetX;
    params[paramStart + 1] = offsetY;
    params[paramStart + 2] = blur;
    params[paramStart + 3] = spread;

    colors[colorStart + 0] = shadow.color.r * alpha;
    colors[colorStart + 1] = shadow.color.g * alpha;
    colors[colorStart + 2] = shadow.color.b * alpha;
    colors[colorStart + 3] = alpha;

    shadowCount += 1;
  }

  return shadowCount;
}

/// Loads the package-scoped fragment shader asset used by [ShadowImage].
@visibleForTesting
Future<FragmentProgram> loadShadowFragmentProgram() async {
  return FragmentProgram.fromAsset(_shadowShaderAssetKey);
}

/// Describes a single shadow layer painted by [ShadowImage].
///
/// All distances are expressed in logical pixels in the fitted image space.
@immutable
class Shadow {
  /// Creates a shadow configuration for [ShadowImage].
  const Shadow({
    this.offset = Offset.zero,
    this.blur = 0,
    this.spread = 0,
    this.color = const Color(0x33000000),
  });

  /// Moves the shadow relative to the fitted image content.
  final Offset offset;

  /// Controls how soft the shadow edges appear.
  final double blur;

  /// Expands or contracts the source alpha mask before blur is applied.
  ///
  /// Positive values grow the mask. Negative values shrink it, similar to CSS
  /// spread radius behavior.
  final double spread;

  /// Tints the shadow.
  final Color color;

  @override
  bool operator ==(Object other) {
    return other is Shadow &&
        other.offset == offset &&
        other.blur == blur &&
        other.spread == spread &&
        other.color == color;
  }

  @override
  int get hashCode => Object.hash(offset, blur, spread, color);
}

/// Paints an [image] with up to [maxShaderLayers] shader-based shadow layers.
///
/// The shadow silhouette is derived from the resolved image alpha channel, so
/// images with transparent backgrounds produce the most natural results.
/// Opaque rectangular images will produce rectangular shadows. Each shadow
/// layer applies spread before blur, then composites in list order with the
/// first entry painted on top, matching CSS `box-shadow`.
class ShadowImage extends StatefulWidget {
  /// The maximum number of shadow layers rendered in a single shader pass.
  static const int maxShaderLayers = 8;

  /// Creates a widget that renders [image] and its shadow layers.
  ///
  /// When [shadowPadding] is omitted, the widget estimates extra paint space
  /// from [shadows] and [blurExtentFactor] to reduce clipping.
  const ShadowImage(
    this.image, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.shadows = const <Shadow>[],
    this.shadowOnly = false,
    this.shadowPadding,
    this.blurExtentFactor = 2.5,
  });

  /// The image whose alpha mask defines the visible content and shadow shape.
  final ImageProvider image;

  /// The target width of the widget before shadow overflow is applied.
  final double? width;

  /// The target height of the widget before shadow overflow is applied.
  final double? height;

  /// How the resolved image should be inscribed into the widget's box.
  final BoxFit fit;

  /// How the fitted image should be aligned inside the widget's box.
  final Alignment alignment;

  /// The shadow layers to render.
  ///
  /// The shader supports up to [maxShaderLayers] layers in a single pass, so
  /// only the first [maxShaderLayers] entries are painted. Shadows are
  /// composited in list order, with the first entry rendered on top.
  final List<Shadow> shadows;

  /// Whether to paint only the shadow output and omit the source image.
  final bool shadowOnly;

  /// Explicit padding reserved for shadows around the fitted image.
  ///
  /// Provide this when you need deterministic shadow extents instead of the
  /// automatic estimate.
  final EdgeInsets? shadowPadding;

  /// Multiplier used to estimate padding from [Shadow.blur].
  ///
  /// Larger values reduce the chance of clipping when [shadowPadding] is null,
  /// at the cost of painting into a larger off-image area.
  final double blurExtentFactor;

  @override
  State<ShadowImage> createState() => _ShadowImageState();
}

class _ShadowImageState extends State<ShadowImage> {
  _ShadowShaderBindings? _shaderBindings;

  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  ImageStreamListener? _imageStreamListener;
  Object? _imageError;
  bool _didResolveImage = false;

  @override
  void initState() {
    super.initState();
    _loadShader();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didResolveImage) {
      _didResolveImage = true;
      _resolveImage();
    }
  }

  @override
  void didUpdateWidget(covariant ShadowImage oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.image != widget.image ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height) {
      _resolveImage();
    }
  }

  @override
  void dispose() {
    _stopListeningToImageStream();
    _imageInfo?.dispose();
    super.dispose();
  }

  Future<void> _loadShader() async {
    _cachedProgram ??= await loadShadowFragmentProgram();
    if (!mounted) return;

    setState(() {
      // Cache only the compiled program. Each widget instance needs its own
      // shader so uniforms do not leak across paints.
      _shaderBindings = _ShadowShaderBindings(_cachedProgram!.fragmentShader());
    });
  }

  void _resolveImage() {
    final ImageStream newStream = widget.image.resolve(
      createLocalImageConfiguration(
        context,
        size: widget.width != null && widget.height != null
            ? Size(widget.width!, widget.height!)
            : null,
      ),
    );

    if (_imageStream?.key == newStream.key) {
      return;
    }

    _stopListeningToImageStream();
    _imageStream = newStream;

    _imageStreamListener = ImageStreamListener(
      _handleImageFrame,
      onError: _handleImageError,
    );

    _imageStream!.addListener(_imageStreamListener!);
  }

  void _stopListeningToImageStream() {
    final ImageStream? stream = _imageStream;
    final ImageStreamListener? listener = _imageStreamListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  void _handleImageFrame(ImageInfo imageInfo, bool synchronousCall) {
    final ImageInfo? old = _imageInfo;
    _imageInfo = imageInfo;
    _imageError = null;

    old?.dispose();

    if (mounted) {
      setState(() {});
    }
  }

  void _handleImageError(Object error, StackTrace? stackTrace) {
    _imageError = error;
    _imageInfo?.dispose();
    _imageInfo = null;

    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final _ShadowShaderBindings? shaderBindings = _shaderBindings;
    final ImageInfo? imageInfo = _imageInfo;

    if (_imageError != null) {
      return SizedBox(width: widget.width, height: widget.height);
    }

    if (shaderBindings == null || imageInfo == null) {
      return SizedBox(width: widget.width, height: widget.height);
    }

    final ui.Image image = imageInfo.image;
    final Size imageSize = Size(
      image.width.toDouble(),
      image.height.toDouble(),
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size boxSize = _resolveBoxSize(
          constraints: constraints,
          imageSize: imageSize,
          width: widget.width,
          height: widget.height,
        );

        final FittedSizes fitted = applyBoxFit(widget.fit, imageSize, boxSize);
        final Size drawSize = fitted.destination;

        final Rect contentRect = widget.alignment.inscribe(
          drawSize,
          Offset.zero & boxSize,
        );

        final List<Shadow> effectiveShadows = _resolveEffectiveShadows(
          widget.shadows,
        );
        final EdgeInsets rawPadding =
            widget.shadowPadding ??
            _resolveShadowPadding(
              effectiveShadows,
              blurExtentFactor: widget.blurExtentFactor,
            );

        // Use symmetric padding so the image content stays visually anchored
        // even when shadows extend further on one side.
        final double padX = math.max(rawPadding.left, rawPadding.right);
        final double padY = math.max(rawPadding.top, rawPadding.bottom);

        final Size paintSize = Size(
          drawSize.width + padX * 2,
          drawSize.height + padY * 2,
        );

        final Offset contentOffset = Offset(padX, padY);
        final Offset childTopLeft = contentRect.topLeft - contentOffset;

        final Alignment overflowAlignment = _alignmentForChildOffset(
          parentSize: boxSize,
          childSize: paintSize,
          childTopLeft: childTopLeft,
        );

        return SizedBox(
          width: boxSize.width,
          height: boxSize.height,
          child: OverflowBox(
            alignment: overflowAlignment,
            minWidth: paintSize.width,
            maxWidth: paintSize.width,
            minHeight: paintSize.height,
            maxHeight: paintSize.height,
            fit: OverflowBoxFit.deferToChild,
            child: SizedBox(
              width: paintSize.width,
              height: paintSize.height,
              child: CustomPaint(
                size: paintSize,
                painter: _ShadowImagePainter(
                  image: image,
                  shaderBindings: shaderBindings,
                  paintSize: paintSize,
                  contentSize: drawSize,
                  contentOffset: contentOffset,
                  shadows: effectiveShadows,
                  shadowOnly: widget.shadowOnly,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Size _resolveBoxSize({
  required BoxConstraints constraints,
  required Size imageSize,
  required double? width,
  required double? height,
}) {
  double resolvedWidth =
      width ??
      (constraints.hasBoundedWidth ? constraints.maxWidth : imageSize.width);

  double resolvedHeight =
      height ??
      (constraints.hasBoundedHeight ? constraints.maxHeight : imageSize.height);

  if (!resolvedWidth.isFinite || resolvedWidth <= 0) {
    resolvedWidth = imageSize.width;
  }
  if (!resolvedHeight.isFinite || resolvedHeight <= 0) {
    resolvedHeight = imageSize.height;
  }

  return constraints.constrain(Size(resolvedWidth, resolvedHeight));
}

/// Returns the [OverflowBox] alignment that places the child at
/// [childTopLeft] within the parent.
Alignment _alignmentForChildOffset({
  required Size parentSize,
  required Size childSize,
  required Offset childTopLeft,
}) {
  final double dx = parentSize.width - childSize.width;
  final double dy = parentSize.height - childSize.height;

  final double ax = dx.abs() < 1e-6 ? 0.0 : (childTopLeft.dx * 2.0 / dx) - 1.0;
  final double ay = dy.abs() < 1e-6 ? 0.0 : (childTopLeft.dy * 2.0 / dy) - 1.0;

  return Alignment(ax, ay);
}

EdgeInsets _resolveShadowPadding(
  List<Shadow> shadows, {
  double blurExtentFactor = 2.5,
}) {
  if (shadows.isEmpty) {
    return EdgeInsets.zero;
  }

  double left = 0;
  double top = 0;
  double right = 0;
  double bottom = 0;

  for (final Shadow shadow in shadows) {
    final double extent = math.max(
      0,
      shadow.spread + shadow.blur * blurExtentFactor,
    );

    left = math.max(left, extent + math.max(0, -shadow.offset.dx));
    top = math.max(top, extent + math.max(0, -shadow.offset.dy));
    right = math.max(right, extent + math.max(0, shadow.offset.dx));
    bottom = math.max(bottom, extent + math.max(0, shadow.offset.dy));
  }

  return EdgeInsets.fromLTRB(left, top, right, bottom);
}

List<Shadow> _resolveEffectiveShadows(List<Shadow> shadows) {
  final int count = math.min(shadows.length, ShadowImage.maxShaderLayers);
  if (count == 0) {
    return const <Shadow>[];
  }

  return List<Shadow>.unmodifiable(shadows.take(count));
}

double _finiteOrZero(double value) => value.isFinite ? value : 0;

class _ShadowShaderBindings {
  _ShadowShaderBindings(this.shader)
    : _paramsBuffer = List<double>.filled(
        ShadowImage.maxShaderLayers * shadowShaderLayerFloatCount,
        0,
      ),
      _colorsBuffer = List<double>.filled(
        ShadowImage.maxShaderLayers * shadowShaderColorFloatCount,
        0,
      );

  final FragmentShader shader;
  final List<double> _paramsBuffer;
  final List<double> _colorsBuffer;

  static const int _outputSizeStart = 0;
  static const int _contentOffsetStart = 2;
  static const int _contentSizeStart = 4;
  static const int _shadowCountIndex = 6;
  static const int _shadowParamsStart = 7;
  static const int _shadowColorsStart =
      _shadowParamsStart +
      (ShadowImage.maxShaderLayers * shadowShaderLayerFloatCount);
  static const int _shadowOnlyIndex =
      _shadowColorsStart +
      (ShadowImage.maxShaderLayers * shadowShaderColorFloatCount);

  void apply({
    required Size paintSize,
    required Size contentSize,
    required Offset contentOffset,
    required List<Shadow> shadows,
    required bool shadowOnly,
    required ui.Image image,
  }) {
    shader.setFloat(_outputSizeStart + 0, paintSize.width);
    shader.setFloat(_outputSizeStart + 1, paintSize.height);

    shader.setFloat(_contentOffsetStart + 0, contentOffset.dx);
    shader.setFloat(_contentOffsetStart + 1, contentOffset.dy);

    shader.setFloat(_contentSizeStart + 0, contentSize.width);
    shader.setFloat(_contentSizeStart + 1, contentSize.height);

    final int shadowCount = writeShadowUniformBuffers(
      shadows: shadows,
      params: _paramsBuffer,
      colors: _colorsBuffer,
    );
    shader.setFloat(_shadowCountIndex, shadowCount.toDouble());

    for (int index = 0; index < _paramsBuffer.length; index += 1) {
      shader.setFloat(_shadowParamsStart + index, _paramsBuffer[index]);
    }
    for (int index = 0; index < _colorsBuffer.length; index += 1) {
      shader.setFloat(_shadowColorsStart + index, _colorsBuffer[index]);
    }

    shader.setFloat(_shadowOnlyIndex, shadowOnly ? 1.0 : 0.0);
    shader.setImageSampler(0, image);
  }
}

class _ShadowImagePainter extends CustomPainter {
  const _ShadowImagePainter({
    required this.image,
    required this.shaderBindings,
    required this.paintSize,
    required this.contentSize,
    required this.contentOffset,
    required this.shadows,
    required this.shadowOnly,
  });

  final ui.Image image;
  final _ShadowShaderBindings shaderBindings;
  final Size paintSize;
  final Size contentSize;
  final Offset contentOffset;
  final List<Shadow> shadows;
  final bool shadowOnly;

  @override
  void paint(Canvas canvas, Size size) {
    shaderBindings.apply(
      paintSize: paintSize,
      contentSize: contentSize,
      contentOffset: contentOffset,
      shadows: shadows,
      shadowOnly: shadowOnly,
      image: image,
    );

    canvas.drawRect(
      Offset.zero & paintSize,
      Paint()..shader = shaderBindings.shader,
    );
  }

  @override
  bool shouldRepaint(covariant _ShadowImagePainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.shaderBindings.shader != shaderBindings.shader ||
        oldDelegate.paintSize != paintSize ||
        oldDelegate.contentSize != contentSize ||
        oldDelegate.contentOffset != contentOffset ||
        !listEquals(oldDelegate.shadows, shadows) ||
        oldDelegate.shadowOnly != shadowOnly;
  }
}
