import 'package:flutter/material.dart';

abstract final class BrandHeader {
  static const double height = 210;
  static const double compactHeight = 110;
  static const double shortScreen = 720;
  static const String logoAsset = 'assets/images/logo.png';

  // Short screens get a smaller logo so Continue with Google stays in view.
  static double heightOf(BuildContext context) =>
      MediaQuery.sizeOf(context).height < shortScreen ? compactHeight : height;

  static Widget logo({Key? key, double size = height}) => Image.asset(
    logoAsset,
    key: key,
    width: size,
    height: size,
    cacheWidth: 840,
    semanticLabel: 'SaveSpoon',
  );

  static double logoCentreY(BuildContext context) =>
      MediaQuery.paddingOf(context).top + heightOf(context) / 2;
}
