import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../shell/desktop/desktop_floating_provider.dart';
import '../shell/shell_header_provider.dart';
import '../shell/title_bar_header.dart';
import '../theme/app_colors.dart';
import '../theme/app_layout.dart';
import '../theme/theme_widgets/theme_element.dart';
import '../theme/screen_style.dart';
import '../theme/ui_scale.dart';
import 'glass_surface.dart';
import 'glaze_background.dart';

/// Hide-on-scroll animation of the floating header. Exposed so overlays that
/// belong TO the header but cannot live inside it (the chat's triggered-entries
/// panel, which is measured by the chat body to inset the message list) can run
/// the exact same curve and travel the exact same distance — header and panel
/// then slide away and come back as one unit instead of drifting apart.
const Duration kGlazeHeaderHideDuration = Duration(milliseconds: 300);
const Curve kGlazeHeaderHideCurve = Curves.easeOutCubic;

/// How far the header slides up when hidden, as a fraction of its own height.
const double kGlazeHeaderHideSlideFactor = 1.5;

/// Fractional [AnimatedSlide] offset for an overlay that hides *with* the
/// header: the y-offset an overlay of [overlayHeight] needs so it travels the
/// same number of PIXELS as a header of [headerHeight].
///
/// [AnimatedSlide] measures its offset in fractions of the child's own size, so
/// reusing [kGlazeHeaderHideSlideFactor] directly would make a tall overlay
/// shoot off proportionally faster than the header and the two would visibly
/// come apart mid-animation. Falls back to the header's own factor until the
/// overlay has been measured ([overlayHeight] still 0).
double glazeHeaderHideSlideFor({
  required double headerHeight,
  required double overlayHeight,
}) => overlayHeight <= 0
    ? kGlazeHeaderHideSlideFactor
    : (headerHeight * kGlazeHeaderHideSlideFactor) / overlayHeight;

/// Scaffold with a floating glassmorphic header — use for screens OUTSIDE
/// the shell (character editor, chat screen, etc.) that need a back button.
///
/// Screens inside the shell (history, character list, menu) build their own
/// header inline in their body since they share the shell's bottom nav.
class GlazeScaffold extends StatefulWidget {
  final String? title;
  final Widget? titleWidget;
  final Widget body;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;
  final bool extendBodyBehindHeader;
  final bool resizeToAvoidBottomInset;
  final bool hideHeader;
  final bool showBackground;

  /// Set by the chat screen, whose body is a full-screen `InAppWebView`, on
  /// the platforms where Flutter cannot blur that WebView itself. The floating
  /// header then drops its Flutter blur and lets an in-WebView CSS strip
  /// reproduce it (see [GlassSurface.blurViaWebView]).
  final bool headerBlurViaWebView;

  /// Shares the header's backdrop capture with the other glass chrome painted
  /// over the same body — the chat's input pill and the circle buttons beside
  /// it (see [GlassSurface.backdropKey]). They sit at opposite edges and never
  /// overlap, so one blur pass serves all of them instead of one each.
  final BackdropKey? headerBackdropKey;

  /// Draws the header edge to edge with square corners, the way the desktop
  /// shell paints a tab's header, instead of as an inset floating pill.
  ///
  /// Chat sets it on desktop so its header matches the Characters tab beside
  /// it; the pill treatment stays everywhere else.
  final bool flushHeader;

  /// False when the screen draws its floating header itself — the chat, whose
  /// header is part of its WebView page. Nothing is drawn in the header's
  /// place then; the title-bar and window cases still publish [title],
  /// [titleWidget] and [actions] as usual. The body starts at the top edge
  /// and keeps the status bar inset, for a header of its own to clear.
  final bool drawHeader;

  /// When true, this scaffold does not draw its own floating header. Instead it
  /// publishes its title/actions/back into the shell's persistent header (see
  /// [shellHeaderProvider]) and reserves the same vertical space. Only set this
  /// for screens that live inside a shell branch (sub-routes of a bottom-nav
  /// tab); standalone pushed routes keep their own header.
  final bool useShellHeader;

