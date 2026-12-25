import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/platform/desktop_window.dart';
import '../theme/app_colors.dart';
import '../theme/ui_scale.dart';
import '../shell/desktop/sidebar_sheet_provider.dart';
import '../shell/nav_height_provider.dart';
import '../shell/shell_header_provider.dart';
import '../shell/title_bar_header.dart';
import '../../features/settings/app_settings_provider.dart';
import 'card_backdrop.dart';
import 'glass_surface.dart';
import 'glaze_background.dart';
import 'glaze_scaffold.dart';
import 'glaze_sheet.dart';
import 'top_edge_blur.dart';

/// Corner radius of a modal sheet's top edge, kept constant at every height so
/// the sheet still reads as a sheet once expanded.
const double _kSheetCornerRadius = 20;

class SheetViewAction {
  final Widget icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final Color? color;

  const SheetViewAction({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
  });
}

class SheetViewTab {
  final String id;
  final String label;
  final IconData? icon;

  const SheetViewTab({required this.id, required this.label, this.icon});
}

/// Draggable bottom-sheet container.
///
/// Use [showModalBottomSheet] with [isScrollControlled: true] and
/// [backgroundColor: Colors.transparent] to present this widget.
/// It manages its own height: collapsed (~55 % of screen) or expanded
/// (full screen), with a swipe gesture and snap animation.
class SheetView extends ConsumerStatefulWidget {
  final String? title;
  final Widget? titleWidget;
  final bool showBack;
  final VoidCallback? onBack;

  /// A step back within this sheet's own content — an entry's editor back to
  /// its list — while it has one to take. A desktop window's title bar shows
  /// it as its back button (see [ShellHeaderConfig.innerBack]).
  final VoidCallback? innerBack;
  final List<SheetViewAction> actions;
  final List<SheetViewTab> tabs;
  final String? activeTabId;
  final ValueChanged<String>? onTabSelected;
  final Widget? headerBottom;
  final Widget body;
  final Widget? floating;
  final Widget? floatingActionButton;
  final bool showHandle;
  final EdgeInsetsGeometry? bodyPadding;
  final bool startExpanded;
  final ScrollController? scrollController;

  /// Fraction of screen height for the collapsed snap point (0.0–1.0).
  /// When null, defaults to `min(0.55 * h, 500)`.
  final double? collapsedFraction;
  final bool fitContent;

  /// Centers the body vertically in a desktop floating window a [fitContent]
  /// body would otherwise pack against the top of, leaving the rest of the
  /// frame empty. A short, self-contained screen (the backup sheet) reads as
  /// balanced only when that leftover space is split above and below it.
  ///
  /// Ignored outside a window, and on a phone, where a fit-content sheet
  /// already hugs the body.
  final bool centerContent;
  final bool showRouteBackground;
  final int? shellBranchIndex;
  final bool enableHeaderBlur;

  /// Whether a system/gesture back may dismiss the sheet outright.
  ///
  /// Set it to false while the body is showing an inner state of its own — a
  /// folder, a multi-selection, an inline editor — and the back event is handed
  /// to [onBack] instead, exactly like the header's back button, so the body
  /// unwinds one level per press before the sheet closes. Only consulted when
  /// the sheet is presented as a modal bottom sheet; as a fullscreen route back
  /// already goes through [onBack].
  ///
  /// Dragging the sheet down stays an outright dismissal either way — unless
  /// [confirmDismiss] says otherwise.
  final bool canPop;

  /// Asked before a drag-down dismisses the sheet; false keeps it open. For a
  /// body whose close has to be confirmed — a back press is already covered by
  /// [canPop] and [onBack], but a fling bypasses both.
  final Future<bool> Function()? confirmDismiss;

  const SheetView({
    super.key,
    this.title,
    this.titleWidget,
    this.showBack = false,
    this.onBack,
    this.innerBack,
    this.actions = const [],
    this.tabs = const [],
    this.activeTabId,
    this.onTabSelected,
    this.headerBottom,
    required this.body,
    this.floating,
    this.floatingActionButton,
    this.showHandle = true,
    this.bodyPadding,
    this.startExpanded = false,
    this.scrollController,
    this.collapsedFraction,
    this.fitContent = false,
    this.centerContent = false,
    this.showRouteBackground = true,
    this.shellBranchIndex,
    this.enableHeaderBlur = true,
    this.canPop = true,
    this.confirmDismiss,
  });

  @override
  ConsumerState<SheetView> createState() => _SheetViewState();

  /// Expands the modal sheet [context] sits in to full height, the way a drag
  /// up would. Returns once the snap has played, or at once when there is
  /// nothing to expand: no enclosing sheet, a fullscreen route, a sheet sized
  /// by its content, or one that is already expanded.
  static Future<void> expandEnclosing(BuildContext context) {
    final state = context.findAncestorStateOfType<_SheetViewState>();
    return state?._expandFully() ?? Future<void>.value();
  }
}

/// Draws the [SheetView] under it as part of a host screen (a theme's own
/// screen): while the sheet has nothing of its own to step back from (its
/// `canPop`), it shows [title] and no back button; [below] goes under its
/// header either way.
class SheetViewEmbed extends InheritedWidget {
  const SheetViewEmbed({
    super.key,
    this.title,
    this.below,
    required super.child,
  }) : _clear = false;

  const SheetViewEmbed.clear({super.key, required super.child})
    : title = null,
      below = null,
      _clear = true;

  final String? title;
  final Widget? below;
  final bool _clear;

  @override
  bool updateShouldNotify(SheetViewEmbed oldWidget) =>
      title != oldWidget.title ||
      below != oldWidget.below ||
      _clear != oldWidget._clear;
}

