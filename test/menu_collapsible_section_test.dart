import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/shared/shell/desktop/sidebar_sheet_provider.dart';
import 'package:glaze_flutter/shared/shell/shell_header_provider.dart';
import 'package:glaze_flutter/shared/widgets/glass_surface.dart';
import 'package:glaze_flutter/shared/widgets/menu_group.dart';

Widget _host({required Widget child, bool flat = false}) {
  final Widget wrapped = flat
      ? DetachedShellHost(
          child: SidebarPanelScope(
            onClose: () {},
            back: SidebarPanelBack(),
            child: child,
          ),
        )
      : DetachedShellHost(child: child);

  return ProviderScope(
    child: MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: wrapped),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('prominent flat section shows icon, bold label, and expands inline', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        flat: true,
        child: const MenuCollapsibleSection(
          label: 'Global Settings',
          icon: Icons.tune_rounded,
          prominent: true,
          children: [MenuGroup(items: [Text('Scan depth')])],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Flat mode keeps edge-to-edge FlatGroupSurface (no card-in-a-card).
    expect(find.byType(GlassSurface), findsNothing);
    expect(find.byType(FlatGroupSurface), findsOneWidget);
    expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
    expect(find.text('Scan depth'), findsNothing);

    final theme = Theme.of(tester.element(find.text('Global Settings')));
    final labelText = tester.widget<Text>(find.text('Global Settings'));
    expect(labelText.style?.fontWeight, FontWeight.w600);
    expect(labelText.style?.color, theme.colorScheme.onSurface);

    final leadingIcon = tester.widget<Icon>(find.byIcon(Icons.tune_rounded));
    expect(leadingIcon.color, theme.colorScheme.primary);

    // Tapping expands inline and reveals children.
    await tester.tap(find.text('Global Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Scan depth'), findsOneWidget);

    // Tapping again collapses inline.
    await tester.tap(find.text('Global Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Scan depth'), findsNothing);
  });

  testWidgets('default section stays muted until expanded', (tester) async {
    await tester.pumpWidget(
      _host(
        flat: true,
        child: const MenuCollapsibleSection(
          label: 'Advanced',
          children: [MenuGroup(items: [Text('Debug flag')])],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.text('Advanced')));
    final labelText = tester.widget<Text>(find.text('Advanced'));
    expect(labelText.style?.fontWeight, FontWeight.normal);
    expect(labelText.style?.color, theme.colorScheme.onSurfaceVariant);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
  });
}