  /// The shell branch (bottom-nav tab) this screen belongs to. Required when
  /// [useShellHeader] is true.
  final int? headerBranchIndex;

  /// Wraps the floating header over a body drawn behind it; the chat uses
  /// it to leave room for what plugins draw over the page.
  final Widget Function(Widget header)? headerWrapper;

  const GlazeScaffold({
    super.key,
    this.title,
    this.titleWidget,
    required this.body,
    this.actions,
    this.showBack = true,
    this.onBack,
    this.extendBodyBehindHeader = false,
    this.resizeToAvoidBottomInset = true,
    this.hideHeader = false,
    this.showBackground = true,
    this.useShellHeader = false,
    this.headerBranchIndex,
    this.headerBlurViaWebView = false,
    this.headerBackdropKey,
    this.flushHeader = false,
    this.headerWrapper,
    this.drawHeader = true,
  });

  @override
  State<GlazeScaffold> createState() => _GlazeScaffoldState();
}

class _GlazeScaffoldState extends State<GlazeScaffold> {
  /// Keeps the scaffold — and the body under it — the same element while the
  /// wrappers above it come and go. [GlazeBackground] is added and dropped here
  /// with [GlazeScaffold.showBackground], and its own layers (`CardBackdrop`,
  /// the image) with the theme and battery saver; without the key each of
  /// those changes unmounted the whole body and built it again.
  ///
  /// For the chat that rebuild was fatal, not just wasteful. A fresh
  /// `InAppWebView` takes over the shared keep-alive WebView while the old one
  /// is still mounted, and disposing the old one then pulls the WebView out of
  /// the new one's container: the page is left detached and hidden, so it never
  /// paints again and the chat goes blank.
  final GlobalKey _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) =>
      ScreenStyleScope(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    // Inside a desktop window the window's title bar is the header: nothing is
    // drawn or kept clear for one here, the title and actions are published to
    // that bar, and going back steps the window back. The window's glass is
    // the background, too, as it is behind Settings — every window reads the
    // same, whatever [showBackground] asks for on a phone.
    final inWindow = DetachedShellHost.drawsChrome(context);
    final fallbackBack =
        widget.onBack ?? () => Navigator.of(context).maybePop();
    void backHandler() {
      if (inWindow && popDesktopWindow(context)) return;
      fallbackBack();
    }

    final isIosLikeTargetPlatform =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    // Use GoRouter's declarative stack, NOT Navigator.canPop(). During a
    // `go('/chat/...')` transition the outgoing route is still in the
    // Navigator's animation history, so `Navigator.canPop()` transiently
    // returns true and that stale value gets baked into `PopScope.canPop`.
    // On iOS that let the edge-swipe perform a real pop of the only remaining
    // page, emptying the root navigator and closing the app. GoRouter's match
    // list is updated synchronously on `go` (a top-level route reports false),
    // while genuinely pushed routes still report true so the iOS swipe-back
    // keeps working there. A screen pumped without a router (a focused widget
    // test) has no stack to consult, so it reads as unpoppable.
    final navigatorCanPop = GoRouter.maybeOf(context)?.canPop() ?? false;

    // In the desktop middle column under the app's own title bar, that bar
    // draws this header (see [TitleBarHeaderScope]): the row keeps its space
    // here, empty, and the title, back button and actions are published.
    final inTitleBar =
        !widget.useShellHeader && TitleBarHeaderScope.of(context);

    final header = SafeArea(
      bottom: false,
      child: Padding(
        padding: GlazeAppBar.padding(context, flush: widget.flushHeader),
        child: inTitleBar
            ? const SizedBox(height: kTitleBarHiddenHeaderHeight)
            : GlazeAppBar(
                title: widget.title,
                titleWidget: widget.titleWidget,
                actions: widget.actions,
                showBack: widget.showBack,
                onBack: backHandler,
                blurViaWebView: widget.headerBlurViaWebView,
                backdropKey: widget.headerBackdropKey,
                borderRadius: widget.flushHeader
                    ? BorderRadius.zero
                    : const BorderRadius.all(Radius.circular(20)),
              ),
      ),
    );

    final animatedHeader = AnimatedSlide(
      offset: widget.hideHeader
          ? const Offset(0, -kGlazeHeaderHideSlideFactor)
          : Offset.zero,
      duration: kGlazeHeaderHideDuration,
      curve: kGlazeHeaderHideCurve,
      child: AnimatedOpacity(
        opacity: widget.hideHeader ? 0.0 : 1.0,
        duration: kGlazeHeaderHideDuration,
        curve: kGlazeHeaderHideCurve,
        child: header,
      ),
    );

    // When delegating to the shell's persistent header, reserve the same space
    // the local header would occupy but draw nothing — the shell paints the
    // header on top.
    final headerless =
        !inWindow &&
        !widget.useShellHeader &&
        !widget.drawHeader &&
        !inTitleBar;
    final headerSlot = inWindow
        ? const SizedBox.shrink()
        : widget.useShellHeader
        ? SafeArea(
            bottom: false,
            child: Padding(
              padding: GlazeAppBar.padding(context),
              child: const SizedBox(height: 56),
            ),
          )
        : (!widget.drawHeader && !inTitleBar)
        ? const SizedBox.shrink()
        : animatedHeader;

    final scaffold = PopScope(
      key: _contentKey,
      canPop: isIosLikeTargetPlatform ? navigatorCanPop : !widget.showBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        backHandler();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
        body: widget.extendBodyBehindHeader
            ? Stack(
                children: [
                  Positioned.fill(child: widget.body),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: widget.headerWrapper?.call(headerSlot) ?? headerSlot,
                  ),
                ],
              )
            : Column(
                children: [
                  headerSlot,
                  Expanded(
                    // With no header the body meets the screen's top edge
                    // and keeps the status bar inset for itself.
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: !headerless,
                      child: widget.body,
                    ),
                  ),
                ],
              ),
      ),
    );

    final withBackground = widget.showBackground && !inWindow
        ? GlazeBackground(child: scaffold)
        : scaffold;

    if (!widget.useShellHeader && !inTitleBar && !inWindow) {
      return withBackground;
    }

    return _ShellHeaderPublisher(
      branchIndex: inTitleBar
          ? titleBarHeaderBranchFor(context)
          : widget.headerBranchIndex ?? 0,
      config: ShellHeaderConfig(
        title: widget.title,
        titleWidget: widget.titleWidget,
        actions: widget.actions,
        showBack: widget.showBack,
        onBack: backHandler,
      ),
      child: withBackground,
    );
  }
}

