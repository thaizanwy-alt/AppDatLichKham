import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Measure the actual scaled title rather than capping accessibility font size.
PreferredSizeWidget profileAppBar(
  BuildContext context,
  String title, {
  List<Widget> actions = const [],
  SystemUiOverlayStyle? systemOverlayStyle,
}) {
  final style = Theme.of(
    context,
  ).textTheme.titleLarge!.copyWith(fontSize: 20, fontWeight: FontWeight.w600);
  final width =
      MediaQuery.sizeOf(context).width -
      32 -
      (Navigator.of(context).canPop() ? 56 : 0) -
      actions.length * 48;
  final painter = TextPainter(
    text: TextSpan(text: title, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout(maxWidth: math.max(48, width));
  final height = math.max(56.0, painter.height + 20);
  painter.dispose();
  return AppBar(
    backgroundColor: Colors.white,
    systemOverlayStyle: systemOverlayStyle,
    title: Text(
      title,
      style: style,
      softWrap: true,
      overflow: TextOverflow.visible,
    ),
    toolbarHeight: height,
    actions: actions,
  );
}
