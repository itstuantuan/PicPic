import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const onboardingStorage = FlutterSecureStorage();
const profileKey = 'onboarding.profile.v1';
const ink = Color(0xff5a1423);
const paper = Color(0xfffdf6ef);
const blush = Color(0xfff4e6e0);

class Onboarding extends StatefulWidget {
  const Onboarding({
    super.key,
    required this.onFinished,
    this.previewPlan = false,
  });
  final bool previewPlan;
  final VoidCallback onFinished;
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  static const pains = [
    '不知道怎么摆姿势',
    '双手不知道放哪里',
    '找不到合适的脸部角度',
    '体态与站姿不够自然',
    '合照时不知道怎么配合',
  ];
  static const scenes = ['日常', '旅行', '约会', '个人头像', '朋友合照'];
  static const sceneDetails = ['记录生活', '留住旅途', '浪漫时刻', '展现自己', '分享快乐'];
  static const styles = ['自然清新', '文艺氛围', '优雅气质', '极简高级', '松弛随性', '温柔浪漫'];
  static const sceneImages = ['Daily', 'Travel', 'Date', 'Headshot', 'Friends'];
  static const moodImages = [
    'MoodFresh',
    'MoodArtistic',
    'MoodGrace',
    'MoodRefined',
    'MoodEffortless',
    'MoodRomantic',
  ];
  late int page = widget.previewPlan ? 6 : 0;
  int scene = 1;
  late final pain = widget.previewPlan ? <int>{0, 1} : <int>{};
  late final mood = widget.previewPlan ? <int>{0, 4} : <int>{0, 5};
  bool saving = false, captured = false;
  bool showSelectionHint = false;
  Timer? hintTimer;
  void promptForSelection() {
    hintTimer?.cancel();
    setState(() => showSelectionHint = true);
    hintTimer = Timer(const Duration(seconds: 2), () {
      setState(() => showSelectionHint = false);
    });
  }

  @override
  void dispose() {
    hintTimer?.cancel();
    super.dispose();
  }

  List<String> get titles => [
    '每次面对镜头\n都知道怎么拍',
    '你本来就好看，\n换个姿势，更自然',
    '拍照时，\n哪些地方最让你困扰？',
    '最近，\n想拍些什么？',
    '想拍出\n什么样的感觉？',
    '好看的照片，\n原来可以这么简单',
    '你的专属${scenes[scene]}\n拍照方案准备好了',
  ];
  static const subtitles = [
    '选对姿势，跟着引导，拍出最自然的自己',
    '不知道手往哪放，面对镜头拘谨？只需要一点小改变',
    '可以选择多项，我们会为你提供针对性的指导',
    '选择一个你近期最想拍摄的场景',
    '喜欢的风格都可以选',
    '找到姿势 — 跟随引导 — 按下快门',
    '从你喜欢的风格出发，找到更适合你的拍照方式',
  ];

