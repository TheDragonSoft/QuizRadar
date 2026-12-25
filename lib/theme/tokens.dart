import 'package:flutter/material.dart';

import 'color_tokens.dart';

export '../core/models/subject_palette.dart';
export 'color_tokens.dart';
export 'motion_tokens.dart';
export 'spacing_tokens.dart';
export 'theme_builder.dart';
export 'typography_tokens.dart';

extension ObservatoryThemeX on BuildContext {
  ObservatoryColors get obs =>
      Theme.of(this).extension<ObservatoryColors>() ??
      ObservatoryColors.obsidianNight;
}
