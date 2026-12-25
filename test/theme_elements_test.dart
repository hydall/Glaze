import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_element.dart';
import 'package:glaze_flutter/shared/widgets/glass_surface.dart';
import 'package:glaze_flutter/shared/widgets/glaze_action_button.dart';
import 'package:glaze_flutter/shared/widgets/glaze_error_block.dart';
import 'package:glaze_flutter/shared/widgets/glaze_list_item.dart';
import 'package:glaze_flutter/shared/widgets/glaze_scaffold.dart';
import 'package:glaze_flutter/shared/widgets/glaze_switch.dart';
import 'package:glaze_flutter/shared/widgets/glaze_tab_bar.dart';
import 'package:glaze_flutter/shared/widgets/menu_group.dart';

/// Kit elements a theme draws itself (docs/THEME_LAYOUTS.md § Elements).
const _source = '''
import core.widgets;
import glaze;

widget Label = Text(text: args.text, textDirection: "ltr");

widget Group = Column(mainAxisSize: "min", children: [
  Label(text: ["g:", data.element.header]),
  ...for i in data.element.items:
    Row(children: [
      Label(text: switch i.last { true: "last", default: "mid" }),
      Expanded(child: Part(name: "items", index: i.index)),
    ]),
]);

widget Row1 = Tap(
  onTap: event "tap" {},
  child: Row(children: [
    Part(name: "icon", size: 30.0, color: 0xFF00FF00),
    Expanded(child: Label(text: ["r:", data.element.label])),
    switch data.element.has.trailing { true: Label(text: "+"), default: SizedBox() },
  ]),
);

widget Wrapped = Column(mainAxisSize: "min", children: [
  Label(text: "before"),
  Original(),
]);

widget FromGlaze = MenuItem(label: "inner", onTap: event "tap" {});

widget Switch1 = Tap(
  onTap: event "change" {},
  child: Label(text: switch data.element.value { true: "ON", default: "OFF" }),
);

widget Tabs = Row(children: [
  ...for t in data.element.tabs:
    Tap(onTap: event "select" { index: t.index }, child: Label(text: ["t:", t.label])),
]);

widget Bar = Row(children: [
  switch data.element.back {
    true: Tap(onTap: event "back" {}, child: Label(text: "<")),
    default: SizedBox(),
  },
  Label(text: ["b:", data.element.title]),
]);

widget Button = Tap(onTap: event "tap" {}, child: Label(text: [data.element.tone, ":", data.element.label]));
widget Oops = Label(text: ["e:", data.element.message]);
widget Item = Tap(onTap: event "tap" {}, child: Label(text: ["i:", data.element.title]));
''';

Future<void> _pump(
  WidgetTester tester,
  Map<String, String> elements,
  Widget child, {
  bool scaffold = true,
  String source = _source,
}) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      theme: AppTheme.dark(
        ThemePreset(
          id: 't',
          name: 't',
          appLayout: GlazeAppLayout.sanitize({
            'widgets': source,
            'elements': elements,
          }),
        ),
      ),
      home: scaffold ? Scaffold(body: ListView(children: [child])) : child,
    ),
  ),
);