class _SheetViewState extends ConsumerState<SheetView>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  bool _heightInit = false;

  /// Current sheet height. A ValueNotifier (not setState) so that drag and
  /// snap-animation ticks only rebuild the few ValueListenableBuilders that
  /// depend on the height, instead of the entire sheet subtree every frame.
  final ValueNotifier<double> _heightN = ValueNotifier(0);
  double get _currentHeight => _heightN.value;
  set _currentHeight(double v) => _heightN.value = v;

  /// Fallback controller used when [SheetView.scrollController] is null.
  /// Ensures the [RawScrollbar] always has a valid controller attached,
  /// even if the child [Scrollable] uses [PrimaryScrollController] or its own.
  late final ScrollController _fallbackScrollController = ScrollController();

  /// Whether this SheetView is hosted inside [showModalBottomSheet]. When
  /// false (e.g. opened as a route via GoRouter), we behave as a regular
  /// fullscreen page: no drag handle, no resize, no drag-down dismiss.
  bool _inModalSheet = true;

  /// Branch whose persistent shell header this sheet is currently suppressing
  /// (only when presented as a fullscreen route, not a modal bottom sheet).
  int? _suppressedBranch;

  /// Whether the host already draws a title bar around this sheet — the
  /// desktop floating window. Then the sheet's own app-bar row (back button,
  /// title, actions) would be a second header inside the frame, so it is
  /// handed to the window's title bar instead of being drawn here.
  bool _hostDrawsChrome = false;

  /// A page in the desktop middle column under the app's own title bar, which
  /// draws this sheet's title row (see [TitleBarHeaderScope]).
  bool _inTitleBar = false;

  /// Inside a desktop window with a title bar — a floating window or a sheet
  /// window. Its glass is then this sheet's background, as it is behind
  /// Settings, instead of a fill or the app background of its own.
  bool _inWindow = false;

  /// Whether the header is drawn edge to edge with square corners, as the
  /// desktop shell draws a tab's. True for a sheet hosted in the right
  /// sidebar, where the inset pill of the phone layout left a floating bar
  /// adrift in a fixed column.
  bool _flushHeader = false;

  /// Whether the app-bar row belongs to this sheet's own header.
  bool get _ownsAppBar => !_hostDrawsChrome;

  /// The back step of the desktop sidebar panel this sheet is open in, which
  /// it has claimed (see [SidebarPanelBack]); null outside a panel.
  SidebarPanelBack? _panelBack;

  /// Signature of the header content last published to a chrome-drawing host,
  /// so a rebuild only republishes when something visible actually changed —
  /// republishing unconditionally would rebuild the host, which rebuilds this
  /// sheet, which would republish again.
  String? _publishedChromeSignature;

  /// Cached so it can be used safely in [dispose].
  ShellHeaderRegistry? _headerRegistry;

  bool _keyboardOpen = false;

  /// Height the on-screen keyboard adds on top of [_heightN], capped at
  /// fullscreen.
  ///
  /// The sheet used to answer a keyboard by tweening its own height to
  /// fullscreen (and back on hide) over 350 ms. That tween ran *alongside* the
  /// keyboard's inset animation, which has its own duration and curve, so the
  /// body was resized twice per toggle by two desynchronised motions: content
  /// slid up with the inset, then again with the sheet, and any list that was
  /// scrolled to its end re-clamped its offset on every frame in between. It
  /// read as a flicker — most visibly in the Memory sheet's Summary tab, the
  /// one place in that sheet with text fields.
  ///
  /// Tracking the inset instead keeps the two in lockstep: the sheet grows by
  /// exactly what the keyboard covers, so the visible body neither shrinks nor
  /// is animated a second time, and it returns to its previous height as the
  /// keyboard retracts.
  double _kbLift = 0;

  /// Whether [_kbLift] is currently following the inset. Cleared by
  /// [_commitKeyboardLift] once the user takes the height over by hand.
  bool _kbAnchored = false;

  /// Sub-pixel slack for the measured header base. Subtracting the animated
  /// top pad back out of a measured height cannot be exact in binary floating
  /// point, and a base that wobbles in the last bits would republish the body's
  /// inset — and rebuild every body that reads it — on every frame of a resize.
  static const double _kHeaderBaseEpsilon = 0.01;

  /// Top padding the header was last built with, so [_measureHeader] can
  /// subtract exactly what that frame added instead of re-deriving it from a
  /// height that may already have ticked on — which made the padding-free base
  /// oscillate by a few pixels per frame during any resize.
  double _headerTopPad = 0;

  late AnimationController _ctrl;
  Animation<double>? _anim;

  final _headerKey = GlobalKey();
  double _headerH = 0;

  /// Measured header height minus the animated status-bar padding, so the
  /// body's top inset can follow the height notifier during drags/snaps
  /// without waiting for the next post-frame re-measure.
  double _headerBaseH = 0;

  double _dragStartY = 0;
  double _dragStartH = 0;

  bool get _effectiveShowHandle => widget.showHandle && _inModalSheet;

  double _collapsed(BuildContext ctx) {
    final h = MediaQuery.of(ctx).size.height;
    if (!_inModalSheet) return h;
    final f = widget.collapsedFraction;
    if (f != null) return h * f.clamp(0.0, 1.0);
    return h * 0.85;
  }

  double _full(BuildContext ctx) => MediaQuery.of(ctx).size.height;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _headerH = _estimateHeaderHeight();
    _headerBaseH = _headerH;
  }

  /// 0 → collapsed, 1 → fully expanded, for a given sheet height.
  double _t(double height) {
    final collapsed = _collapsed(context);
    final full = _full(context);
    if (full <= collapsed) return 0.0;
    return ((height - collapsed) / (full - collapsed)).clamp(0.0, 1.0);
  }

  /// Animated status-bar padding above the header (grows as the sheet
  /// approaches fullscreen).
  double _topPad(double height) =>
      MediaQueryData.fromView(View.of(context)).padding.top * _t(height);

  /// Lets the route below stop painting while this sheet covers the screen.
  ///
  /// A modal sheet's route is not opaque — it cannot be, since a half-height
  /// sheet shows the screen behind it through the barrier — so Flutter keeps
  /// painting that screen on every frame, blurs and all, even when the sheet is
  /// expanded over it and none of it can be seen. That is why a modal sheet can
  /// cost *more* than a full-screen route, which occludes and stops the work.
  ///
  /// Marking the route's barrier entry opaque takes everything below it off
  /// stage. It is only true while the sheet genuinely covers the screen, and it
  /// is re-checked on every height change, so a drag that opens a gap puts the
  /// screen back before it can be seen through one.
  ///
  /// The entrance animation is not at risk: [TransitionRoute] forces this entry
  /// non-opaque for as long as its animation is running and only writes the
  /// route's own value when it completes, which is why this re-applies after
  /// that and never during.
  void _syncRouteOcclusion() {
    if (!_inModalSheet || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || route.overlayEntries.isEmpty) return;
    final animation = route.animation;
    final box = context.findRenderObject() as RenderBox?;
    // Measure what this sheet actually covers rather than reasoning about it:
    // a bottom sheet is capped at 640 logical pixels wide, so on a tablet or a
    // desktop window it leaves the barrier showing down both sides however tall
    // it is, and a `fitContent` sheet never reaches the top at all.
    final covers =
        animation != null &&
        animation.isCompleted &&
        box != null &&
        box.hasSize &&
        _coversScreen(box);
    final entry = route.overlayEntries.first;
    if (entry.opaque != covers) entry.opaque = covers;
    _occluded = covers ? entry : null;
  }

  bool _coversScreen(RenderBox box) {
    final screen = MediaQuery.sizeOf(context);
    final origin = box.localToGlobal(Offset.zero);
    const slack = 0.5;
    return origin.dx <= slack &&
        origin.dy <= slack &&
        origin.dx + box.size.width >= screen.width - slack &&
        origin.dy + box.size.height >= screen.height - slack;
  }

  /// Schedules [_syncRouteOcclusion] for after this frame: it changes the
  /// overlay's state, which cannot be done while the overlay is building.
  void _scheduleOcclusionSync() {
    if (!_inModalSheet || _occlusionSyncScheduled) return;
    _occlusionSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _occlusionSyncScheduled = false;
      _syncRouteOcclusion();
    });
  }

  bool _occlusionSyncScheduled = false;
  Animation<double>? _routeAnimation;

  /// The barrier entry this sheet marked opaque, so it can be handed back.
  OverlayEntry? _occluded;

  void _onRouteAnimationStatus(AnimationStatus status) =>
      _scheduleOcclusionSync();

  /// [base] plus the keyboard lift, never past fullscreen.
  double _lifted(double base) {
    if (_kbLift <= 0) return base;
    final full = _full(context);
    final lifted = base + _kbLift;
    return lifted > full ? full : lifted;
  }

  /// Folds the keyboard's share of the current height into [_heightN] and stops
  /// tracking the inset, so a drag or a snap started while the keyboard is up
  /// moves the sheet 1:1 instead of fighting the lift. The lift re-arms on the
  /// next time the keyboard comes up.
  void _commitKeyboardLift() {
    if (!_kbAnchored) return;
    final lifted = _lifted(_currentHeight);
    _kbAnchored = false;
    _kbLift = 0;
    _currentHeight = lifted;
    final expanded = lifted >= _full(context);
    if (expanded != _expanded) {
      setState(() => _expanded = expanded);
    }
  }

  double _estimateHeaderHeight() {
    if (!_hasHeader) {
      return 0;
    }
    double h = 0;
    if (_effectiveShowHandle) {
      h += 24;
    }
    if (_hasAppBarRow) {
      h += _inModalSheet ? 52 : 56;
    }
    if (widget.tabs.isNotEmpty) {
      h += 46;
    }
    if (_headerBottom != null) {
      h += 52;
    }
    return h;
  }

  void _measureHeader() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) {
        return;
      }
      final h = box.size.height;
      // The measured box includes the animated top padding; keep the raw
      // value for the blur strip and the padding-free base for the body inset.
      final base = h - _headerTopPad;
      final baseMoved = (base - _headerBaseH).abs() > _kHeaderBaseEpsilon;
      if (h == _headerH && !baseMoved) return;
      setState(() {
        _headerH = h;
        // Only when the header's own content actually changed height: this is
        // the value the body's inset is published from.
        if (baseMoved) _headerBaseH = base;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _inModalSheet = route is ModalBottomSheetRoute;
    // [TransitionRoute] rewrites the barrier entry's opacity on every status
    // change, so the occlusion below has to be re-applied after it settles.
    final routeAnimation = route?.animation;
    if (!identical(routeAnimation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = routeAnimation;
      _routeAnimation?.addStatusListener(_onRouteAnimationStatus);
    }
    // A modal bottom sheet is mounted on the root navigator, above any host,
    // so it always keeps its own header.
    _inTitleBar =
        !_inModalSheet &&
        !DetachedShellHost.of(context) &&
        TitleBarHeaderScope.of(context);
    _inWindow = !_inModalSheet && DetachedShellHost.drawsChrome(context);
    _hostDrawsChrome = _inWindow || _inTitleBar;
    // Hosted in the desktop right sidebar: a panel filling a fixed column, not
    // a sheet floating over a phone screen. Its header runs edge to edge with
    // square corners there, the way the desktop shell paints a tab's header —
    // the inset pill was left over from the phone layout.
    _flushHeader =
        !_inModalSheet && DetachedShellHost.of(context) && !_hostDrawsChrome;
    _syncHeaderSuppression();
    _publishChromeHeader();
    if (!_heightInit) {
      _currentHeight = (widget.startExpanded || !_inModalSheet)
          ? _full(context)
          : _collapsed(context);
      _expanded = widget.startExpanded || !_inModalSheet;
      _heightInit = true;
    }
  }

  /// When presented as a fullscreen route (not a modal bottom sheet), this
  /// sheet draws its own header, so it suppresses the shell's persistent header
  /// for the branch it lives in. A modal bottom sheet leaves the host screen's
  /// header visible behind it and must not suppress.
  void _syncHeaderSuppression() {
    // A sheet hosted in the desktop sidebar or floating window belongs to no
    // branch — suppressing "the current route's" branch there would hide the
    // header of the unrelated screen in the middle column.
    final branch = _inModalSheet || DetachedShellHost.of(context) || _inTitleBar
        ? null
        : widget.shellBranchIndex ?? _branchForCurrentRoute();
    if (branch == _suppressedBranch) return;
    _headerRegistry ??= ref.read(shellHeaderProvider.notifier);
    final notifier = _headerRegistry!;
    _suppressedBranch = branch;
    // Deferred: didChangeDependencies runs during the build phase, where
    // modifying a provider is forbidden.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (branch == null) {
        notifier.remove(this);
      } else if (mounted && _suppressedBranch == branch) {
        notifier.publish(this, branch, const ShellHeaderConfig(hidden: true));
      }
    });
  }

  /// Hands the header to a host that draws its own title bar (the desktop
  /// floating window), so the window shows this sheet's title and actions
  /// while the sheet itself draws no app-bar row.
  ///
  /// The claim goes under the host's pseudo-branch rather than a real shell
  /// branch: the sheet is mounted outside the branch navigators, and the
  /// window resolves that pseudo-branch for exactly this purpose.
  void _publishChromeHeader() {
    // Cached for [dispose], where reading `ref` is unsafe.
    final ShellHeaderRegistry registry = ref.read(shellHeaderProvider.notifier);
    _headerRegistry = registry;
    if (!_hostDrawsChrome) {
      if (_publishedChromeSignature == null) return;
      _publishedChromeSignature = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => registry.remove(this),
      );
      return;
    }
    // Each floating window hands its own pseudo-branch down; a sheet window
    // uses the shared one.
    // The title bar reads the branch of the route it is at.
    final branch =
        DetachedShellHost.chromeBranchOf(context) ??
        (_inTitleBar
            ? widget.shellBranchIndex ?? titleBarHeaderBranchFor(context)
            : kDetachedChromeBranch);
    final signature = '$branch|${_chromeSignature()}';
    if (signature == _publishedChromeSignature) return;
    _publishedChromeSignature = signature;
    // Deferred: this runs during the build phase, where modifying a provider
    // is forbidden — and the host rebuilds on the claim, so it must not be
    // touched while it is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _publishedChromeSignature != signature) return;
      registry.publish(
        this,
        branch,
        ShellHeaderConfig(
          title: _title,
          titleWidget: _titleWidget,
          // Offered to hosts that walk the sheet's own navigation from their
          // title bar (the glossary window); read live, like the actions.
          showBack: _showBack,
          onBack: _showBack ? _onChromeBack : null,
          innerBack: widget.innerBack == null ? null : _onChromeInnerBack,
          actions: [
            for (var i = 0; i < widget.actions.length; i++)
              _ChromeHeaderAction(owner: this, index: i),
          ],
        ),
      );
    });
  }

  /// What the host's title bar shows, flattened. Only a change here is worth a
  /// republish; the callbacks themselves are read live by
  /// [_ChromeHeaderAction], so they never go stale between publishes.
  String _chromeSignature() {
    final buffer = StringBuffer(_title ?? '')
      ..write(
        '|${_titleWidget?.runtimeType}|$_showBack'
        '|${widget.innerBack != null}',
      );
    for (final action in widget.actions) {
      final icon = action.icon;
      buffer.write(
        '|${action.tooltip}|${action.color?.toARGB32()}'
        '|${icon is Icon ? icon.icon?.codePoint : icon.runtimeType}',
      );
    }
    return buffer.toString();
  }

  /// The back button of a host's title bar: the sheet's current [onBack], or
  /// popping its route, exactly like its own header's back button.
  void _onChromeInnerBack() {
    if (mounted) widget.innerBack?.call();
  }

  /// Back from the strip beside the sidebar panel this sheet is open in: the
  /// sheet's own back step, or closing the panel.
  void _onPanelBack() {
    if (!mounted) return;
    final onBack = widget.onBack;
    if (onBack != null) {
      onBack();
    } else {
      SidebarPanelScope.maybeOf(context)?.onClose();
    }
  }

  void _onChromeBack() {
    if (!mounted) return;
    final onBack = widget.onBack;
    if (onBack != null) {
      onBack();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Branch index of the shell this sheet currently lives in, or null when the
  /// sheet is hosted outside GoRouter.
  ///
  /// A [SheetView] can be presented three ways: a GoRouter page (has a
  /// [GoRouterState]), a modal bottom sheet (handled by the caller), or a plain
  /// [MaterialPageRoute] pushed with `Navigator.push` — e.g. the lorebook
  /// editor opened from the lorebook list. In that last case there is no
  /// [GoRouterState] above the context and [GoRouterState.of] throws a
  /// [GoError] (this version of go_router has no `maybeOf`). There's no shell
  /// header to suppress there, so treat it as no branch instead of crashing.
  int? _branchForCurrentRoute() {
    try {
      return shellBranchForLocation(GoRouterState.of(context).uri.toString());
    } on GoError {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant SheetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publishChromeHeader();
  }

  @override
  void dispose() {
    final registry = _headerRegistry;
    if (registry != null &&
        (_suppressedBranch != null || _publishedChromeSignature != null)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => registry.remove(this),
      );
    }
    _panelBack?.release(this);
    _anim?.removeListener(_onTick);
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    // Hand the screen below back before going away. The route's own reverse
    // transition does this too; this covers a sheet torn down without one.
    _occluded?.opaque = false;
    _occluded = null;
    _ctrl.dispose();
    _fallbackScrollController.dispose();
    _heightN.dispose();
    super.dispose();
  }

  void _toggle() {
    if (widget.fitContent) return;
    // Commit first, so "expanded" means what the user sees when they tap the
    // handle: a sheet the keyboard has lifted to fullscreen collapses on the
    // first tap instead of swallowing it.
    _commitKeyboardLift();
    final target = _expanded ? _collapsed(context) : _full(context);
    _animateTo(target, expanding: !_expanded);
  }

  Future<void> _expandFully() async {
    if (!mounted || !_inModalSheet || widget.fitContent || _expanded) return;
    _animateTo(_full(context), expanding: true);
    await _ctrl.forward().orCancel.catchError((_) {});
  }

  void _animateTo(double target, {required bool expanding}) {
    _commitKeyboardLift();
    final start = _currentHeight;
    _anim?.removeListener(_onTick);
    _anim = Tween(begin: start, end: target).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
    )..addListener(_onTick);
    _ctrl.forward(from: 0);
    setState(() => _expanded = expanding);
  }

  // Height ticks go through the ValueNotifier only — no setState, so the
  // sheet subtree is not rebuilt on every animation/drag frame.
  void _onTick() => _currentHeight = _anim!.value;

  void _onDragStart(DragStartDetails d) {
    _commitKeyboardLift();
    _ctrl.stop();
    _anim?.removeListener(_onTick);
    _dragStartY = d.globalPosition.dy;
    _dragStartH = _currentHeight;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final dy = d.globalPosition.dy - _dragStartY;
    final minHeight = _collapsed(context) * 0.3;
    _currentHeight = (_dragStartH - dy).clamp(
      minHeight,
      widget.fitContent ? _collapsed(context) : _full(context),
    );
  }

  /// Closes the sheet after a drag-down. pop(), not maybePop(): flinging the
  /// sheet away is an explicit dismissal, so it closes the whole sheet even
  /// when [SheetView.canPop] is false because the body has an inner state a
  /// *back* press would step out of first.
  ///
  /// With [SheetView.confirmDismiss] the sheet first settles back where it was,
  /// so the question is asked over an open sheet rather than a half-dragged one.
  Future<void> _dismiss() async {
    final confirm = widget.confirmDismiss;
    if (confirm == null) {
      Navigator.of(context).pop();
      return;
    }
    _animateTo(
      _expanded ? _full(context) : _collapsed(context),
      expanding: _expanded,
    );
    if (await confirm() && mounted) Navigator.of(context).pop();
  }

  void _onDragEnd(DragEndDetails d) {
    final vy = d.velocity.pixelsPerSecond.dy;
    final collapsed = _collapsed(context);
    final full = _full(context);
    final mid = (collapsed + full) / 2;

    if (widget.fitContent) {
      if (vy > 600 || _currentHeight < collapsed * 0.6) {
        _dismiss();
      } else {
        _animateTo(collapsed, expanding: false);
      }
      return;
    }

    if (vy < -600 || (_currentHeight > mid && vy <= 600)) {
      _animateTo(full, expanding: true);
    } else if (vy > 600 || _currentHeight < collapsed * 0.6) {
      _dismiss();
    } else {
      _animateTo(
        _currentHeight >= mid ? full : collapsed,
        expanding: _currentHeight >= mid,
      );
    }
  }

  /// Whether this sheet draws the title/back/actions row itself. False when a
  /// chrome-drawing host renders it in its own title bar instead.
  bool get _hasAppBarRow =>
      _ownsAppBar &&
      (_title != null ||
          _titleWidget != null ||
          _showBack ||
          widget.actions.isNotEmpty);

  /// Colour of the scrim the body fades under the pinned header. In a window
  /// it is the glass's own, so the strip reads as part of the window rather
  /// than as a band of the app surface across it.
  Color _headerScrimColor(BuildContext context) =>
      _inWindow ? context.cs.surfaceContainerHighest : context.cs.surface;

  /// The header rows under the app bar carry their own side gutter: the
  /// outer one is dropped when the header is flush or the bar is flat.
  bool get _gutter => _flushHeader || GlazeAppBar.ownsGutter(context);

  bool get _hasHeader =>
      _hasAppBarRow ||
      widget.tabs.isNotEmpty ||
      _headerBottom != null ||
      _effectiveShowHandle;

  /// Whether the body should be centred in the frame it fills — a [fitContent]
  /// body a desktop window was asked to centre ([SheetView.centerContent]).
  bool get _centerBody =>
      widget.fitContent && _inWindow && widget.centerContent;

  /// The [SheetViewEmbed] this sheet is drawn in, if any.
  SheetViewEmbed? _embed;

  /// Embedded with nothing of its own to step back from: the host's title
  /// and no back button.
  bool get _atEmbedRoot => _embed != null && widget.canPop;

  String? get _title =>
      _atEmbedRoot ? (_embed!.title ?? widget.title) : widget.title;

  Widget? get _titleWidget =>
      _atEmbedRoot && _embed!.title != null ? null : widget.titleWidget;

  bool get _showBack => !_atEmbedRoot && widget.showBack;

  Widget? get _headerBottom {
    final below = _embed?.below;
    final own = widget.headerBottom;
    if (below == null) return own;
    if (own == null) return below;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [below, const SizedBox(height: 12), own],
    );
  }

  @override
  Widget build(BuildContext context) {
    final embed = context.dependOnInheritedWidgetOfExactType<SheetViewEmbed>();
    _embed = embed == null || embed._clear ? null : embed;
    final sheet = _build(context);
    // A sheet inside this one is not embedded.
    return _embed == null ? sheet : SheetViewEmbed.clear(child: sheet);
  }

  Widget _build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final batterySaver = ref.watch(
      appSettingsProvider.select((s) => s.value?.batterySaver ?? false),
    );
    final isKeyboardOpen = bottomInset > 0;

    if (isKeyboardOpen != _keyboardOpen) {
      _keyboardOpen = isKeyboardOpen;
      // A keyboard on its way up re-arms the lift; one that is gone drops it.
      // A fitContent sheet is sized by its body, and a fullscreen route has no
      // room to grow, so neither ever lifts.
      _kbAnchored = isKeyboardOpen && _inModalSheet && !widget.fitContent;
    }
    // Read every frame, not just on the open/close edge: the inset animates,
    // and the sheet has to follow it the whole way up and back down.
    _kbLift = _kbAnchored ? bottomInset : 0;

    // Desktop sheet window: fill the frame the host gives us, with no drag
    // handle (there is nowhere to drag it to), the corner radius owned by the
    // window and the title bar handed to the host via [DetachedShellHost].
    if (GlazeSheetWindowScope.of(context)) {
      return _buildWindow(context, bottomInset, batterySaver);
    }

    if (!_inModalSheet) {
      if (_hasHeader) {
        _measureHeader();
      }

      // pop(), not maybePop(): this runs inside the PopScope below whose
      // canPop is false whenever showBack is true. maybePop() would re-enter
      // onPopInvokedWithResult and spin an unbounded microtask loop (freeze).
      // In a sidebar panel back closes the panel: there is no route of this
      // sheet's own to pop, and popping would take the app's page with it.
      final panel = SidebarPanelScope.maybeOf(context);
      final backHandler =
          widget.onBack ?? panel?.onClose ?? () => Navigator.of(context).pop();
      // In a panel the back button is the strip's, beside it; it runs this
      // sheet's back step. Claimed on every build, so it is never stale.
      if (!identical(panel?.back, _panelBack)) _panelBack?.release(this);
      _panelBack = panel?.back;
      _panelBack?.claim(this, _onPanelBack);
      // When the sheet is rendered as a page route inside the Shell, the
      // GlassNavBar overlaps the body (Shell uses extendBody: true). Inject
      // its measured height into MediaQuery.padding.bottom so the body's
      // ListView can pick it up the same way it consumes paddingOf(...).top.
      // navHeight already includes the system safe-area inset (the nav bar
      // pads its own bottom by 16 + bottomPad), so use max() — not addition —
      // to avoid double-counting the inset on screens outside the Shell.
      final navHeight = ref.watch(navHeightProvider);

      final routeScaffold = Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(
              child: Builder(
                builder: (context) {
                  final mediaQuery = MediaQuery.of(context);
                  // A flush header has no inset pill to clear, so the body
                  // starts right under its rule.
                  final extraTop = _hasHeader
                      ? (mediaQuery.padding.top +
                            (_flushHeader ? 0 : 10) +
                            _headerH)
                      : mediaQuery.padding.top;
                  final newPadding = mediaQuery.padding.copyWith(
                    top: extraTop,
                    bottom: navHeight > mediaQuery.padding.bottom
                        ? navHeight
                        : mediaQuery.padding.bottom,
                  );

                  final innerChild = Padding(
                    padding: widget.bodyPadding ?? EdgeInsets.zero,
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: isKeyboardOpen ? bottomInset + 10 : 0,
                      ),
                      child: _centerBody
                          ? Center(child: widget.body)
                          : widget.body,
                    ),
                  );

                  return TopEdgeBlur(
                    enabled: _hasHeader && !batterySaver,
                    height: _hasHeader ? extraTop + 8 : 0,
                    sigma: 24,
                    // A chrome-drawing host (a floating window) renders the
                    // title row in its own title bar, leaving this sheet with no
                    // header to back — so it must not paint the scrim band.
                    tintColor: _hasHeader
                        ? _headerScrimColor(context).withValues(alpha: 0.88)
                        : null,
                    child: MediaQuery(
                      data: mediaQuery.copyWith(padding: newPadding),
                      child: _MaybeScrollbar(
                        controller:
                            widget.scrollController ??
                            _fallbackScrollController,
                        child: innerChild,
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_hasHeader)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GlazeFlatBarFrame(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: GlazeAppBar.padding(
                        context,
                        flush: _flushHeader,
                      ),
                      child: KeyedSubtree(
                        key: _headerKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_hasAppBarRow)
                              GlazeAppBar(
                                title: _title,
                                titleWidget: _titleWidget,
                                // A panel's back button is the strip's.
                                showBack: _showBack && panel == null,
                                showLeading: panel == null,
                                onBack: widget.onBack,
                                borderRadius: _flushHeader
                                    ? BorderRadius.zero
                                    : const BorderRadius.all(
                                        Radius.circular(20),
                                      ),
                                // Flush in a sidebar under the app's title bar,
                                // the bar's edge, the sidebar's divider and the
                                // window's edge already frame three sides.
                                border: _flushHeader && usesCustomAppTitleBar
                                    ? Border(
                                        bottom: BorderSide(
                                          color: context.cs.outlineVariant,
                                        ),
                                      )
                                    : null,
                                actions: widget.actions.map((action) {
                                  return _HeaderIconButton(
                                    onPressed: action.onPressed,
                                    tooltip: action.tooltip,
                                    foregroundColor:
                                        action.color ?? context.cs.primary,
                                    child: action.icon,
                                  );
                                }).toList(),
                              ),
                            if (widget.tabs.isNotEmpty)
                              Padding(
                                // The outer gutter is dropped when flush, so the
                                // rows below the app bar carry their own.
                                padding: EdgeInsets.only(
                                  top: 12,
                                  left: _gutter ? 16 : 0,
                                  right: _gutter ? 16 : 0,
                                ),
                                child: Row(
                                  children: widget.tabs
                                      .map(
                                        (tab) => Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                            ),
                                            child: _SheetTabButton(
                                              tab: tab,
                                              active:
                                                  widget.activeTabId == tab.id,
                                              onTap:
                                                  widget.onTabSelected == null
                                                  ? null
                                                  : () => widget.onTabSelected!(
                                                      tab.id,
                                                    ),
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                            if (_headerBottom != null)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: 12,
                                  left: _gutter ? 16 : 0,
                                  right: _gutter ? 16 : 0,
                                ),
                                child: _headerBottom!,
                              ),
                            // Flush, the body starts right under the header, so
                            // the rows below the app bar keep their gap from it.
                            if (_gutter &&
                                (widget.tabs.isNotEmpty ||
                                    _headerBottom != null))
                              const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.floating != null)
              Positioned.fill(child: widget.floating!),
            if (widget.floatingActionButton != null)
              Positioned(
                right: 16,
                bottom:
                    16 + MediaQuery.of(context).padding.bottom + bottomInset,
                child: widget.floatingActionButton!,
              ),
          ],
        ),
      );

      // Under the title bar the column hides the strip a title row would
      // take, and this sheet draws none: start below that strip.
      final page = _inTitleBar
          ? Padding(
              padding: const EdgeInsets.only(top: kTitleBarHiddenHeaderHeight),
              child: routeScaffold,
            )
          : routeScaffold;
      return PopScope(
        canPop: !_showBack,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          backHandler();
        },
        // A window or a sidebar panel shows its own glass instead.
        child: widget.showRouteBackground && !_inWindow && panel == null
            ? GlazeBackground(child: page)
            : page,
      );
    }

    if (_hasHeader) {
      _measureHeader();
    }

    // Solid opaque background. The previous surface-alpha-0.8 +
    // sigma-20 BackdropFilter variant cost a full-width backdrop blur on
    // every frame the sheet moved or resized, and over dark themes the 20%
    // show-through read as a solid fill anyway.
    final content = _sheetContent(
      context,
      bottomInset,
      batterySaver,
      opaque: true,
    );

    // pop(), not maybePop(): a body that blocks the pop (canPop false) handles
    // the back event in onBack, and maybePop() would re-enter this callback.
    final sheetBackHandler = widget.onBack ?? () => Navigator.of(context).pop();

    return PopScope(
      canPop: widget.canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        sheetBackHandler();
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: widget.fitContent
              ? _full(context) * 0.95
              : double.infinity,
        ),
        child: ValueListenableBuilder<double>(
          valueListenable: _heightN,
          child: content,
          builder: (context, height, child) {
            // Every height change can open or close the gap the screen below
            // would show through.
            _scheduleOcclusionSync();
            return SizedBox(
              height: widget.fitContent ? null : _lifted(height),
              child: ClipRRect(
                // Constant, so the sheet keeps its rounded top edge when
                // expanded to full height. It used to taper to 0 on the way up,
                // which made a sheet opened by tapping the handle end as a
                // square-cornered slab flush against the status bar.
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(
                    context.glazeRadius(_kSheetCornerRadius),
                  ),
                ),
                child: DecoratedBox(
                  // Foreground, so the pinned header's scrim cannot cover it.
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(
                        context.glazeRadius(_kSheetCornerRadius),
                      ),
                    ),
                    border: glazeSheetBorder(context),
                  ),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Body for a sheet hosted inside a desktop window. The window owns the size
  /// and corner radius, so this fills the slot and lets the chrome-drawing host
  /// render the title/actions row; only the tabs / [headerBottom] / body remain.
  Widget _buildWindow(
    BuildContext context,
    double bottomInset,
    bool batterySaver,
  ) {
    if (_hasHeader) {
      _measureHeader();
    }
    // pop(), not maybePop(): matches the route branch — a body that blocks the
    // pop handles the back event in [onBack] itself.
    final backHandler = widget.onBack ?? () => Navigator.of(context).pop();
    return PopScope(
      canPop: widget.canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        backHandler();
      },
      child: SizedBox.expand(
        // With a title bar, on the window's glass (see [_inWindow]); a
        // chrome-less window has nothing behind it and keeps its fill.
        child: _sheetContent(
          context,
          bottomInset,
          batterySaver,
          opaque: !_inWindow,
        ),
      ),
    );
  }

  Widget _sheetContent(
    BuildContext context,
    double bottomInset,
    bool batterySaver, {
    bool opaque = false,
  }) {
    final isKeyboardOpen = _keyboardOpen;
    // Everything in the body sits on the fill below and nothing in it overlaps
    // anything else, so while that fill is opaque a glass surface in here has
    // one flat colour behind it: its blur would hand back the colour already
    // there, for a backdrop read and a render target per card. The header is
    // deliberately left out — it is painted over the scrolling body, and its
    // blur is real (and is [TopEdgeBlur]'s, not a surface's).
    final body = FlatBackdrop(
      color: opaque ? context.cs.surface : null,
      child: _buildBodyChild(
        context,
        bottomInset,
        isKeyboardOpen,
        batterySaver,
      ),
    );
    return ColoredBox(
      color: _inWindow
          ? Colors.transparent
          : context.cs.surface.withValues(alpha: opaque ? 1.0 : 0.8),
      // This fill is what the sheet's content sits on, not the app background,
      // so nothing inside may sample a baked app backdrop — it would paint the
      // background straight over this surface. See [CardBackdrop].
      child: CardBackdrop.closed(
        child: Stack(
          children: [
            _bodyLayer(body),

            // Interactive header — rendered above the gradient so buttons
            // and drag handle are unobscured and fully hittable.
            if (_hasHeader)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                // Glass in the header (the segmented control) composites
                // against the header's own scrim instead of blurring what is
                // behind it. Its blur was redundant where [TopEdgeBlur] is at
                // full strength — over content already blurred at sigma 24,
                // dropping it moves 1-2/255 — but the strip's gradient fades
                // that out over its lower half, which is exactly where the
                // control sits, so the blur was doing real work on sharp
                // content there and cost two backdrop passes a frame for it.
                // Solid is the trade: the control reads as a panel on the
                // header rather than as a window onto the list.
                child: FlatBackdrop(
                  color: opaque ? context.cs.surface : null,
                  child: KeyedSubtree(
                    key: _headerKey,
                    child: ValueListenableBuilder<double>(
                      valueListenable: _heightN,
                      child: _SheetViewHeader(
                        showAppBar: _hasAppBarRow,
                        title: _title,
                        titleWidget: _titleWidget,
                        showBack: _showBack,
                        onBack: widget.onBack,
                        actions: widget.actions,
                        tabs: widget.tabs,
                        activeTabId: widget.activeTabId,
                        onTabSelected: widget.onTabSelected,
                        headerBottom: _headerBottom,
                        showHandle: _effectiveShowHandle,
                        expanded: _expanded,
                        onHandleTap: _toggle,
                        onDragStart: widget.fitContent ? null : _onDragStart,
                        onDragUpdate: widget.fitContent ? null : _onDragUpdate,
                        onDragEnd: widget.fitContent ? null : _onDragEnd,
                      ),
                      builder: (context, height, header) {
                        // Recorded so _measureHeader subtracts exactly what this
                        // frame added.
                        _headerTopPad = _topPad(_lifted(height));
                        return Padding(
                          padding: EdgeInsets.only(top: _headerTopPad),
                          child: header,
                        );
                      },
                    ),
                  ),
                ),
              ),
            if (widget.floating != null)
              Positioned.fill(child: widget.floating!),
            if (widget.floatingActionButton != null)
              Positioned(
                right: 16,
                bottom:
                    16 + MediaQuery.of(context).padding.bottom + bottomInset,
                child: widget.floatingActionButton!,
              ),
          ],
        ),
      ),
    );
  }

  /// The body layer of the sheet's [Stack].
  ///
  /// A full-height body fills the slot. A [fitContent] body packs against the
  /// top of it — unless a screen asked to centre it ([SheetView.centerContent])
  /// and this sheet is inside a desktop window, where the body then sits in the
  /// middle of the frame with the leftover space split above and below.
  Widget _bodyLayer(Widget body) {
    if (!widget.fitContent || _centerBody) {
      return Positioned.fill(child: _centerBody ? Center(child: body) : body);
    }
    return body;
  }

  Widget _buildBodyChild(
    BuildContext context,
    double bottomInset,
    bool isKeyboardOpen,
    bool batterySaver,
  ) {
    // TopEdgeBlur stays mounted permanently and is merely toggled via
    // `enabled`, so the scroll body's Element (and any focused TextField's
    // FocusNode) survives interaction/battery-saver transitions without
    // GlobalKey tricks.
    // The scrim only backs chrome this sheet pins over the body. A
    // chrome-drawing host (a desktop sheet window) renders the title row in its
    // own title bar, so the sheet has no header of its own — yet its cached
    // `_headerH` is still the estimate made before the host was known, which
    // painted a stale tint band across the top of the window. No pinned header,
    // no tint.
    return TopEdgeBlur(
      enabled: widget.enableHeaderBlur && _hasHeader && !batterySaver,
      height: _hasHeader ? _headerH + 8 : 0,
      sigma: 24,
      tintColor: _hasHeader
          ? _headerScrimColor(context).withValues(alpha: 0.88)
          : null,
      child: _buildScrollConfig(context, bottomInset, isKeyboardOpen),
    );
  }

  Widget _buildScrollConfig(
    BuildContext context,
    double bottomInset,
    bool isKeyboardOpen,
  ) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Builder(
        builder: (context) {
          final mediaQuery = MediaQuery.of(context);

          // The nav-bar inset is delivered through MediaQuery.padding.bottom
          // (below), not as an outer Padding around the body. That way a
          // scrollable body (ListView &co, which auto-consumes the inset, or a
          // body that reads MediaQuery.paddingOf(context).bottom itself) treats
          // it as *scroll content* padding: the viewport keeps reaching the
          // sheet's bottom edge, so list rows stay visible scrolling behind the
          // nav bar, while the last row still rests above it. An outer Padding
          // instead shrinks the viewport and leaves a dead strip below the
          // list — and double-counts for bodies that already read the inset.
          // fitContent sheets keep the bare inset (their bodies add their own
          // margin); other sheets get inset + a small margin.
          final navInset = widget.fitContent
              ? mediaQuery.padding.bottom
              : mediaQuery.padding.bottom + 16;

          final innerChild = Padding(
            padding: widget.bodyPadding ?? EdgeInsets.zero,
            // The keyboard is a hard occlusion, so it stays an outer inset:
            // content is lifted wholesale above it (a dead strip behind the
            // keyboard is correct). The nav-bar inset does not — see above.
            child: Padding(
              padding: EdgeInsets.only(
                bottom: isKeyboardOpen ? bottomInset + 16 : 0,
              ),
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: widget.fitContent ? 1.0 : null,
                child: RepaintBoundary(
                  child: SizedBox(width: double.infinity, child: widget.body),
                ),
              ),
            ),
          );

          final scrollChild = _MaybeScrollbar(
            controller: widget.scrollController ?? _fallbackScrollController,
            child: innerChild,
          );

          // The header inset the body reads stays put; the status-bar pad
          // that grows as the sheet approaches fullscreen is applied around it
          // as an outer inset instead of being folded into it.
          //
          // Folded in, it changed the MediaQuery on every frame of a resize,
          // and every body that reads the inset rebuilt with it — for a big
          // form whose list is built eagerly (the API sheet) that is a full
          // widget-tree rebuild per frame of the keyboard animation, which is
          // what dropped frames there. As an outer inset it costs the relayout
          // the body pays anyway, and nothing rebuilds. The body still starts
          // at the same place: the header carries the same pad above its own
          // content.
          final insetBody = MediaQuery(
            data: mediaQuery.copyWith(
              padding: mediaQuery.padding.copyWith(
                top: _hasHeader ? _headerBaseH : 0.0,
                bottom: navInset,
              ),
            ),
            child: scrollChild,
          );

          return ValueListenableBuilder<double>(
            valueListenable: _heightN,
            child: insetBody,
            builder: (context, height, child) => Padding(
              padding: EdgeInsets.only(top: _topPad(_lifted(height))),
              child: child!,
            ),
          );
        },
      ),
    );
  }
}

