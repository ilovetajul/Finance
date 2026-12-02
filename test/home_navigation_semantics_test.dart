import 'dart:ui' show SemanticsFlag;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../lib/presentation/screens/home_shell.dart';

void main() {
  testWidgets('bottom navigation exposes labels and selected state',
      (tester) async {
    var selectedIndex = 0;
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: FinanceBottomNavigationBar(
            selectedIndex: selectedIndex,
            onSelect: (index) => selectedIndex = index,
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    expect(find.bySemanticsLabel('Category'), findsOneWidget);
    expect(find.bySemanticsLabel('Reports'), findsOneWidget);
    expect(find.bySemanticsLabel('Backup'), findsOneWidget);
    expect(find.bySemanticsLabel('Add transaction'), findsOneWidget);

    final homeNode = tester.getSemantics(find.bySemanticsLabel('Home'));
    expect(
      homeNode.getSemanticsData().flagsCollection.contains(
            SemanticsFlag.isSelected,
          ),
      isTrue,
    );

    await tester.tap(find.bySemanticsLabel('Category'));
    await tester.pump();
    expect(selectedIndex, 1);

    semantics.dispose();
  });
}
