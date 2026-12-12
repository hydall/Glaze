typedef MessageContextCallback =
    void Function(
      int index,
      String messageId,
      bool isUser,
      bool isSystem,
      String content,
    );
typedef SwipeCallback = void Function(String id, String direction);
typedef GreetingCallback = void Function(String id, int direction);
typedef OpenVariantsCallback = void Function(String id, String kind);
typedef RegenerateCallback = void Function(String id, String mode);
typedef RerunCleanerCallback = void Function(String messageId);
typedef TranslateMessageCallback =
    void Function(String id, String action, String text);
typedef ToggleHiddenCallback = void Function(String id);
typedef InjectClickCallback = void Function(String id);
typedef MemoryClickCallback = void Function(String id);
typedef GuidedSwipeCallback = void Function(String id, String guidanceText);
typedef EditSaveCallback = void Function(String id, String text);
typedef EditCancelCallback = void Function(String id);
typedef EditFocusCallback = void Function(String id, bool focused);

/// [blockIndex] is the position of the tapped image inside its message, or
/// null when the element carries no image-gen block (markdown images) — the
/// handler then falls back to acting on the whole message.
typedef ImgActionCallback =
    void Function(String instruction, String messageId, int? blockIndex);
typedef ImgVariantCallback =
    void Function(String messageId, int blockIndex, int variantIndex);
typedef ImgOptionsCallback =
    void Function(
      String src,
      String instruction,
      String messageId,
      int? blockIndex,
    );
typedef ImgVoidCallback = void Function();
typedef HeaderScrollCallback = void Function(bool hidden);
typedef ScrollToBottomVisibilityCallback = void Function(bool visible);
typedef ScrollToTopVisibilityCallback = void Function(bool visible);
typedef SelectionActionCallback = void Function(String action, String text);
typedef ImageClickCallback = void Function(String imageUrl);
typedef SelectionChangeCallback = void Function(List<String> ids);

class MessageActionsCallbacks {
  final MessageContextCallback? onMessageContext;
  final SwipeCallback? onSwipe;
  final SwipeCallback? onAgentSwipe;
  final GreetingCallback? onChangeGreeting;
  final OpenVariantsCallback? onOpenVariants;
  final RegenerateCallback? onRegenerate;
  final RerunCleanerCallback? onRerunCleaner;
  final TranslateMessageCallback? onTranslateMessage;
  final ToggleHiddenCallback? onToggleHidden;
  final ToggleHiddenCallback? onToggleImageHidden;
  final InjectClickCallback? onInjectClick;
  final InjectClickCallback? onOutputLimitClick;
  final InjectClickCallback? onMacroLimitClick;
  final MemoryClickCallback? onMemoryClick;
  final GuidedSwipeCallback? onGuidedSwipe;

  const MessageActionsCallbacks({
    this.onMessageContext,
    this.onSwipe,
    this.onAgentSwipe,
    this.onChangeGreeting,
    this.onOpenVariants,
    this.onRegenerate,
    this.onRerunCleaner,
    this.onTranslateMessage,
    this.onToggleHidden,
    this.onToggleImageHidden,
    this.onInjectClick,
    this.onOutputLimitClick,
    this.onMacroLimitClick,
    this.onMemoryClick,
    this.onGuidedSwipe,
  });
}

class EditActionsCallbacks {
  final EditSaveCallback? onEditSave;
  final EditCancelCallback? onEditCancel;
  final EditFocusCallback? onEditFocusChange;

  const EditActionsCallbacks({
    this.onEditSave,
    this.onEditCancel,
    this.onEditFocusChange,
  });
}

class ImageGenCallbacks {
  final ImgActionCallback? onImgRetry;
  final ImgActionCallback? onImgEnableRetry;
  final ImgActionCallback? onImgFind;
  final ImgActionCallback? onImgRegen;
  final ImgOptionsCallback? onImgOptions;
  final ImgVariantCallback? onImgVariant;
  final ImgVoidCallback? onImgCancel;
  final ImageClickCallback? onImgDownload;

  const ImageGenCallbacks({
    this.onImgRetry,
    this.onImgEnableRetry,
    this.onImgFind,
    this.onImgRegen,
    this.onImgOptions,
    this.onImgVariant,
    this.onImgCancel,
    this.onImgDownload,
  });
}

class ScrollCallbacks {
  final HeaderScrollCallback? onHeaderScroll;
  final ScrollToBottomVisibilityCallback? onScrollToBottomVisibility;
  final ScrollToTopVisibilityCallback? onScrollToTopVisibility;

  const ScrollCallbacks({
    this.onHeaderScroll,
    this.onScrollToBottomVisibility,
    this.onScrollToTopVisibility,
  });
}

class MiscCallbacks {
  final ImgVoidCallback? onStop;
  final SelectionActionCallback? onSelectionAction;
  final ImageClickCallback? onImageClick;
  final SelectionChangeCallback? onSelectionChange;

  const MiscCallbacks({
    this.onStop,
    this.onSelectionAction,
    this.onImageClick,
    this.onSelectionChange,
  });
}
