import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'onboarding.dart' show onboardingStorage, paper;

enum AppLanguage {
  simplified(
    '简体中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  ),
  traditional(
    '繁體中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ),
  english('English', Locale('en')),
  japanese('日本語', Locale('ja')),
  korean('한국어', Locale('ko'));

  const AppLanguage(this.label, this.locale);
  final String label;
  final Locale locale;
  String get title =>
      translate('语言设置', 'Language settings', '語言設定', '言語設定', '언어 설정');
  String translate(String zh, String en, String tw, String ja, String ko) =>
      switch (this) {
        simplified => zh,
        traditional => tw,
        english => en,
        japanese => ja,
        korean => ko,
      };
}

final appLanguage = ValueNotifier(AppLanguage.simplified);
const _key = 'profile.language';

Future<void> loadAppLanguage() async {
  final saved = await onboardingStorage.read(key: _key);
  appLanguage.value =
      AppLanguage.values
          .where((lang) => lang.locale.toLanguageTag() == saved)
          .firstOrNull ??
      AppLanguage.simplified;
}

class LanguageSettingsPage extends StatefulWidget {
  const LanguageSettingsPage({super.key});
  @override
  State<LanguageSettingsPage> createState() => _LanguageSettingsPageState();
}

class _LanguageSettingsPageState extends State<LanguageSettingsPage> {
  bool saving = false;
  Future<void> select(AppLanguage language) async {
    if (saving || language == appLanguage.value) return;
    saving = true;
    try {
      await onboardingStorage.write(
        key: _key,
        value: language.locale.toLanguageTag(),
      );
      appLanguage.value = language;
    } on Exception {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              appLanguage.value.translate(
                '保存失败，请重试',
                'Could not save. Please try again.',
                '儲存失敗，請重試',
                '保存できませんでした。もう一度お試しください',
                '저장하지 못했습니다. 다시 시도해 주세요.',
              ),
            ),
          ),
        );
    } finally {
      saving = false;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: appLanguage,
    builder: (context, current, _) {
      const wine = Color(0xff710014);
      return Scaffold(
        backgroundColor: paper,
        appBar: AppBar(
          backgroundColor: paper,
          foregroundColor: wine,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
          toolbarHeight: 56,
          leadingWidth: 76,
          centerTitle: true,
          title: Text(
            current.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
            icon: SvgPicture.asset(
              'assets/onboarding/paywall-back.svg',
              width: 24,
              height: 24,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 24),
            itemCount: AppLanguage.values.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, i) {
              final lang = AppLanguage.values[i];
              final selected = lang == current;
              return Semantics(
                selected: selected,
                button: true,
                child: Material(
                  color: const Color(0xfff7ebe6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: selected
                        ? const BorderSide(color: wine, width: 2)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => select(lang),
                    child: SizedBox(
                      height: 56,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: selected ? 18 : 16,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                lang.label,
                                style: TextStyle(
                                  color: selected
                                      ? wine
                                      : const Color(0xff79696c),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (selected)
                              SvgPicture.asset(
                                'assets/onboarding/language-check.svg',
                                width: 22,
                                height: 22,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    },
  );
}
