import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../theme/tokens.dart';
import 'mobile_chrome.dart';
import 'mobile_sky_painter.dart';

/// Reusable collapsing parallax celestial header for Wave-2 `CustomScrollView`
/// screens (`Radar`, `Schedule`, `Courses`, `Settings`).
class MobileCelestialSliverHeader extends StatelessWidget {
  const MobileCelestialSliverHeader({
    super.key,
    required this.themeMode,
    required this.semesterName,
    required this.isSyncing,
    this.title,
    this.expandedHeight = 148,
    this.unseenChangeCount = 0,
    this.showSearch = false,
    this.searchOpen = false,
    this.showSync = true,
    this.onTapSemester,
    this.onTapActivity,
    this.onToggleSearch,
    this.onSync,
    this.trailing,
    this.expandedChild,
  });

  final AppThemeMode themeMode;
  final String semesterName;
  final bool isSyncing;
  final String? title;
  final double expandedHeight;
  final int unseenChangeCount;
  final bool showSearch;
  final bool searchOpen;
  final bool showSync;
  final VoidCallback? onTapSemester;
  final VoidCallback? onTapActivity;
  final VoidCallback? onToggleSearch;
  final VoidCallback? onSync;
  final Widget? trailing;
  final Widget? expandedChild;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final minExtent = topPad + 62;
    final maxExtent = math.max(minExtent + 36, topPad + expandedHeight);

    return SliverPersistentHeader(
      pinned: true,
      delegate: _MobileCelestialSliverDelegate(
        minExtent: minExtent,
        maxExtent: maxExtent,
        topPad: topPad,
        header: this,
      ),
    );
  }
}

class _MobileCelestialSliverDelegate extends SliverPersistentHeaderDelegate {
  const _MobileCelestialSliverDelegate({
    required this.minExtent,
    required this.maxExtent,
    required this.topPad,
    required this.header,
  });

  @override
  final double minExtent;
  @override
  final double maxExtent;
  final double topPad;
  final MobileCelestialSliverHeader header;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final span = math.max(1.0, maxExtent - minExtent);
    final t = (shrinkOffset / span).clamp(0.0, 1.0);
    final isDawn = header.themeMode == AppThemeMode.solarDawn;
    final c = context.obs;
    final fg = ObservatorySkyTokens.headerForeground(header.themeMode);
    final reduced = ObservatoryMotion.isReduced(context);
    final parallaxY = reduced ? 0.0 : -14.0 * t;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: c.canvas),
          Transform.translate(
            offset: Offset(0, parallaxY),
            child: MobileCelestialSkyBackdrop(isDawn: isDawn),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, topPad + 6, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MobileTopChromeRow(
                  themeMode: header.themeMode,
                  semesterName: header.semesterName,
                  isSyncing: header.isSyncing,
                  unseenChangeCount: header.unseenChangeCount,
                  showSearch: header.showSearch,
                  searchOpen: header.searchOpen,
                  showSync: header.showSync,
                  compactTitle: header.title,
                  compactTitleOpacity: ((t - 0.55) / 0.45).clamp(0.0, 1.0),
                  onTapSemester: header.onTapSemester,
                  onTapActivity: header.onTapActivity,
                  onToggleSearch: header.onToggleSearch,
                  onSync: header.onSync,
                ),
                if (header.expandedChild != null || header.title != null)
                  Expanded(
                    child: Opacity(
                      opacity: (1.0 - t * 1.5).clamp(0.0, 1.0),
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: DefaultTextStyle.merge(
                          style: TextStyle(color: fg),
                          child: IconTheme.merge(
                            data: IconThemeData(color: fg),
                            child: header.expandedChild ??
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        header.title ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.5,
                                          color: fg,
                                        ),
                                      ),
                                    ),
                                    if (header.trailing != null) header.trailing!,
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (t > 0.72)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Divider(
                height: 1,
                thickness: 1,
                color: c.hairline.withValues(
                  alpha: ((t - 0.72) / 0.28).clamp(0.0, 1.0),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MobileCelestialSliverDelegate old) =>
      old.minExtent != minExtent ||
      old.maxExtent != maxExtent ||
      old.header.themeMode != header.themeMode ||
      old.header.semesterName != header.semesterName ||
      old.header.isSyncing != header.isSyncing ||
      old.header.unseenChangeCount != header.unseenChangeCount ||
      old.header.showSearch != header.showSearch ||
      old.header.searchOpen != header.searchOpen ||
      old.header.showSync != header.showSync ||
      old.header.title != header.title ||
      old.header.trailing != header.trailing ||
      old.header.expandedChild != header.expandedChild;
}
