import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/sound_service.dart';
import '../theme/stationery_theme.dart';
import 'bouncy_tap.dart';

/// Shared animated gliding color palette carousel used by Settings and Welcome Customize.
/// Scroll-driven curved scale, floating arc lift, and horizontal convergence.
class AnimatedColorPaletteSlider extends StatefulWidget {
  final List<ToolerAccent> accents;
  final ToolerAccent selectedAccent;
  final bool isMaterialYouActive;
  final StationeryTheme theme;
  final ValueChanged<ToolerAccent> onAccentSelected;

  const AnimatedColorPaletteSlider({
    super.key,
    required this.accents,
    required this.selectedAccent,
    required this.isMaterialYouActive,
    required this.theme,
    required this.onAccentSelected,
  });

  @override
  State<AnimatedColorPaletteSlider> createState() =>
      _AnimatedColorPaletteSliderState();
}

class _AnimatedColorPaletteSliderState
    extends State<AnimatedColorPaletteSlider> {
  late PageController _pageController;
  int? _programmaticTargetPage;

  @override
  void initState() {
    super.initState();
    final initialIdx = widget.accents
        .indexOf(widget.selectedAccent)
        .clamp(0, widget.accents.length - 1);
    _pageController = PageController(
      initialPage: initialIdx,
      viewportFraction: 0.20,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedColorPaletteSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedAccent != widget.selectedAccent &&
        _programmaticTargetPage == null &&
        _pageController.hasClients) {
      final target = widget.accents.indexOf(widget.selectedAccent);
      final current = _pageController.page?.round();
      if (target != -1 && current != target) {
        _animateToIndex(target);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _animateToIndex(int index) async {
    _programmaticTargetPage = index;
    try {
      await _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (mounted && _programmaticTargetPage == index) {
        _programmaticTargetPage = null;
      }
    }
  }

  void _handleDotTap(int index) {
    final accent = widget.accents[index];
    if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
    widget.onAccentSelected(accent);
    _animateToIndex(index);
  }

  void _handlePageChanged(int index) {
    if (_programmaticTargetPage != null) {
      if (index == _programmaticTargetPage) {
        _programmaticTargetPage = null;
      }
      return;
    }
    final accent = widget.accents[index];
    if (accent != widget.selectedAccent || widget.isMaterialYouActive) {
      if (SoundService().hapticsEnabled) HapticFeedback.selectionClick();
      widget.onAccentSelected(accent);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 76,
          child: ShaderMask(
            shaderCallback: (Rect bounds) {
              return const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.black,
                  Colors.black,
                  Colors.transparent,
                ],
                stops: [0.0, 0.08, 0.92, 1.0],
              ).createShader(bounds);
            },
            blendMode: BlendMode.dstIn,
            child: ScrollConfiguration(
              behavior: const MaterialScrollBehavior().copyWith(
                dragDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              child: PageView.builder(
                key: const ValueKey('color_palette_slider'),
                controller: _pageController,
                physics: const BouncingScrollPhysics(),
                onPageChanged: _handlePageChanged,
                itemCount: widget.accents.length,
                itemBuilder: (context, index) {
                  final accent = widget.accents[index];
                  return AnimatedBuilder(
                    animation: _pageController,
                    builder: (context, _) {
                      double currentPage = widget.accents
                          .indexOf(widget.selectedAccent)
                          .clamp(0, widget.accents.length - 1)
                          .toDouble();
                      if (_pageController.hasClients &&
                          _pageController.position.haveDimensions) {
                        currentPage = _pageController.page ??
                            _pageController.initialPage.toDouble();
                      }

                      final double delta = index - currentPage;
                      final double absDelta = delta.abs();
                      final double focus =
                          (1.0 - (absDelta / 2.3)).clamp(0.0, 1.0);
                      final double smoothFocus =
                          Curves.easeOutCubic.transform(focus);

                      final double scale = 0.80 + (0.34 * smoothFocus);
                      final double arcOffsetY = -5.5 * smoothFocus;
                      final double glideOffsetX =
                          -delta * (1.0 - smoothFocus) * 3.0;
                      final double opacity = widget.isMaterialYouActive
                          ? (0.45 + 0.27 * smoothFocus)
                          : (0.60 + 0.40 * smoothFocus);

                      final bool isSelected = !widget.isMaterialYouActive &&
                          widget.selectedAccent == accent;
                      final Color dotColor = accent.swatchColor;
                      final Color checkColor = ToolerTokens.onColor(dotColor);
                      final bool isBrightSwatch =
                          dotColor.computeLuminance() > 0.62;

                      return Transform.translate(
                        offset: Offset(glideOffsetX, arcOffsetY),
                        child: Transform.scale(
                          scale: scale,
                          child: Opacity(
                            opacity: opacity.clamp(0.0, 1.0),
                            child: Center(
                              child: BouncyTap(
                                onTap: () => _handleDotTap(index),
                                scaleFraction: 0.86,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  padding:
                                      EdgeInsets.all(isSelected ? 3.5 : 2.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected
                                          ? widget.theme.primary
                                          : Colors.transparent,
                                      width: 2.2,
                                    ),
                                  ),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: dotColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isBrightSwatch
                                            ? widget.theme.text
                                                .withValues(alpha: 0.28)
                                            : (isSelected
                                                ? (widget.theme.isDark
                                                    ? Colors.white
                                                    : widget.theme.cardBg)
                                                : Colors.white
                                                    .withValues(alpha: 0.50)),
                                        width: isSelected ? 1.8 : 1.1,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: dotColor.withValues(
                                            alpha: isSelected
                                                ? 0.45
                                                : (0.16 + 0.16 * smoothFocus),
                                          ),
                                          blurRadius: isSelected
                                              ? 10
                                              : (3 + 5 * smoothFocus),
                                          offset:
                                              Offset(0, 2 + 1.5 * smoothFocus),
                                        ),
                                      ],
                                    ),
                                    child: AnimatedOpacity(
                                      opacity: isSelected ? 1.0 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 160),
                                      child: AnimatedScale(
                                        scale: isSelected ? 1.0 : 0.4,
                                        duration:
                                            const Duration(milliseconds: 200),
                                        curve: Curves.easeOutBack,
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 16,
                                          color: checkColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            width: widget.isMaterialYouActive ? 14 : 26,
            height: 3.5,
            decoration: BoxDecoration(
              color: widget.theme.primary.withValues(
                alpha: widget.isMaterialYouActive ? 0.22 : 0.65,
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}
