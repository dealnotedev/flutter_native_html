import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

Iterable<SemanticsNode> linkNodes() => find.semantics
    .byFlag(SemanticsFlag.isLink)
    .evaluate()
    .where((node) => !node.isMergedIntoParent);

Iterable<SemanticsNode> readingOrder(WidgetTester tester) =>
    tester.semantics.simulatedAccessibilityTraversal();

SemanticsNode nodeLabelled(String label) =>
    find.semantics.byLabel(label).evaluate().single;

Iterable<SemanticsNode> withRole(SemanticsRole role) => find.semantics
    .byPredicate((node) => node.getSemanticsData().role == role)
    .evaluate()
    .where((node) => !node.isMergedIntoParent);
