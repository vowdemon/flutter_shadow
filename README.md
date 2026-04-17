# flutter_shadow

`flutter_shadow` renders image-based shadows with a fragment shader.

It is designed for cutout-style assets such as transparent PNG or WebP images
where the shadow should follow the image silhouette instead of the widget's
rectangular bounds.

## What It Does

- Paints an image and its shadow in a single widget.
- Derives the shadow shape from the source image alpha channel.
- Supports configurable offset, blur, spread, and tint.
- Supports up to eight shadow layers in a single shader pass.
- Applies spread before blur for each shadow layer, similar to CSS.
- Can render only the shadow output for glow or silhouette effects.
- Automatically reserves extra paint space to reduce shadow clipping.

## When To Use It

Use this package when a regular `BoxShadow` is not enough because the visible
shape comes from the image itself.

Typical cases:

- Product shots with transparent backgrounds
- Sticker-style illustrations
- Characters, icons, or assets exported as cutouts
- Soft glow or aura effects around alpha-based images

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

The shader asset is bundled with the package, so `ShadowImage` works when
consumed from another package without extra asset wiring.

## Usage

```dart
import 'package:flutter/material.dart';
import 'package:flutter_shadow/flutter_shadow.dart' as fs;

class ProductCard extends StatelessWidget {
  const ProductCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: fs.ShadowImage(
        AssetImage('assets/shoe.png'),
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

## API Overview

### `fs.Shadow`

Defines one shadow layer:

- `offset`: moves the shadow relative to the image
- `blur`: controls edge softness
- `spread`: expands or contracts the alpha mask before blur
- `color`: sets shadow tint and opacity

### `fs.ShadowImage`

Renders the image and its shadow output:

- `image`: any `ImageProvider`
- `width` and `height`: layout size before shadow overflow
- `fit` and `alignment`: image fitting behavior
- `shadows`: up to eight shadow layers in one pass, composited in list order
- `shadowOnly`: paints only the shadow result
- `shadowPadding`: overrides automatic shadow padding
- `blurExtentFactor`: adjusts automatic padding estimation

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

## Limitations

- Best results come from assets with transparency.
- This package is focused on image shadows, not general-purpose shape shadows.
- Very large blur values increase the paint area and can cost more GPU work.
