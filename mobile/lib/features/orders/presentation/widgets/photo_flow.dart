import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// A photo at the top left with every line to its right whenever they fit
// in about one and a half times its height; otherwise the first [beside]
// lines to its right and the rest under the photo at the full width, all
// starting at the left edge.
class PhotoFlow extends MultiChildRenderObjectWidget {
  PhotoFlow({
    super.key,
    required Widget photo,
    required List<Widget> lines,
    required this.beside,
    this.gap = 8,
  }) : super(children: [photo, ...lines]);

  final int beside;
  final double gap;

  @override
  RenderPhotoFlow createRenderObject(BuildContext context) =>
      RenderPhotoFlow(gap, beside);

  @override
  void updateRenderObject(BuildContext context, RenderPhotoFlow renderObject) =>
      renderObject
        ..gap = gap
        ..beside = beside;
}

class PhotoFlowParentData extends ContainerBoxParentData<RenderBox> {}

class RenderPhotoFlow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, PhotoFlowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, PhotoFlowParentData> {
  RenderPhotoFlow(this._gap, this._beside);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  // How much taller than the photo the lines beside it may be.
  static const double _besideReach = 1.6;

  int _beside;
  set beside(int value) {
    if (value == _beside) return;
    _beside = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! PhotoFlowParentData) {
      child.parentData = PhotoFlowParentData();
    }
  }

  // Walks the lines, giving each the width beside the photo or the full
  // width under it, and returns the total height.
  double _flow(
    double width,
    Size Function(RenderBox child, double width) size, {
    bool place = false,
  }) {
    final photo = firstChild;
    if (photo == null) return 0;
    final photoSize = size(photo, width);
    if (place) (photo.parentData! as PhotoFlowParentData).offset = Offset.zero;
    final beside = math.max(0.0, width - photoSize.width - _gap);
    // Every line beside the photo unless that would make them much taller
    // than it.
    var allHeight = 0.0;
    var count = 0;
    for (var line = childAfter(photo); line != null; line = childAfter(line)) {
      allHeight += size(line, beside).height;
      count++;
    }
    final besideCount = allHeight <= photoSize.height * _besideReach
        ? count
        : _beside;
    var y = 0.0;
    var index = 0;
    var line = childAfter(photo);
    while (line != null) {
      final besidePhoto = index < besideCount;
      if (index == besideCount) y = math.max(y, photoSize.height) + _gap;
      final lineWidth = besidePhoto ? beside : width;
      final lineSize = size(line, lineWidth);
      if (place) {
        (line.parentData! as PhotoFlowParentData).offset = Offset(
          besidePhoto ? photoSize.width + _gap : 0,
          y,
        );
      }
      y += lineSize.height;
      index++;
      line = childAfter(line);
    }
    return math.max(y, photoSize.height);
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final height = _flow(width, (child, w) {
      child.layout(BoxConstraints(maxWidth: w), parentUsesSize: true);
      return child.size;
    }, place: true);
    size = constraints.constrain(Size(width, height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final height = _flow(
      width,
      (child, w) => child.getDryLayout(BoxConstraints(maxWidth: w)),
    );
    return constraints.constrain(Size(width, height));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _flow(
    width,
    (child, w) => Size(
      child.getMaxIntrinsicWidth(double.infinity).clamp(0, w),
      child.getMinIntrinsicHeight(w),
    ),
  );

  @override
  double computeMaxIntrinsicHeight(double width) => _flow(
    width,
    (child, w) => Size(
      child.getMaxIntrinsicWidth(double.infinity).clamp(0, w),
      child.getMaxIntrinsicHeight(w),
    ),
  );

  @override
  double computeMinIntrinsicWidth(double height) {
    var widest = 0.0;
    var child = firstChild;
    while (child != null) {
      widest = math.max(widest, child.getMinIntrinsicWidth(double.infinity));
      child = childAfter(child);
    }
    return widest;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var widest = 0.0;
    var child = firstChild;
    while (child != null) {
      widest = math.max(widest, child.getMaxIntrinsicWidth(double.infinity));
      child = childAfter(child);
    }
    return widest;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
