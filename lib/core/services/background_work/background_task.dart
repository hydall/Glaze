/// What a piece of background work is, as the user reads it in the ongoing
/// notification.
///
/// The declaration order is the order the tasks are listed in, so a steady
/// task (the reply) keeps its place while short ones come and go around it.
enum BackgroundTask {
  reply('background_task_reply'),
  impersonation('background_task_impersonation'),
  image('background_task_image'),
  studio('background_task_studio'),
  extBlocks('background_task_ext_blocks'),
  cardRewrite('background_task_card_rewrite'),
  summary('background_task_summary'),
  memory('background_task_memory'),
  translation('background_task_translation'),
  plugin('background_task_plugin'),
  lorebookBuild('background_task_lorebook_build'),
  characterExtraction('background_task_character_extraction'),
  janitorQueue('background_task_janitor_queue'),
  characterImport('background_task_character_import'),
  cloudSync('background_task_cloud_sync'),
  backupExport('background_task_backup_export'),
  backupImport('background_task_backup_import'),
  appUpdate('background_task_app_update'),
  download('background_task_download'),
  embedding('background_task_embedding'),

  /// A model request nobody named more precisely.
  textGeneration('background_task_text_generation', isGeneric: true),

  /// What runs after a reply landed, before it says what it is.
  replyProcessing('background_task_reply_processing', isGeneric: true);

  const BackgroundTask(this.labelKey, {this.isGeneric = false});

  /// Translation key of the label.
  final String labelKey;

  /// A label that says nothing once a more precise one is on the list: the
  /// notification leaves it out then.
  final bool isGeneric;

  /// The task a model request belongs to, by the `stage` of its
  /// `LlmCaptureContext`.
  static BackgroundTask forLlmStage(String? stage) {
    if (stage == null) return textGeneration;
    if (stage == 'main' || stage == 'studio.final') return reply;
    for (final (prefix, task) in _stagePrefixes) {
      if (stage.startsWith(prefix)) return task;
    }
    return textGeneration;
  }

  static const _stagePrefixes = <(String, BackgroundTask)>[
    ('studio', studio),
    ('cleaner', studio),
    ('ledger', studio),
    ('extblock', extBlocks),
    ('card', cardRewrite),
    ('lorebook_writer', cardRewrite),
    ('summary', summary),
    ('memory', memory),
    ('translation', translation),
    ('plugin', plugin),
    ('image', image),
    ('embedding', embedding),
  ];
}
