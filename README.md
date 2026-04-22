# flutter_shadow

`flutter_shadow` renders alpha-derived shadows with a fragment shader.

It is designed for cutout-style content such as transparent PNG or WebP images,
icons, and arbitrary Flutter widgets where the shadow should follow the visible
alpha silhouette instead of the widget's rectangular bounds.

## What It Does

- Paints an image or widget and its shadow in a single widget.
- Derives the shadow shape from the source alpha channel or captured child
  output.
- Supports configurable offset, blur, spread, and tint.
- Supports up to eight shadow layers in a single shader pass.
- Applies spread before blur for each shadow layer, similar to CSS.
- Can render only the shadow output for glow or silhouette effects.
- Automatically reserves extra paint space to reduce shadow clipping.

## When To Use It

Use this package when a regular `BoxShadow` is not enough because the visible
shape comes from alpha content instead of a simple rectangle.

Typical cases:

- Product shots with transparent backgrounds
- Sticker-style illustrations
- Characters, icons, or assets exported as cutouts
- Soft glow or aura effects around alpha-based images
- Widget-based badges, chips, or cards that are easier to build in Flutter than
  export as static images

If the image is fully opaque, such as a plain rectangular JPEG, the resulting
shadow will also be rectangular because the alpha mask does not contain a
cutout shape.

## Installation

Add the package to your `pubspec.yaml`:

```yaml
dependencies:
  flutter_shadow: ^0.0.1
```

Then import it in your widget code. Because Flutter already defines a `Shadow`
type, using an import prefix is recommended:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_shadow/flutter_shadow.dart' as fs;
```

The shader asset is bundled with the package, so `ShadowWidget` works when
consumed from another package without extra asset wiring.

## Usage

### Image Source

```dart
import 'package:flutter/material.dart';
import 'package:flutter_shadow/flutter_shadow.dart' as fs;

class ProductCard extends StatelessWidget {
  const ProductCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: fs.ShadowWidget.image(
        image: AssetImage('assets/shoe.png'),
        width: 240,
        height: 240,
        fit: BoxFit.contain,
        shadows: <fs.Shadow>[
          fs.Shadow(
            offset: Offset(0, 24),
            blur: 36,
            spread: 14,
            color: Color(0x2B000000),
          ),
          fs.Shadow(
            offset: Offset(0, 8),
            blur: 14,
            spread: 4,
            color: Color(0x14000000),
          ),
        ],
      ),
    );
  }
}
```

### Arbitrary Widget Source

```dart
import 'package:flutter/material.dart';
import 'package:flutter_shadow/flutter_shadow.dart' as fs;

class PromoBadge extends StatelessWidget {
  const PromoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return fs.ShadowWidget.child(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF2CC),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text(
          'NEW',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Color(0xFF8A5200),
          ),
        ),
      ),
      shadows: const <fs.Shadow>[
        fs.Shadow(
          offset: Offset(0, 10),
          blur: 18,
          spread: 6,
          color: Color(0x2B000000),
        ),
      ],
    );
  }
}
```

## API Overview

### `fs.Shadow`

Defines one shadow layer:

- `offset`: moves the shadow relative to the image
- `blur`: controls edge softness
- `spread`: expands or contracts the alpha mask before blur
- `color`: sets shadow tint and opacity

### `fs.ShadowWidget`

Renders alpha-based content and its shadow output through two constructors:

- `ShadowWidget.image(image: ...)`: uses any `ImageProvider`
- `ShadowWidget.child(child: ...)`: captures any widget subtree and uses it as
  the shadow source while keeping the live child in the tree
- `width` and `height`: layout size before shadow overflow
- `shadows`: up to eight shadow layers in one pass, composited in list order
- `shadowPadding`: overrides automatic shadow padding
- `blurExtentFactor`: adjusts automatic padding estimation
- `fit`, `alignment`, and `shadowOnly`: image-constructor options for image
  fitting and shadow-only output

## Behavior Notes

- The shader currently renders only the first eight entries in `shadows`.
- Positive `spread` values grow the alpha mask. Negative values shrink it.
- Each shadow applies spread before blur, then composites over later entries.
- The first item in `shadows` is painted on top, matching CSS `box-shadow`.
- When `shadowPadding` is not provided, the widget estimates padding from blur,
  spread, and offset to reduce clipping.
- Padding is made symmetric internally so the image stays visually anchored
  even if one side needs more shadow space.
- If the image cannot be resolved, the widget falls back to an empty box with
  the requested `width` and `height`.
- `ShadowWidget.child(...)` captures the child after paint, so the first frame
  can appear without the shadow until the capture is ready.
- `ShadowWidget.child(...)` paints the live child on top and uses the captured
  texture only for the shadow, so the child keeps its normal widget behavior.

## Limitations

- Best results come from content with useful transparency or alpha contrast.
- `shadowOnly` is currently supported by the image constructor, not the child
  constructor.
- Child-backed shadows rely on texture capture, so rapidly animating widgets can
  cost more than static images.
- Very large blur values increase the paint area and can cost more GPU work.