  Future<void> finish() async {
    if (saving) return;
    if (widget.previewPlan) {
      widget.onFinished();
      return;
    }
    setState(() => saving = true);
    try {
      await onboardingStorage.write(
        key: profileKey,
        value: jsonEncode({
          'subscriptionIntro': true,
          'scene': scenes[scene],
          'styles': mood.map((i) => styles[i]).toList(),
          'focus': pain.map((i) => pains[i]).toList(),
        }),
      );
      if (mounted) {
        setState(() => saving = false);
        widget.onFinished();
      }
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存拍摄偏好，请重试')));
      }
    }
  }

  Widget photo(String name, {double? height, BoxFit fit = BoxFit.cover}) =>
      Image.asset(
        'assets/onboarding/img$name.png',
        width: double.infinity,
        height: height,
        fit: fit,
      );
  void toggle(Set<int> values, int i) => setState(() {
    showSelectionHint = false;
    if (!values.remove(i)) values.add(i);
  });
  Widget glyph(String name, double size) => SvgPicture.asset(
    'assets/onboarding/$name.svg',
    width: size,
    height: size,
  );
  Widget card(int i) {
    final single = page == 3;
    final selected = single ? scene == i : mood.contains(i);
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () => single ? setState(() => scene = i) : toggle(mood, i),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (single) ...[
                ColoredBox(color: selected ? ink : blush),
                Positioned(
                  left: 5,
                  right: 5,
                  top: 5,
                  height: 90,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: photo(sceneImages[i]),
                  ),
                ),
                Positioned(
                  top: 101,
                  left: 0,
                  right: 0,
                  child: Text(
                    '${scenes[i]} · ${sceneDetails[i]}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: selected ? Colors.white : ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ] else ...[
                photo(moodImages[i]),
                const Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 54,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black38],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 10,
                  child: Text(
                    styles[i],
                    style: const TextStyle(
                      color: paper,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (selected) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: ink, width: 3),
                    ),
                  ),
                  Positioned(
                    top: 9,
                    right: 9,
                    child: CircleAvatar(
                      radius: 10.5,
                      backgroundColor: ink,
                      child: glyph('check', 15),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !saving && (page != 4 || mood.isNotEmpty);
    final top = page < 2 ? 595.0 : 122.0;
    final titleSize = page == 0 ? 30.0 : 32.0;
    return Scaffold(
      backgroundColor: paper,
      body: Stack(
        fit: StackFit.expand,
        children: [
          page == 0
              ? AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle.light,
                  child: photo('Cover'),
                )
              : Opacity(opacity: .05, child: photo('Fabric')),
          SafeArea(
            minimum: const EdgeInsets.only(top: 46, bottom: 34),
            child: LayoutBuilder(
              builder: (context, bounds) {
                const contentHeight = 764.0;
                final scale = math.min(
                  bounds.maxWidth / 390,
                  bounds.maxHeight / contentHeight,
                );
                final height = bounds.maxHeight / scale;
                final extra = height - contentHeight;
                return FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: 390,
                    height: height,
                    child: Stack(
                      children: [
                        if (page == 1)
                          Positioned(
                            left: 23,
                            top: 76,
                            width: 344,
                            height: 436,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: photo('Before'),
                            ),
                          ),
                        Positioned(
                          left: 23,
                          top: top - 46 + (page < 2 ? extra : 0),
                          width: 344,
                          child: Text(
                            titles[page],
                            style: TextStyle(
                              fontSize: titleSize,
                              height: 42 / titleSize,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                        ),
                        Positioned(
                          left: 23,
                          top: top + 52 + (page < 2 ? extra : 0),
                          width: 344,
                          child: Text(
                            subtitles[page],
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              color: page == 0 ? ink : const Color(0xff79696c),
                            ),
                          ),
                        ),
                        if (page > 0)
                          Positioned(
                            left: 18,
                            top: 8,
                            width: 40,
                            height: 40,
                            child: IconButton(
                              tooltip: '返回',
                              onPressed: saving
                                  ? null
                                  : () => setState(() {
                                      showSelectionHint = false;
                                      page--;
                                    }),
                              icon: glyph(page == 1 ? 'back' : 'previous', 24),
                            ),
                          ),
                        if (page >= 2 && page <= 4)
                          Positioned(
                            left: 127,
                            top: 25,
                            width: 240,
                            height: 5,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: (page - 1) / 3,
                                color: ink,
                                backgroundColor: const Color(0xffe8dcd7),
                              ),
                            ),
                          ),
                        if (page == 2)
                          for (int i = 0; i < pains.length; i++)
                            Positioned(
                              left: 23,
                              top: 215 + i * 66,
                              width: 344,
                              height: 56,
                              child: Semantics(
                                button: true,
                                selected: pain.contains(i),
                                child: Material(
                                  color: pain.contains(i) ? ink : blush,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    onTap: () => toggle(pain, i),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            pains[i],
                                            style: TextStyle(
                                              fontSize: 14,
                                              color: pain.contains(i)
                                                  ? Colors.white
                                                  : ink,
                                            ),
                                          ),
                                          const Spacer(),
                                          if (pain.contains(i))
                                            glyph('check', 20)
                                          else
                                            Container(
                                              width: 20,
                                              height: 20,
                                              decoration: BoxDecoration(
                                                border: Border.all(color: ink),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        if (page == 3 || page == 4)
                          for (
                            int i = 0;
                            i < (page == 3 ? scenes.length : styles.length);
                            i++
                          )
                            Positioned(
                              left: 23 + (i % 2) * 178,
                              top: 215 + (i ~/ 2) * 146,
                              width: 166,
                              height: 130,
                              child: card(i),
                            ),
                        if (page == 5) ...[
                          Positioned(
                            left: 87.5,
                            top: 226,
                            width: 215,
                            height: 400,
                            child: photo('Camera', fit: BoxFit.fill),
                          ),
                          if (!captured)
                            Positioned(
                              left: 0,
                              top: 452.88,
                              width: 390,
                              height: 80,
                              child: photo("PoseStrip", fit: BoxFit.fill),
                            ),
                          if (captured)
                            Positioned(
                              left: 87.5,
                              top: 267,
                              width: 215,
                              height: 287,
                              child: photo(''),
                            ),
                          Positioned(
                            left: 167,
                            top: 554,
                            width: 56,
                            height: 56,
                            child: Tooltip(
                              message: captured ? '重新演示' : '按下快门',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    setState(() => captured = !captured),
                              ),
                            ),
                          ),
                        ],
                        if (page == 6)
                          Positioned(
                            left: 23,
                            top: 215,
                            width: 344,
                            height: 436,
                            child: PhotoPlanCard(
                              scene: scenes[scene],
                              styles: mood.map((i) => styles[i]).toList(),
                              pains: pain.map((i) => pains[i]).toList(),
                            ),
                          ),
                        Positioned(
                          left: 311,
                          bottom: 26,
                          width: 56,
                          height: 56,
                          child: IconButton.filled(
                            tooltip: page == 6 ? '保存方案并登录' : '下一步',
                            style: IconButton.styleFrom(
                              backgroundColor: page == 2 && pain.isEmpty
                                  ? const Color(0xffaa8285)
                                  : ink,
                            ),
                            onPressed: !enabled
                                ? null
                                : page == 6
                                ? finish
                                : () {
                                    if (page == 2 && pain.isEmpty) {
                                      promptForSelection();
                                      return;
                                    }
                                    setState(() => page++);
                                  },
                            icon: glyph('next', 24),
                          ),
                        ),
                        if (page == 2 && showSelectionHint)
                          Positioned(
                            left: 23,
                            right: 23,
                            bottom: 62,
                            height: 45,
                            child: IgnorePointer(
                              child: Semantics(
                                liveRegion: true,
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xee321d21),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    '请至少选择一项',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class PhotoPlanCard extends StatelessWidget {
  const PhotoPlanCard({
    super.key,
    required this.scene,
    required this.styles,
    required this.pains,
  });
  final String scene;
  final List<String> styles, pains;
  @override
  Widget build(BuildContext context) {
    const focusLabels = ['姿势', '手部动作', '脸部角度', '站姿', '合照'];
    const moodLabels = ['自然', '文艺', '优雅', '极简', '随性', '浪漫'];
    final feel = styles.map((label) {
      final i = _OnboardingState.styles.indexOf(label);
      return i < 0 ? label : moodLabels[i];
    });
    final focus = pains.map((label) {
      final i = _OnboardingState.pains.indexOf(label);
      return i < 0 ? label : focusLabels[i];
    });
    return DecoratedBox(
      decoration: BoxDecoration(
        color: blush,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'YOUR PHOTO PLAN',
              style: TextStyle(
                color: ink,
                fontSize: 10,
                letterSpacing: 1.4,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${feel.take(2).join()}的$scene写真',
              style: const TextStyle(
                color: ink,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 14),
            for (final item in [
              ('拍摄场景', scene),
              ('期望风格', feel.join(' · ')),
              ('指导重点', focus.join(' · ')),
            ])
              Padding(
                padding: EdgeInsets.only(bottom: item.$1 == '指导重点' ? 14 : 13),
                child: Row(
                  children: [
                    SizedBox(
                      width: 123,
                      child: Text(
                        item.$1,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xff79696c),
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        item.$2,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1, thickness: 1, color: Color(0x335a1423)),
            const SizedBox(height: 14),
            const Text(
              '从这两个姿势开始',
              style: TextStyle(
                color: ink,
                fontSize: 14,
                height: 20 / 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: '随地优雅坐',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 145 / 197,
                        child: Image.asset(
                          'assets/onboarding/imgSit.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Semantics(
                    label: '经典站姿',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 145 / 197,
                        child: Image.asset(
                          'assets/onboarding/imgStand.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
