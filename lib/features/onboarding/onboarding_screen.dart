import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_colors.dart';
import '../../shared/theme/theme_provider.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_scaffold.dart';
import '../../core/services/generation_notification_service.dart';
import '../../core/services/onboarding_service.dart';
import '../guides/guide_service.dart';
import '../backup/backup_screen.dart';
import '../glossary/glossary_sheet.dart';
import '../settings/app_features_provider.dart';
import '../settings/widgets/chat_layout_picker.dart';
import '../../shared/shell/desktop/desktop_layout_provider.dart';
import 'onboarding_models.dart';
import 'widgets/onboarding_desktop_wizard.dart';
import 'widgets/onboarding_setup_step.dart';
import 'widgets/onboarding_widgets.dart';
import '../../shared/widgets/glaze_sheet.dart';

// ---------------------------------------------------------------------------
// Flow widget
// ---------------------------------------------------------------------------

/// Onboarding is pushed on the root navigator, above the shell. The app's
/// builder already provides a [DesktopScope] there; this one keeps the screen
/// self-contained when it is built without it (tests). Everything opened from
/// the flow (settings, persona list, glossary, the skip confirmation) reads it
/// to open as a window instead of a bottom sheet.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppDesktopScope(child: _OnboardingFlow());
  }
}

class _OnboardingFlow extends ConsumerStatefulWidget {
  const _OnboardingFlow();