/// Publishes a [ShellHeaderConfig] into [shellHeaderProvider] for as long as it
/// is mounted, re-publishing when the config changes. Used by [GlazeScaffold]
/// in `useShellHeader` mode. Mutations are deferred past the build phase.
class _ShellHeaderPublisher extends ConsumerStatefulWidget {
  final int branchIndex;
  final ShellHeaderConfig config;
  final Widget child;

  const _ShellHeaderPublisher({
    required this.branchIndex,
    required this.config,
    required this.child,
  });

  @override
  ConsumerState<_ShellHeaderPublisher> createState() =>
      _ShellHeaderPublisherState();
}

class _ShellHeaderPublisherState extends ConsumerState<_ShellHeaderPublisher> {
  // Cached so it can be used safely in [dispose].
  ShellHeaderRegistry? _registry;

  void _publish() {
    if (!mounted) return;
    _registry?.publish(
      this,
      shellHeaderBranchFor(context, widget.branchIndex),
      widget.config,
    );
  }

  @override
  void initState() {
    super.initState();
    _registry = ref.read(shellHeaderProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) => _publish());
  }

  @override
  void didUpdateWidget(covariant _ShellHeaderPublisher oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _publish());
  }

  @override
  void dispose() {
    final registry = _registry;
    WidgetsBinding.instance.addPostFrameCallback((_) => registry?.remove(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Wraps a header's title text so [onTap] fires on the text itself, not the
/// whole row it is expanded into. Returns [child] untouched when [onTap] is
/// null.
Widget tappableHeaderTitle({required Widget child, VoidCallback? onTap}) {
  if (onTap == null) return child;
  return Align(
    alignment: Alignment.centerLeft,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: child,
    ),
  );
}

/// Standalone floating glassmorphic app bar — use this directly when you
/// need to embed the header inside a body Column (e.g. shell-tab screens).
class GlazeAppBar extends ConsumerWidget {
  final String? title;
  final Widget? titleWidget;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;
  final Widget? leading;
  final BorderRadius borderRadius;

  /// When the header floats over a chat WebView that Flutter cannot sample,
  /// its blur is reproduced by a CSS strip inside the WebView (see
  /// [GlassSurface.blurViaWebView]) and the Flutter BackdropFilter is dropped.
  /// Only the chat header sets this — standalone shell-tab headers keep their
  /// own blur.
  final bool blurViaWebView;

  /// Passed straight to [GlassSurface.backdropKey]: the header joins the
  /// backdrop group of the chrome it is painted alongside, so the engine blurs
  /// the backdrop once for all of them.
  final BackdropKey? backdropKey;

  /// Outline of the bar; all four sides when null.
  final BoxBorder? border;

  /// False drops the leading slot — back button, [leading] or logo — and the
  /// title starts at the edge gutter. For a header whose back button is drawn
  /// beside it: a desktop sidebar panel's, at the top of the strip.
  final bool showLeading;

  /// Called on a tap on the plain-text [title]; ignored with [titleWidget].
  final VoidCallback? onTitleTap;

  const GlazeAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.onTitleTap,
    this.actions,
    this.showBack = false,
    this.onBack,
    this.leading,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.blurViaWebView = false,
    this.backdropKey,
    this.border,
    this.showLeading = true,
  });

  /// Whether [context]'s theme draws app bars flat
  /// ([GlazeAppLayout.appBar]). A flat bar brings its own side gutters, so
  /// whoever places it drops theirs; one floating over content puts it in
  /// [GlazeFlatBarFrame] for a background.
  static bool isFlat(BuildContext context) =>
      GlazeAppLayout.of(context).appBar == AppBarStyle.flat &&
      !ThemeElement.isThemed(context, 'appBar');

  /// Whether the bar fills its row edge to edge and keeps its own gutters: a
  /// flat one, or one the theme draws (element `appBar`).
  static bool ownsGutter(BuildContext context) =>
      isFlat(context) || ThemeElement.isThemed(context, 'appBar');

  /// The padding around a header row: the floating bar's inset, none for one
  /// that [ownsGutter] or a [flush] one.
  static EdgeInsets padding(BuildContext context, {bool flush = false}) =>
      flush || ownsGutter(context)
      ? EdgeInsets.zero
      : const EdgeInsets.fromLTRB(16, 10, 16, 0);

  Widget _flat(BuildContext context) {
    final back = showLeading && showBack;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: back ? 4 : 16, end: 4),
        child: Row(
          children: [
            if (back)
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                color: context.cs.onSurface,
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
              )
            else if (showLeading && leading != null)
              leading!,
            Expanded(
              child:
                  titleWidget ??
                  (title == null
                      ? const SizedBox.shrink()
                      : tappableHeaderTitle(
                          onTap: onTitleTap,
                          child: Text(
                            title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.cs.onSurface,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        )),
            ),
            ...?actions,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = showLeading && showBack;
    return ThemeElement(
      name: 'appBar',
      classic: _classic,
      data: () => {'title': title ?? '', 'back': back},
      parts: () => {
        'leading': showLeading && !showBack ? leading : null,
        'title': titleWidget,
        'actions': actions,
      },
      on: () => {
        'back': (_) => (onBack ?? () => Navigator.of(context).maybePop())(),
        'title': onTitleTap == null ? null : (_) => onTitleTap!(),
      },
    );
  }

  Widget _classic(BuildContext context) {
    if (isFlat(context)) return _flat(context);
    return GlassSurface(
      enableRipple: true,
      blurViaWebView: blurViaWebView,
      backdropKey: backdropKey,
      borderRadius: borderRadius,
      border: border ?? Border.all(color: context.cs.outlineVariant),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            // Left: back button OR logo
            SizedBox(
              width: showLeading ? 52 : 16,
              child: !showLeading
                  ? null
                  : showBack
                  ? IconButton(
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 20,
                      ),
                      color: context.cs.primary,
                      onPressed:
                          onBack ?? () => Navigator.of(context).maybePop(),
                    )
                  : leading ??
                        Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: _GlazeLogo(),
                        ),
            ),
            // Title
            Expanded(
              child:
                  titleWidget ??
                  (title != null
                      ? tappableHeaderTitle(
                          onTap: onTitleTap,
                          child: Text(
                            title!,
                            style: TextStyle(
                              color: context.cs.onSurface,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        )
                      : const SizedBox.shrink()),
            ),
            // Right actions
            if (actions != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: actions!),
              )
            else
              const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }
}

/// The background of a flat app bar ([GlazeAppBar.isFlat]) that floats over
/// content: the page colour with a hairline under it, from the screen's top
/// edge down. Passes [child] through untouched under a floating bar.
class GlazeFlatBarFrame extends StatelessWidget {
  const GlazeFlatBarFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!GlazeAppBar.isFlat(context)) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.cs.surface,
        border: Border(bottom: BorderSide(color: context.cs.outlineVariant)),
      ),
      child: child,
    );
  }
}

