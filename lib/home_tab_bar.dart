import 'features/home_strings.dart';
import 'features/language_settings.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

class HomeTabBar extends StatelessWidget {
  const HomeTabBar({
    super.key,
    this.profileSelected = false,
    required this.onCamera,
    required this.onPoses,
    required this.onProfile,
  });

  final bool profileSelected;
  final VoidCallback onCamera;
  final VoidCallback onPoses;
  final VoidCallback onProfile;

  static const ink = Color(0xff5a1423);

  Widget glass(Widget child, {bool selected = false}) {
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: BorderSide(
              color: Colors.white.withValues(alpha: selected ? .85 : .55),
            ),
          ),
        ),
        child: child,
      ),
    );
  }

  Widget tab(String label, String asset, bool selected, VoidCallback onTap) {
    final content = SizedBox(
      width: 84,
      height: 44,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 24 / 34,
              child: SvgPicture.asset(
                'assets/onboarding/nav-$asset.svg',
                width: 24,
                height: 34,
              ),
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              height: 1.1,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ExcludeSemantics(
          child: selected ? glass(content, selected: true) : content,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom: math.max(32, MediaQuery.viewPaddingOf(context).bottom - 2),
    ),
    child: Center(
      heightFactor: 1,
      child: SizedBox(
        height: 56,
        child: OverflowBox(
          minHeight: 56,
          maxHeight: 72,
          child: ValueListenableBuilder(
            valueListenable: appLanguage,
            builder: (_, lang, _) => _NativeBarHost(bar: this, language: lang),
          ),
        ),
      ),
    ),
  );

  Widget fallback(AppLanguage lang) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      glass(
        SizedBox.square(
          dimension: 56,
          child: IconButton(
            tooltip: lang.openCamera,
            onPressed: onCamera,
            icon: SvgPicture.asset(
              'assets/onboarding/nav-camera.svg',
              width: 25,
              height: 20,
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      glass(
        Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              tab(lang.posesTab, 'poses', !profileSelected, onPoses),
              const SizedBox(width: 6),
              tab(lang.profileTab, 'profile', profileSelected, onProfile),
            ],
          ),
        ),
      ),
    ],
  );
}

class _NativeBarHost extends StatefulWidget {
  const _NativeBarHost({required this.bar, required this.language});
  final AppLanguage language;
  final HomeTabBar bar;
  @override
  State<_NativeBarHost> createState() => _NativeBarHostState();
}

class _NativeBarHostState extends State<_NativeBarHost> {
  static const type = 'picpic/home_tab_bar';
  bool native = false;
  MethodChannel? channel;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) checkSupport();
  }

  Future<void> checkSupport() async {
    try {
      final available = await const MethodChannel(type)
          .invokeMethod<bool>('supported');
      if (mounted && available == true) setState(() => native = true);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  void attach(int id) {
    channel?.setMethodCallHandler(null);
    channel = MethodChannel('$type/$id')
      ..setMethodCallHandler((call) async {
        switch (call.method) {
          case 'camera':
            widget.bar.onCamera();
          case 'poses':
            widget.bar.onPoses();
          case 'profile':
            widget.bar.onProfile();
        }
      });
  }

  @override
  void dispose() {
    channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => native
      ? SizedBox(
          width: 270,
          height: 72,
          child: UiKitView(
            key: ValueKey((widget.bar.profileSelected, widget.language)),
            viewType: type,
            creationParams: {
              'profileSelected': widget.bar.profileSelected,
              'poses': widget.language.posesTab,
              'profile': widget.language.profileTab,
              'camera': widget.language.openCamera,
            },
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: attach,
          ),
        )
      : widget.bar.fallback(widget.language);
}
