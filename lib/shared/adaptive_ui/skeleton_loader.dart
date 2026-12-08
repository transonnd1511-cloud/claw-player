import 'package:claw_media/shared/adaptive_ui/device_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Rounded placeholder block used to build skeleton loading states that match
/// the final layout geometry without layout shift.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
  });

  final double? width;
  final double? height;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.surfaceContainerHigh,
            colorScheme.surfaceContainerHighest.withValues(alpha: 0.85),
          ],
        ),
      ),
    );
  }
}

/// Skeleton layout displayed on [HomeScreen] while a source's home sections or
/// grid items are loading.
class HomeSkeletonView extends StatelessWidget {
  const HomeSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    final horizontalPadding = DeviceLayout.horizontalPadding(context);
    final isTv = DeviceLayout.resolve(context) == DeviceLayoutMode.tv;

    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(horizontalPadding, 12, horizontalPadding, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(
            height: isTv ? 240 : 196,
            width: double.infinity,
            borderRadius: BorderRadius.circular(16),
          ),
          const SizedBox(height: 22),
          const SkeletonBox(width: 140, height: 18),
          const SizedBox(height: 12),
          SizedBox(
            height: isTv ? 230 : 210,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 5,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => SizedBox(
                width: isTv ? 148 : 126,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SkeletonBox(
                        width: double.infinity,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SkeletonBox(width: 100, height: 13),
                    const SizedBox(height: 4),
                    const SkeletonBox(width: 68, height: 11),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const SkeletonBox(width: 165, height: 18),
          const SizedBox(height: 12),
          SizedBox(
            height: isTv ? 230 : 210,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 5,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => SizedBox(
                width: isTv ? 148 : 126,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SkeletonBox(
                        width: double.infinity,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SkeletonBox(width: 96, height: 13),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Skeleton layout displayed on detail screens while metadata and
/// episodes/chapters are loading.
class DetailSkeletonView extends StatelessWidget {
  const DetailSkeletonView({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(
                width: 120,
                height: 176,
                borderRadius: BorderRadius.circular(12),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    SkeletonBox(width: double.infinity, height: 22),
                    SizedBox(height: 8),
                    SkeletonBox(width: 160, height: 16),
                    SizedBox(height: 14),
                    Row(
                      children: [
                        SkeletonBox(width: 72, height: 26),
                        SizedBox(width: 8),
                        SkeletonBox(width: 84, height: 26),
                      ],
                    ),
                    SizedBox(height: 14),
                    SkeletonBox(width: 132, height: 38),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const SkeletonBox(width: double.infinity, height: 14),
          const SizedBox(height: 8),
          const SkeletonBox(width: double.infinity, height: 14),
          const SizedBox(height: 8),
          const SkeletonBox(width: 220, height: 14),
          const SizedBox(height: 24),
          const SkeletonBox(width: 120, height: 18),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < 8; i++)
                const SkeletonBox(width: 82, height: 40),
            ],
          ),
        ],
      ),
    );
  }
}
