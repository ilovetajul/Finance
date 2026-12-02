import 'package:flutter_test/flutter_test.dart';

import '../lib/app/theme.dart';

void main() {
  group('AppTheme typography', () {
    test('uses the bundled Bengali font as the application font', () {
      expect(AppTheme.dark.fontFamily, 'NotoSansBengali');
    });

    test('uses the bundled font for prominent text styles', () {
      final textTheme = AppTheme.dark.textTheme;

      expect(textTheme.displayLarge?.fontFamily, 'NotoSansBengali');
      expect(textTheme.displayMedium?.fontFamily, 'NotoSansBengali');
      expect(textTheme.titleLarge?.fontFamily, 'NotoSansBengali');
      expect(textTheme.titleMedium?.fontFamily, 'NotoSansBengali');
    });
  });
}