void main() {
  test('sanitize keeps known elements, per screen too', () {
    final clean = GlazeAppLayout.sanitize({
      'elements': {'row': 'Row1', 'toString': 'X', 'group': 'no spaces'},
      'screens': {
        '/menu': {
          'elements': {'row': 'glaze', 'nope': 'X'},
        },
      },
    });
    expect(clean['elements'], {'row': 'Row1'});
    expect(clean['screens'], {
      '/menu': {
        'elements': {'row': 'glaze'},
      },
    });
    final layout = GlazeAppLayout.fromJson(clean);
    expect(layout.forScreen(layout.screens['/menu']!).elements, {
      'row': kGlazeElement,
    });
    expect(GlazeAppLayout.fromJson(clean), layout);
    expect(layout == GlazeAppLayout.glaze, isFalse);
  });

  testWidgets('a group and its rows are the theme\'s; taps still work', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      {'group': 'Group', 'row': 'Row1'},
      MenuGroup(
        header: 'Main',
        items: [
          MenuItem(icon: Icons.add, label: 'One', onTap: () => taps++),
          MenuItem(
            label: 'Two',
            trailing: const Icon(Icons.check),
            onTap: () {},
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('g:Main'), findsOneWidget);
    expect(find.text('last'), findsOneWidget);
    expect(find.text('r:One'), findsOneWidget);
    expect(find.text('+'), findsOneWidget);
    expect(find.byType(GlassSurface), findsNothing);
    expect(tester.getSize(find.byIcon(Icons.add)), const Size(30, 30));
    await tester.tap(find.text('r:One'));
    expect(taps, 1);
  });

  testWidgets('Original and Glaze\'s own widget inside an element are classic', (
    tester,
  ) async {
    var taps = 0;
    final row = MenuItem(label: 'One', onTap: () => taps++);
    await _pump(
      tester,
      {'group': 'Wrapped', 'row': 'FromGlaze'},
      MenuGroup(header: 'Main', items: [row]),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('before'), findsOneWidget);
    expect(find.byType(GlassSurface), findsOneWidget);
    // The row inside Glaze's own group is still the theme's.
    expect(find.text('inner'), findsOneWidget);
    await tester.tap(find.text('inner'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('a group nested in a group\'s items does not loop', (
    tester,
  ) async {
    await _pump(
      tester,
      {'group': 'Wrapped'},
      const MenuGroup(
        header: 'Outer',
        items: [
          MenuGroup(header: 'Inner', items: []),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('before'), findsNWidgets(2));
    expect(find.text('Inner'), findsOneWidget);
  });

  testWidgets('a switch row takes the themed switch and follows its value', (
    tester,
  ) async {
    var on = false;
    await _pump(
      tester,
      {'switch': 'Switch1'},
      StatefulBuilder(
        builder: (context, setState) => Column(
          children: [
            MenuSwitchItem(
              label: 'Sound',
              value: on,
              onChanged: (v) => setState(() => on = v),
            ),
            const GlazeSwitch(value: true, onChanged: null),
          ],
        ),
      ),
    );
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.text('OFF'));
    await tester.pumpAndSettle();
    expect(on, isTrue);
    expect(find.text('ON'), findsNWidgets(2));
    // One that is switched off takes the tap and does nothing.
    await tester.tap(find.text('ON').last);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs, buttons, list rows and errors', (tester) async {
    int? tab;
    var taps = 0;
    await _pump(
      tester,
      {'tabs': 'Tabs', 'button': 'Button', 'error': 'Oops', 'listItem': 'Item'},
      Column(
        children: [
          GlazeTabBar(
            tabs: const [
              GlazeTabItem(label: 'a', icon: Icons.add),
              GlazeTabItem(label: 'b', icon: Icons.add),
            ],
            activeIndex: 0,
            onChanged: (i) => tab = i,
          ),
          GlazeActionButton(
            icon: Icons.add,
            label: 'Run',
            tone: GlazeActionTone.primary,
            onTap: () => taps++,
          ),
          GlazeListItem(title: 'Row', onTap: () => taps++),
          const GlazeErrorBlock(message: 'boom', label: 'x'),
        ],
      ),
    );
    await tester.tap(find.text('t:b'));
    expect(tab, 1);
    await tester.tap(find.text('primary:Run'));
    await tester.tap(find.text('i:Row'));
    expect(taps, 2);
    expect(find.text('e:boom'), findsOneWidget);
  });

  testWidgets('a header fills its row and goes back', (tester) async {
    var backs = 0;
    await _pump(
      tester,
      {'appBar': 'Bar'},
      GlazeScaffold(
        title: 'Settings',
        showBackground: false,
        showBack: true,
        onBack: () => backs++,
        body: const SizedBox(),
      ),
      scaffold: false,
    );
    expect(find.text('b:Settings'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(GlazeAppBar)), Offset.zero);
    await tester.tap(find.text('<'));
    expect(backs, 1);
  });

  testWidgets('the example in the docs draws', (tester) async {
    for (final path in [
      'docs/THEME_LAYOUTS.md',
      'site/docs/themes-app-layout.en.md',
      'site/docs/themes-app-layout.ru.md',
    ]) {
      final text = File(path).readAsStringSync().replaceAll('\r\n', '\n');
      final from = text.indexOf('widget Row1 = ');
      final example = text.substring(from, text.indexOf('```', from));
      await _pump(
        tester,
        {'group': 'Group', 'row': 'Row1'},
        MenuGroup(
          header: 'Main',
          items: [
            MenuItem(
              icon: Icons.add,
              label: 'One',
              value: 'v',
              trailing: const Icon(Icons.check),
              onTap: () {},
            ),
          ],
        ),
        source: 'import core.widgets;\nimport glaze;\n$example',
      );
      expect(tester.takeException(), isNull, reason: path);
      expect(find.byType(GlassSurface), findsNothing, reason: path);
      expect(tester.getSize(find.byIcon(Icons.add)).width, 20);
      expect(find.text('One'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
    }
  });

  testWidgets('a widget the source lacks keeps Glaze\'s', (tester) async {
    await _pump(
      tester,
      {'row': 'Missing', 'group': 'glaze'},
      MenuGroup(header: 'Main', items: [MenuItem(label: 'One', onTap: () {})]),
    );
    expect(find.text('One'), findsOneWidget);
    expect(find.byType(GlassSurface), findsOneWidget);
  });
}
