import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_shadow/flutter_shadow.dart' as fs;
import 'package:flutter_shadow/src/flutter_shadow.dart' as src;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('writeShadowUniformBuffers clamps to the supported shader limit', () {
    final List<fs.Shadow> shadows = List<fs.Shadow>.generate(
      src.ShadowWidget.maxShaderLayers + 2,
      (int index) => fs.Shadow(
        offset: ui.Offset(index.toDouble(), -index.toDouble()),
        blur: index + 0.5,
        spread: index + 1.5,
        color: ui.Color.fromRGBO(
          (20 * index) % 255,
          (30 * index) % 255,
          (40 * index) % 255,
          0.1 * ((index % 5) + 1),
        ),
      ),
    );

    final List<double> params = List<double>.filled(
      src.ShadowWidget.maxShaderLayers * src.shadowShaderLayerFloatCount,
      -1,
    );
    final List<double> colors = List<double>.filled(
      src.ShadowWidget.maxShaderLayers * src.shadowShaderColorFloatCount,
      -1,
    );
    final int shadowCount = src.writeShadowUniformBuffers(
      shadows: shadows,
      params: params,
      colors: colors,
    );

    expect(shadowCount, src.ShadowWidget.maxShaderLayers);
    expect(
      params.length,
      src.ShadowWidget.maxShaderLayers * src.shadowShaderLayerFloatCount,
    );
    expect(
      colors.length,
      src.ShadowWidget.maxShaderLayers * src.shadowShaderColorFloatCount,
    );

    expect(params[0], 0);
    expect(params[1], 0);
    expect(params[2], 0.5);
    expect(params[3], 1.5);

    final int lastLayerStart =
        (src.ShadowWidget.maxShaderLayers - 1) *
        src.shadowShaderLayerFloatCount;
    final fs.Shadow lastSupportedShadow =
        shadows[src.ShadowWidget.maxShaderLayers - 1];
    expect(params[lastLayerStart + 0], lastSupportedShadow.offset.dx);
    expect(params[lastLayerStart + 1], lastSupportedShadow.offset.dy);
    expect(params[lastLayerStart + 2], lastSupportedShadow.blur);
    expect(params[lastLayerStart + 3], lastSupportedShadow.spread);
  });

  test('writeShadowUniformBuffers premultiplies colors and zero-fills', () {
    final fs.Shadow shadow = fs.Shadow(
      offset: const ui.Offset(12, -6),
      blur: 18,
      spread: 4,
      color: const ui.Color.fromRGBO(64, 128, 255, 0.5),
    );

    final List<double> params = List<double>.filled(
      src.ShadowWidget.maxShaderLayers * src.shadowShaderLayerFloatCount,
      -1,
    );
    final List<double> colors = List<double>.filled(
      src.ShadowWidget.maxShaderLayers * src.shadowShaderColorFloatCount,
      -1,
    );
    final int shadowCount = src.writeShadowUniformBuffers(
      shadows: <fs.Shadow>[shadow],
      params: params,
      colors: colors,
    );

    expect(shadowCount, 1);
    expect(colors[0], closeTo(shadow.color.r * shadow.color.a, 1e-6));
    expect(colors[1], closeTo(shadow.color.g * shadow.color.a, 1e-6));
    expect(colors[2], closeTo(shadow.color.b * shadow.color.a, 1e-6));
    expect(colors[3], closeTo(shadow.color.a, 1e-6));

    expect(params[0], shadow.offset.dx);
    expect(params[1], shadow.offset.dy);
    expect(params[2], shadow.blur);
    expect(params[3], shadow.spread);

    for (int i = src.shadowShaderColorFloatCount; i < colors.length; i++) {
      expect(colors[i], 0);
    }
    for (int i = src.shadowShaderLayerFloatCount; i < params.length; i++) {
      expect(params[i], 0);
    }
  });

  testWidgets('fragment shader asset loads', (WidgetTester tester) async {
    final ui.FragmentProgram program = await src.loadShadowFragmentProgram();

    expect(program, isNotNull);
  });

  test('ShadowWidget.image accepts a named image parameter', () {
    const fs.ShadowWidget widget = fs.ShadowWidget.image(
      image: AssetImage('assets/shoe.png'),
    );

    expect(widget.image, isA<AssetImage>());
  });

  testWidgets(
    'ShadowWidget.child can render shadows for an arbitrary child widget',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: fs.ShadowWidget.child(
              shadows: const <fs.Shadow>[
                fs.Shadow(
                  offset: ui.Offset(0, 6),
                  blur: 12,
                  spread: 4,
                  color: ui.Color(0x33000000),
                ),
              ],
              child: const SizedBox(
                width: 48,
                height: 24,
                child: ColoredBox(color: ui.Color(0xFF00AAFF)),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump();

      expect(find.byType(fs.ShadowWidget), findsOneWidget);
      expect(find.byType(ColoredBox), findsOneWidget);
      expect(tester.getSize(find.byType(fs.ShadowWidget)), const Size(48, 24));
      expect(find.byType(CustomPaint), findsOneWidget);
    },
  );
}