/// Glaze logo mark — styled "G" matching the brand accent colour.
class _GlazeLogo extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      '''<svg viewBox="0 0 600 600" xmlns="http://www.w3.org/2000/svg"><g transform="translate(0,600) scale(0.1,-0.1)" fill="currentColor"><path d="M2799 4916 c-2 -2 -33 -7 -69 -10 -36 -3 -76 -8 -90 -11 -14 -2 -65 -12 -115 -21 -49 -9 -116 -25 -147 -35 -32 -11 -63 -19 -71 -19 -7 0 -31 -8 -53 -19 -21 -10 -55 -22 -74 -26 -38 -8 -146 -60 -285 -136 -43 -23 -118 -79 -123 -91 -2 -5 -10 -8 -18 -8 -8 0 -14 -4 -14 -10 0 -5 -6 -10 -13 -10 -8 0 -27 -13 -43 -30 -16 -16 -34 -30 -40 -30 -7 0 -30 -20 -52 -45 -23 -25 -45 -47 -49 -48 -12 -3 -133 -139 -133 -149 0 -5 -5 -6 -10 -3 -6 3 -10 1 -10 -6 0 -6 -36 -59 -80 -117 -44 -58 -80 -111 -80 -119 0 -7 -4 -13 -9 -13 -5 0 -12 -11 -15 -24 -3 -14 -12 -31 -19 -38 -6 -7 -17 -24 -24 -38 -6 -14 -30 -64 -52 -111 -23 -48 -41 -93 -41 -101 0 -8 -4 -18 -9 -23 -4 -6 -14 -32 -20 -60 -7 -27 -21 -72 -31 -100 -17 -43 -27 -94 -55 -255 -17 -100 -27 -293 -22 -435 6 -160 38 -417 56 -439 7 -9 17 -42 26 -86 11 -56 30 -120 41 -137 8 -12 14 -31 14 -41 0 -10 4 -22 8 -28 5 -5 17 -29 26 -54 36 -92 154 -293 216 -367 5 -7 10 -16 10 -22 0 -5 7 -11 15 -15 8 -3 15 -12 15 -20 0 -9 38 -54 85 -101 47 -47 85 -90 85 -96 0 -5 4 -9 9 -9 5 0 16 -6 23 -13 7 -6 38 -32 67 -57 30 -25 65 -54 77 -65 49 -43 92 -75 102 -75 5 0 15 -7 22 -15 7 -9 15 -13 18 -11 3 3 18 -4 34 -15 36 -26 190 -103 201 -101 4 1 7 -3 7 -8 0 -6 9 -10 19 -10 11 0 21 -4 23 -8 2 -6 140 -56 183 -67 6 -1 23 -7 38 -13 15 -7 51 -16 80 -21 29 -6 72 -14 97 -19 25 -6 68 -13 95 -16 28 -4 82 -11 120 -17 46 -7 343 -9 855 -7 725 3 787 4 815 20 17 10 37 18 46 18 20 0 95 36 119 58 11 9 32 28 47 42 15 14 31 24 35 23 5 -2 8 3 8 11 0 7 11 24 23 37 51 52 100 169 108 254 2 28 4 399 4 825 0 774 0 775 -23 858 -32 115 -48 143 -140 238 -63 65 -171 122 -272 143 -37 8 -1228 5 -1278 -3 -23 -4 -61 -14 -84 -22 -47 -16 -154 -86 -181 -118 -10 -11 -15 -15 -11 -7 5 9 3 12 -4 7 -7 -4 -12 -13 -12 -21 0 -7 -6 -20 -13 -27 -7 -7 -27 -37 -45 -66 -58 -94 -77 -226 -52 -362 10 -55 38 -144 40 -125 0 6 7 -3 15 -20 7 -16 27 -45 44 -64 17 -18 31 -37 31 -40 0 -4 15 -15 33 -26 17 -10 37 -23 42 -27 100 -81 181 -96 545 -97 266 -2 296 -3 308 -19 18 -24 13 -435 -6 -454 -9 -9 -112 -12 -460 -10 -246 1 -472 6 -502 11 -30 5 -58 7 -62 4 -5 -2 -8 -1 -8 4 0 4 -13 9 -30 10 -16 1 -51 11 -77 22 -26 10 -63 25 -82 32 -18 7 -49 23 -68 36 -19 13 -38 21 -43 18 -4 -3 -10 -2 -12 3 -1 4 -25 23 -53 42 -60 42 -181 163 -201 202 -8 15 -19 28 -23 28 -5 0 -12 13 -16 30 -4 16 -11 30 -16 30 -5 0 -9 6 -9 14 0 8 -3 16 -7 18 -13 5 -43 68 -43 88 0 10 -4 20 -9 22 -22 7 -70 238 -76 366 -9 172 11 297 68 432 5 14 12 36 14 49 2 13 11 30 19 38 7 8 14 23 14 34 0 11 5 17 10 14 6 -3 10 1 10 9 0 8 6 21 13 28 8 7 26 32 40 55 14 23 49 65 76 95 28 29 51 56 51 61 0 4 4 7 10 7 10 0 38 21 76 58 13 13 28 21 33 18 4 -3 16 3 26 14 10 11 24 20 32 20 7 0 13 5 13 11 0 6 7 9 15 6 8 -4 17 -2 20 3 4 6 15 10 26 10 10 0 19 4 19 8 0 8 81 37 165 58 74 20 230 24 910 27 704 2 775 4 823 20 94 32 208 99 218 130 3 9 12 17 20 17 8 0 14 4 14 8 0 5 8 17 18 28 36 42 70 110 88 177 26 100 8 307 -32 358 -6 8 -17 29 -25 47 -8 17 -17 32 -21 32 -5 0 -8 4 -8 9 0 11 -77 91 -88 91 -4 0 -19 11 -34 25 -15 14 -29 25 -30 26 -19 0 -48 14 -48 22 0 6 -3 8 -6 4 -3 -3 -27 4 -52 16 -47 22 -50 22 -842 25 -438 2 -798 1 -801 -2z" /></g></svg>''',
      width: 32,
      height: 32,
      fit: BoxFit.contain,
      colorFilter: ColorFilter.mode(context.cs.primary, BlendMode.srcIn),
    );
  }
}

// ─── Shared ghost pill button ──────────────────────────────────────────────

/// Accent-tinted ghost pill button — matches Glaze's `tabs-add-btn` style.
class GlazePillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const GlazePillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: context.cs.primary.withValues(alpha: 0.15),
            borderRadius: context.glazeBorderRadius(20),
            border: Border.all(
              color: context.cs.primary.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: context.cs.primary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.cs.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
