import 'dart:convert';

import 'package:dsh_app/ui/inkfly/inkfly_live2d_stage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('companion bridge guards the page bridge and JSON-encodes arguments', () {
    const expression = '温柔"微笑); window.pwned = true; //';
    final script = inkflyCompanionScript('setExpression', [expression]);
    expect(script, contains('if (window.InkflyCompanion) {'));
    expect(script, contains('typeof window.InkflyCompanion.setExpression === "function"'));
    expect(script, contains('window.InkflyCompanion.setExpression(${jsonEncode(expression)});'));
    expect(inkflyCompanionScript('toggleStudioUi', [true]), contains('toggleStudioUi(true)'));
    expect(inkflyCompanionScript('resetView', const []), contains('resetView()'));
  });

  test('controller tracks studio visibility', () {
    final controller = InkflyLive2DController();
    expect(controller.studioVisible, isFalse);
    controller.toggleStudioUi();
    expect(controller.studioVisible, isTrue);
    controller.setStudioUiVisible(false);
    expect(controller.studioVisible, isFalse);
  });
}
// ~ Inkfly
