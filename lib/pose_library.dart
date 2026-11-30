import 'package:flutter/material.dart';

import 'poses.dart';
import 'theme.dart';

/// 姿势库整页：分类筛选 + 收藏 + 两列卡片，点卡片返回所选姿势。
class PoseLibraryPage extends StatefulWidget {
  const PoseLibraryPage({super.key, required this.current});
  final Pose current;

  @override
  State<PoseLibraryPage> createState() => _PoseLibraryPageState();
}

class _PoseLibraryPageState extends State<PoseLibraryPage> {
  static const all = '全部';
  static const starred = '收藏';
  String filter = all;

  List<Pose> get shown => switch (filter) {
    all => Pose.values,
    starred => Pose.values.where(favorites.contains).toList(),
    _ => Pose.values
        .where((p) => p.category.label == filter)
        .toList(),
  };

  @override
  Widget build(BuildContext context) {
    final poses = shown;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text(
                    '发现姿势',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Tone.card,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      tooltip: '返回取景',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Tone.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final label in [
                      all,
                      starred,
                      for (final c in PoseCategory.values) c.label,
                    ]) ...[
                      _FilterPill(
                        label: label,
                        heart: label == starred,
                        selected: filter == label,
                        onTap: () => setState(() => filter = label),
                      ),
                      const SizedBox(width: 10),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: poses.isEmpty
                    ? const Center(
                        child: Text(
                          '还没有收藏的姿势\n点卡片右上角的爱心收藏',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54, height: 1.6),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.only(bottom: 24),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 14,
                              childAspectRatio: .74,
                            ),
                        itemCount: poses.length,
                        itemBuilder: (context, index) => _PoseCard(
                          pose: poses[index],
                          selected: poses[index] == widget.current,
                          onStar: () => setState(() {
                            favorites.contains(poses[index])
                                ? favorites.remove(poses[index])
                                : favorites.add(poses[index]);
                          }),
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.heart = false,
  });
  final String label;
  final bool selected, heart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? Tone.text : Tone.card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (heart) ...[
            Icon(
              Icons.favorite_border,
              size: 15,
              color: selected ? Tone.cream : Tone.text,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? Tone.cream : Tone.text,
            ),
          ),
        ],
      ),
    ),
  );
}

class _PoseCard extends StatelessWidget {
  const _PoseCard({
    required this.pose,
    required this.selected,
    required this.onStar,
  });
  final Pose pose;
  final bool selected;
  final VoidCallback onStar;

  @override
  Widget build(BuildContext context) {
    final starred = favorites.contains(pose);
    return GestureDetector(
      onTap: () => Navigator.pop(context, pose),
      child: Container(
        decoration: BoxDecoration(
          color: Tone.card,
          borderRadius: BorderRadius.circular(24),
          border: selected ? Border.all(color: Tone.burgundy, width: 1.6) : null,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 20, 14, 40),
                child: Image.asset(
                  pose.asset,
                  cacheWidth: 360,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  tooltip: starred ? '取消收藏' : '收藏',
                  onPressed: onStar,
                  iconSize: 20,
                  icon: Icon(
                    starred ? Icons.favorite : Icons.favorite_border,
                    color: starred ? Tone.burgundy : Tone.text,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 12,
              child: Text(
                pose.title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