class _SheetViewHeader extends StatelessWidget {
  /// False when the host draws the title/back/actions row itself, leaving this
  /// header with only the handle, tabs and [headerBottom].
  final bool showAppBar;
  final String? title;
  final Widget? titleWidget;
  final bool showBack;
  final VoidCallback? onBack;
  final List<SheetViewAction> actions;
  final List<SheetViewTab> tabs;
  final String? activeTabId;
  final ValueChanged<String>? onTabSelected;
  final Widget? headerBottom;
  final bool showHandle;
  final bool expanded;
  final VoidCallback onHandleTap;
  final GestureDragStartCallback? onDragStart;
  final GestureDragUpdateCallback? onDragUpdate;
  final GestureDragEndCallback? onDragEnd;

  const _SheetViewHeader({
    required this.showAppBar,
    this.title,
    this.titleWidget,
    required this.showBack,
    this.onBack,
    required this.actions,
    required this.tabs,
    this.activeTabId,
    this.onTabSelected,
    this.headerBottom,
    required this.showHandle,
    required this.expanded,
    required this.onHandleTap,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHandle)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onHandleTap,
            onVerticalDragStart: onDragStart,
            onVerticalDragUpdate: onDragUpdate,
            onVerticalDragEnd: onDragEnd,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    width: expanded ? 24.0 : 36.0,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: expanded ? 0.6 : 0.35,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (showAppBar)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                // No reserved slot when there is no back button: the title is
                // left-aligned anyway, so an empty 40pt gap in front of it only
                // reads as a misalignment.
                if (showBack) ...[
                  _HeaderIconButton(
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                    child: Icon(
                      Icons.arrow_back,
                      size: 20,
                      color: context.cs.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child:
                      titleWidget ??
                      (title != null
                          ? Text(
                              title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: context.cs.onSurface,
                              ),
                            )
                          : const SizedBox.shrink()),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: actions
                      .map(
                        (action) => Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: _HeaderIconButton(
                            tooltip: action.tooltip,
                            onPressed: action.onPressed,
                            foregroundColor: action.color ?? context.cs.primary,
                            child: action.icon,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        if (tabs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: tabs
                  .map(
                    (tab) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _SheetTabButton(
                          tab: tab,
                          active: activeTabId == tab.id,
                          onTap: onTabSelected == null
                              ? null
                              : () => onTabSelected!(tab.id),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        if (headerBottom != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: headerBottom!,
          ),
      ],
    );
  }
}

/// One of the sheet's actions, rendered in a chrome-drawing host's title bar.
///
/// It keeps the owning state rather than the action itself, and reads the
/// action back on every build: the published claim is only refreshed when the
/// header's visible signature changes, so a captured callback could otherwise
/// outlive the build that created it.
class _ChromeHeaderAction extends StatelessWidget {
  final _SheetViewState owner;
  final int index;

  const _ChromeHeaderAction({required this.owner, required this.index});

  @override
  Widget build(BuildContext context) {
    final actions = owner.widget.actions;
    if (index >= actions.length) return const SizedBox.shrink();
    final action = actions[index];
    return _HeaderIconButton(
      tooltip: action.tooltip,
      onPressed: () {
        final current = owner.widget.actions;
        if (index < current.length) current[index].onPressed();
      },
      foregroundColor: action.color ?? context.cs.primary,
      child: action.icon,
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onPressed;
  final String? tooltip;
  final Color? foregroundColor;

  const _HeaderIconButton({
    required this.child,
    required this.onPressed,
    this.tooltip,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final fg = foregroundColor ?? context.cs.primary;
    final button = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        customBorder: const CircleBorder(),
        onTap: onPressed,
        // At least an icon button's square, and as wide as a wider control
        // needs (a switch): a fixed square let one spill past it, off the edge
        // of a flush header.
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
            maxHeight: 40,
          ),
          child: IconTheme(
            data: IconThemeData(color: fg),
            child: DefaultTextStyle(
              style: TextStyle(color: fg),
              child: Center(widthFactor: 1, heightFactor: 1, child: child),
            ),
          ),
        ),
      ),
    );

    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class _SheetTabButton extends StatelessWidget {
  final SheetViewTab tab;
  final bool active;
  final VoidCallback? onTap;

  const _SheetTabButton({required this.tab, required this.active, this.onTap});

  @override
  Widget build(BuildContext context) {
    final foreground = active
        ? context.cs.primary
        : context.cs.onSurfaceVariant;
    return Material(
      color: active
          ? context.cs.primary.withValues(alpha: 0.12)
          : Colors.white.withValues(alpha: 0.04),
      borderRadius: context.glazeBorderRadius(12),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: context.glazeBorderRadius(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: context.glazeBorderRadius(12),
            border: Border.all(
              color: active
                  ? context.cs.primary.withValues(alpha: 0.28)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (tab.icon != null) ...[
                Icon(tab.icon, size: 18, color: foreground),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  tab.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wraps [child] in a [RawScrollbar] with a persistent thumb, but only
/// when the subtree actually contains a [Scrollable] using the same
/// [controller]. If the child has no matching scrollable (e.g. a static
/// placeholder while async data is loading), the bar is omitted to avoid
/// Flutter's "no ScrollPosition attached" assertion in debug builds.
class _MaybeScrollbar extends StatefulWidget {
  final ScrollController controller;
  final Widget child;
  const _MaybeScrollbar({required this.controller, required this.child});

  @override
  State<_MaybeScrollbar> createState() => _MaybeScrollbarState();
}

class _MaybeScrollbarState extends State<_MaybeScrollbar> {
  bool _hasAttached = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChange);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _MaybeScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_onControllerChange);
      widget.controller.addListener(_onControllerChange);
      _sync();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    super.dispose();
  }

  void _onControllerChange() => _sync();

  void _sync() {
    final has = widget.controller.hasClients;
    if (has != _hasAttached) {
      if (mounted) setState(() => _hasAttached = has);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasAttached) return widget.child;
    return RawScrollbar(
      controller: widget.controller,
      thumbVisibility: true,
      thickness: 6,
      radius: const Radius.circular(3),
      child: widget.child,
    );
  }
}