  @override
  ConsumerState<_OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<_OnboardingFlow> {
  int _currentSlide = 0;
  int _direction = 1;

  /// Resolved once: which slides exist depends on the platform, and a list
  /// that changed length under an index would move the reader mid-flow.
  late final List<OnboardingSlideData> _slides = buildOnboardingSlides(
    includeNotifications:
        GenerationNotificationService.instance.notificationsNeedPermission,
  );

  /// Whether the reader has granted notifications on this slide. `null` until
  /// they have answered — the button reads Skip until then.
  bool? _notificationsGranted;

  /// Whether the reader ever landed on the notifications slide. Tracked as a
  /// high-water mark: reaching it and then stepping back still counts as
  /// having seen the ask, so a later skip does not ask again (see
  /// [shouldRequestNotificationsAfterSkip]).
  bool _reachedNotificationsSlide = false;

  /// The answer on the guides step. On until the reader says otherwise — the
  /// same default [maybeShowGuide] falls back to when the step was skipped.
  bool _guidesOn = true;

  bool get _isLastSlide => _currentSlide == _slides.length - 1;

  bool get _isGreeter =>
      _slides[_currentSlide].type == OnboardingSlideType.welcome;

  int get _notificationsSlideIndex =>
      _slides.indexWhere((s) => s.type == OnboardingSlideType.notifications);

  /// High-water-marks the notifications slide. Called while the reader is
  /// still standing on the current slide, so launching the skip from it — or
  /// stepping off in either direction — counts as having seen the ask.
  void _recordSlideVisit() {
    final index = _notificationsSlideIndex;
    if (index != -1 && _currentSlide >= index) {
      _reachedNotificationsSlide = true;
    }
  }

  String get _buttonLabel {
    if (_isLastSlide) return 'onboarding_btn_start'.tr();
    switch (_slides[_currentSlide].type) {
      case OnboardingSlideType.dataImport:
        return 'onboarding_btn_skip'.tr();
      case OnboardingSlideType.layout:
        return 'onboarding_btn_next'.tr();
      case OnboardingSlideType.notifications:
        return _notificationsGranted == true
            ? 'onboarding_btn_next'.tr()
            : 'onboarding_btn_skip'.tr();
      default:
        return 'onboarding_btn_next'.tr();
    }
  }

  void _next() {
    _recordSlideVisit();
    if (_isLastSlide) {
      _finish();
    } else {
      setState(() {
        _direction = 1;
        _currentSlide++;
      });
    }
  }

  void _prev() {
    _recordSlideVisit();
    if (_currentSlide > 0) {
      setState(() {
        _direction = -1;
        _currentSlide--;
      });
    }
  }

  Future<void> _finish({bool skipped = false}) async {
    await markOnboardingComplete();
    if (skipped) await _requestPermissionAfterSkip();
    if (mounted) Navigator.of(context).pop();
  }

  /// The safety net for a reader who skipped the flow before the notifications
  /// slide: ask on the way out, unless they already had their chance.
  Future<void> _requestPermissionAfterSkip() async {
    if (!shouldRequestNotificationsAfterSkip(
      notificationsNeedPermission:
          GenerationNotificationService.instance.notificationsNeedPermission,
      reachedNotificationsSlide: _reachedNotificationsSlide,
    )) {
      return;
    }
    await GenerationNotificationService.instance
        .requestNotificationPermission();
  }

  /// Confirmation bottom sheet for skipping the whole onboarding flow.
  void _confirmSkipOnboarding() {
    // Skipping straight from the notifications slide is still having seen it.
    _recordSlideVisit();
    GlazeBottomSheet.show<void>(
      context,
      title: 'onboarding_skip_confirm_title'.tr(),
      child: OnboardingSkipConfirmSheet(
        onCancel: () => Navigator.of(context, rootNavigator: true).pop(),
        onConfirm: () {
          Navigator.of(context, rootNavigator: true).pop();
          _finish(skipped: true);
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // A reader who already granted notifications (a reinstall over granted
    // permissions, or onboarding replayed from settings) should see the slide
    // settled rather than be asked again.
    if (_slides.any((s) => s.type == OnboardingSlideType.notifications)) {
      unawaited(_loadNotificationState());
    }
    unawaited(_loadGuidesState());
  }

  /// A replayed onboarding shows the answer given the first time.
  Future<void> _loadGuidesState() async {
    final enabled = await guidesEnabled();
    if (mounted && enabled != _guidesOn) setState(() => _guidesOn = enabled);
  }

  void _setGuides(bool enabled) {
    setState(() => _guidesOn = enabled);
    unawaited(
      ref
          .read(disabledFeaturesProvider.notifier)
          .setEnabled(AppFeature.guides, enabled),
    );
  }

  Future<void> _loadNotificationState() async {
    final enabled = await GenerationNotificationService.instance
        .areNotificationsEnabled();
    if (!mounted || enabled != true) return;
    setState(() => _notificationsGranted = true);
  }

  /// Shows the OS permission dialog. Declining is a normal outcome — the slide
  /// says so and the flow moves on either way.
  Future<void> _requestNotifications() async {
    if (_notificationsGranted == true) return;
    final granted = await GenerationNotificationService.instance
        .requestNotificationPermission();
    if (!mounted) return;
    setState(() => _notificationsGranted = granted);
  }

  void _openSheet(Widget sheet) {
    showGlazeSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      builder: (_) => sheet,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktopLayout(context)) return _buildDesktop(context);

    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return GlazeScaffold(
      showBackground: false,
      hideHeader: true,
      showBack: false,
      extendBodyBehindHeader: true,
      body: ColoredBox(
        color: const Color(0xFF0D0D0E),
        child: Stack(
          children: [
            // ── Scrollable content ──
            Positioned.fill(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  top: topPad + 120,
                  bottom: 120 + bottomPad,
                  left: 24,
                  right: 24,
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.topCenter,
                      children: <Widget>[...previousChildren, ?currentChild],
                    );
                  },
                  transitionBuilder: (child, anim) {
                    final dir = (child.key == ValueKey(_currentSlide))
                        ? _direction
                        : -_direction;
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(0.06 * dir, 0),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(_currentSlide),
                    child: _buildSlide(_slides[_currentSlide]),
                  ),
                ),
              ),
            ),

            // ── Greeter (first slide) ──
            // Kept mounted for the whole flow so coming back to it shows the
            // settled greeting instead of replaying the splash hand-off.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_isGreeter,
                child: AnimatedSlide(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  offset: _isGreeter ? Offset.zero : const Offset(-0.06, 0),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    opacity: _isGreeter ? 1 : 0,
                    child: OnboardingGreeter(
                      title: _slides.first.title.tr(),
                      subtitle: _slides.first.desc?.tr(),
                    ),
                  ),
                ),
              ),
            ),

            // ── Header backdrop ──
            // Opaque under the step title so scrolled content does not run
            // through it, fading out below.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  height: topPad + 124,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, 0.8, 1],
                      colors: [
                        Color(0xFF0D0D0E),
                        Color(0xF20D0D0E),
                        Color(0x000D0D0E),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // ── Step title, at the top ──
            Positioned(
              top: topPad + 12,
              left: 20,
              right: 20,
              height: 32,
              child: _buildHeaderTitle(),
            ),

            // ── Stories progress bar, under the title ──
            Positioned(
              top: topPad + 56,
              left: 20,
              right: 20,
              child: OnboardingStoriesBar(
                total: _slides.length,
                current: _currentSlide,
              ),
            ),

            // ── Buttons under the progress bar: back on the left, skip
            // onboarding on the right ──
            Positioned(
              top: topPad + 72,
              left: 12,
              right: 12,
              height: 40,
              child: Row(
                children: [
                  if (_currentSlide > 0)
                    OnboardingGlassBackButton(onTap: _prev),
                  const Spacer(),
                  if (!_isLastSlide)
                    OnboardingSkipButton(onTap: _confirmSkipOnboarding),
                ],
              ),
            ),

            // ── Footer gradient ──
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  height: 120 + bottomPad,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0x80000000), Colors.transparent],
                    ),
                  ),
                ),
              ),
            ),

            // ── Footer button ──
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  child: OnboardingPrimaryButton(
                    label: _buttonLabel,
                    onTap: _next,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The wide-window flow: the same slides, laid out as the Vue wizard.
  Widget _buildDesktop(BuildContext context) {
    final slide = _slides[_currentSlide];
    return GlazeScaffold(
      showBackground: false,
      hideHeader: true,
      showBack: false,
      extendBodyBehindHeader: true,
      body: ColoredBox(
        color: const Color(0xFF0D0D0E),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) {
            final dir = (child.key == ValueKey(_currentSlide))
                ? _direction
                : -_direction;
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(
                  begin: Offset(0.04 * dir, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey(_currentSlide),
            child: OnboardingDesktopWizard(
              slideIndex: _currentSlide,
              slideCount: _slides.length,
              icon: _slideIcon(slide),
              title: slide.title,
              description: slide.desc,
              body: _slideBody(slide),
              buttonLabel: _buttonLabel,
              onNext: _next,
              onBack: _currentSlide > 0 ? _prev : null,
              onSkip: _isLastSlide ? null : _confirmSkipOnboarding,
            ),
          ),
        ),
      ),
    );
  }

  /// The current step's title, above the progress bar. The
  /// greeter carries its own big greeting, so the header stays empty there.
  Widget _buildHeaderTitle() {
    final slide = _slides[_currentSlide];
    final title = slide.type == OnboardingSlideType.welcome
        ? ''
        : slide.title.tr().replaceAll('\n', ' ');
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.centerLeft,
        children: <Widget>[...previousChildren, ?currentChild],
      ),
      child: Text(
        title,
        key: ValueKey(_currentSlide),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }

  // ── Slide builders ──

  /// The one thing a slide asks the user to open, when it has one. Shared by
  /// the phone slide and the desktop wizard so the two never drift apart.
  ({IconData icon, String title, String sub, VoidCallback onTap})? _slideAction(
    OnboardingSlideData slide,
  ) {
    switch (slide.type) {
      case OnboardingSlideType.dataImport:
        return (
          icon: Icons.download_rounded,
          title: 'onboarding_action_restore'.tr(),
          sub: 'onboarding_action_restore_sub'.tr(),
          onTap: () => _openSheet(const BackupScreen(fromOnboarding: true)),
        );
      case OnboardingSlideType.glossary:
        return (
          icon: Icons.menu_book_outlined,
          title: 'onboarding_action_open_glossary'.tr(),
          sub: 'onboarding_action_open_glossary_sub'.tr(),
          onTap: () => unawaited(GlossarySheet.show(context)),
        );
      case OnboardingSlideType.notifications:
        return (
          icon: Icons.notifications_active_outlined,
          title: _notificationsGranted == true
              ? 'onboarding_action_notifications_granted'.tr()
              : 'onboarding_action_allow_notifications'.tr(),
          sub: _notificationsGranted == false
              ? 'onboarding_action_notifications_denied_sub'.tr()
              : 'onboarding_action_allow_notifications_sub'.tr(),
          onTap: _requestNotifications,
        );
      default:
        return null;
    }
  }

  /// The info blocks a slide lists, when it lists any.
  List<OnboardingInfoBlock>? _slideBlocks(OnboardingSlideData slide) {
    return switch (slide.type) {
      OnboardingSlideType.features => onboardingFeaturesContent,
      _ => null,
    };
  }

  Widget _buildSlide(OnboardingSlideData slide) {
    switch (slide.type) {
      case OnboardingSlideType.welcome:
        // Drawn by the full-screen greeter layer, which needs the screen's
        // centre rather than this scroll view's.
        return const SizedBox.shrink();
      case OnboardingSlideType.features:
        return OnboardingFeatureGrid(blocks: _slideBlocks(slide)!);
      case OnboardingSlideType.glossary:
      case OnboardingSlideType.dataImport:
      case OnboardingSlideType.notifications:
        final action = _slideAction(slide)!;
        return _buildActionSlide(
          slide: slide,
          actionIcon: action.icon,
          actionTitle: action.title,
          actionSub: action.sub,
          onAction: action.onTap,
        );
      case OnboardingSlideType.layout:
        return _buildLayoutSlide(slide);
      case OnboardingSlideType.setup:
        return _buildCenteredSlide(
          slide,
          fallbackIcon: Icons.tune_rounded,
          child: const OnboardingSetupStep(),
        );
      case OnboardingSlideType.guides:
        return _buildCenteredSlide(
          slide,
          fallbackIcon: Icons.school_outlined,
          child: _buildGuidesChoice(),
        );
      case OnboardingSlideType.allSet:
        return _buildStandardSlide(slide);
    }
  }

  /// The right-hand pane's content in the desktop wizard: whatever the slide
  /// offers below its title and description.
  Widget? _slideBody(OnboardingSlideData slide) {
    final blocks = _slideBlocks(slide);
    if (blocks != null) return OnboardingFeatureGrid(blocks: blocks);
    final action = _slideAction(slide);
    if (action != null) {
      return OnboardingClickableBlock(
        icon: action.icon,
        title: action.title,
        subtitle: action.sub,
        onTap: action.onTap,
      );
    }
    if (slide.type == OnboardingSlideType.layout) return _buildLayoutPicker();
    if (slide.type == OnboardingSlideType.setup) {
      return const OnboardingSetupStep();
    }
    if (slide.type == OnboardingSlideType.guides) return _buildGuidesChoice();
    return null;
  }

  /// Icon shown in the wizard's visual pane. Welcome and Features carry no
  /// icon of their own: Features borrows its first block's, Welcome falls
  /// through to the same layers icon.
  IconData _slideIcon(OnboardingSlideData slide) =>
      slide.icon ?? _slideBlocks(slide)?.first.icon ?? Icons.layers_outlined;

  /// Centred slide — icon + description, then [child]. The title lives in
  /// the header.
  Widget _buildCenteredSlide(
    OnboardingSlideData slide, {
    required IconData fallbackIcon,
    Widget? child,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          const SizedBox(height: 32),
          OnboardingIconBubble(icon: slide.icon ?? fallbackIcon),
          if (slide.desc != null) ...[
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                slide.desc!.tr(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: context.cs.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
          ],
          if (child != null) ...[const SizedBox(height: 24), child],
        ],
      ),
    );
  }

  /// Standard slide — icon + description
  Widget _buildStandardSlide(OnboardingSlideData slide) =>
      _buildCenteredSlide(slide, fallbackIcon: Icons.check);

  /// Standard slide + clickable action card
  Widget _buildActionSlide({
    required OnboardingSlideData slide,
    required IconData actionIcon,
    required String actionTitle,
    required String actionSub,
    required VoidCallback onAction,
  }) {
    return _buildCenteredSlide(
      slide,
      fallbackIcon: Icons.settings,
      child: OnboardingClickableBlock(
        icon: actionIcon,
        title: actionTitle,
        subtitle: actionSub,
        onTap: onAction,
      ),
    );
  }

  /// Chat layout picker slide — inline `default` / `bubble` thumbnails reused
  /// from the theme editor's layout picker.
  Widget _buildLayoutSlide(OnboardingSlideData slide) => _buildCenteredSlide(
    slide,
    fallbackIcon: Icons.view_quilt_outlined,
    child: _buildLayoutPicker(),
  );

  /// The `default` / `bubble` thumbnails, shared by the phone slide and the
  /// desktop wizard's content pane.
  Widget _buildLayoutPicker() {
    final currentLayout = ref.watch(
      themeProvider.select((s) => s.activePreset.chatLayout),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutPreviewCard(
            title: 'layout_default'.tr(),
            subtitle: 'layout_default_desc'.tr(),
            isActive: currentLayout == 'default',
            onTap: () => _setChatLayout('default'),
            child: const LayoutMiniPreview(layout: 'default'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: LayoutPreviewCard(
            title: 'layout_bubble'.tr(),
            subtitle: 'layout_bubble_desc'.tr(),
            isActive: currentLayout == 'bubble',
            onTap: () => _setChatLayout('bubble'),
            child: const LayoutMiniPreview(layout: 'bubble'),
          ),
        ),
      ],
    );
  }

  /// "Turn on interactive guides?" — yes, or no with a pointer to where the
  /// guides stay available. Shared by the phone slide and the desktop wizard.
  Widget _buildGuidesChoice() {
    return Column(
      children: [
        OnboardingChoiceCard(
          icon: Icons.school_outlined,
          title: 'onboarding_guides_yes'.tr(),
          subtitle: 'onboarding_guides_yes_sub'.tr(),
          selected: _guidesOn,
          onTap: () => _setGuides(true),
        ),
        const SizedBox(height: 10),
        OnboardingChoiceCard(
          icon: Icons.explore_off_outlined,
          title: 'onboarding_guides_no'.tr(),
          subtitle: 'onboarding_guides_no_sub'.tr(),
          selected: !_guidesOn,
          onTap: () => _setGuides(false),
        ),
        const SizedBox(height: 16),
        Text(
          'onboarding_guides_note'.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.cs.onSurfaceVariant),
        ),
      ],
    );
  }

  Future<void> _setChatLayout(String layout) async {
    final preset = ref.read(themeProvider).activePreset;
    if (preset.chatLayout == layout) return;
    await ref
        .read(themeProvider.notifier)
        .updatePreset(preset.copyWith(chatLayout: layout));
  }
}
