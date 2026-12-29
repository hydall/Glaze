import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/widgets/a1111_fields.dart';
import 'package:glaze_flutter/features/image_gen/widgets/comfyui_fields.dart';
import 'package:glaze_flutter/features/image_gen/widgets/model_fields.dart';
import 'package:glaze_flutter/features/image_gen/widgets/novelai_fields.dart';

typedef _Fields =
    List<Widget> Function(ImageGenSettings, ValueChanged<ImageGenSettings>);

void main() {
  final services = <String, (ImageGenSettings, ImageGenSettings, _Fields)>{
    'NovelAI': (
      const ImageGenSettings(),
      const ImageGenSettings(
        novelai: NovelAIImageSettings(negativePrompt: 'hat'),
      ),
      (s, onUpdate) => buildNovelAiModelFields(
        s,
        isFetching: false,
        onFetchModels: () {},
        onUpdate: onUpdate,
        showOptions: _options,
      ),
    ),
    'Forge': (
      const ImageGenSettings(),
      const ImageGenSettings(a1111: A1111ImageSettings(negativePrompt: 'hat')),
      (s, onUpdate) => buildA1111ModelFields(
        s,
        isFetching: false,
        onFetchModels: () {},
        onUpdate: onUpdate,
        showOptions: _options,
      ),
    ),
    'ComfyUI': (
      const ImageGenSettings(),
      const ImageGenSettings(
        comfyui: ComfyUiImageSettings(negativePrompt: 'hat'),
      ),
      (s, onUpdate) => buildComfyUiModelFields(
        s,
        isFetching: false,
        onFetchModels: () {},
        onManageWorkflows: () {},
        onUpdate: onUpdate,
        showOptions: _options,
      ),
    ),
    'Naistera': (
      const ImageGenSettings(naisteraModel: 'novelai-v4.5'),
      const ImageGenSettings(
        naisteraModel: 'novelai-v4.5',
        naisteraNegativePrompt: 'hat',
      ),
      (s, onUpdate) => buildNaisteraModelFields(
        s,
        isFetching: false,
        onFetchModels: () {},
        onUpdate: onUpdate,
        showOptions: _options,
      ),
    ),
    'a NovelAI reseller': (
      const ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'https://novelai.api.aniworldai.org/v1',
        customModel: 'nai-v5-medium-image',
      ),
      const ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'https://novelai.api.aniworldai.org/v1',
        customModel: 'nai-v5-medium-image',
        resoldNovelAINegative: 'hat',
      ),
      (s, onUpdate) => buildOpenaiModelFields(
        s,
        isFetching: false,
        onFetchModels: () {},
        onUpdate: onUpdate,
        showOptions: _options,
      ),
    ),
  };

  for (final MapEntry(key: name, value: (empty, filled, fields))
      in services.entries) {
    testWidgets('$name: a negative field only for a text saved before', (
      tester,
    ) async {
      final field = find.text('Negative prompt');
      await tester.pumpWidget(_Host(key: UniqueKey(), empty, fields));
      expect(field, findsNothing);

      await tester.pumpWidget(_Host(key: UniqueKey(), filled, fields));
      expect(field, findsOneWidget);
      // Emptied to type another text: the field stays under the cursor.
      await tester.enterText(find.widgetWithText(TextField, 'hat'), '');
      await tester.pump();
      expect(field, findsOneWidget);
    });
  }
}

class _Host extends StatefulWidget {
  const _Host(this.settings, this.fields, {super.key});

  final ImageGenSettings settings;
  final _Fields fields;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late var _settings = widget.settings;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: widget.fields(
            _settings,
            (next) => setState(() => _settings = next),
          ),
        ),
      ),
    ),
  );
}

void _options<T>({
  required String title,
  required List<T> items,
  required String Function(T) labelBuilder,
  required bool Function(T) isSelected,
  required void Function(T) onSelected,
}) {}
