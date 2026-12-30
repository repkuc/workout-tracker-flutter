import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_diary/widgets/tab_visibility.dart';

// Приложение для тестов экранов: переводы, шрифт и размер как на телефоне.

// Переводы читаем с диска синхронно: загрузка ассетов в testWidgets зависает
class _FileLoader extends AssetLoader {
  const _FileLoader();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      json.decode(File('$path/${locale.languageCode}.json').readAsStringSync());
}

// Для setUpAll
Future<void> initTestApp() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  EasyLocalization.logger.enableBuildModes = []; // без отладочного вывода
  await EasyLocalization.ensureInitialized();
  // Настоящий Roboto — ширина текста как на телефоне
  final fonts = Directory(
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
  final loader = FontLoader('Roboto');
  for (final name in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
    final file = File('${fonts.path}/$name');
    loader
        .addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

// Для setUp: плагинов в тестах нет. Звук таймера отдыха — на всё отвечаем
// «ок», версия приложения («Настройки») — любая.
void mockPlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) {
    final Object? reply;
    if (channel.startsWith('xyz.luan/audioplayers')) {
      reply = null;
    } else if (channel == 'dev.fluttercommunity.plus/package_info') {
      reply = {
        'appName': 'x',
        'packageName': 'x',
        'version': '1.0.0',
        'buildNumber': '1',
      };
    } else {
      return handler?.call(message);
    }
    return Future.value(
        const StandardMethodCodec().encodeSuccessEnvelope(reply));
  };
  addTearDown(() => messenger.allMessagesHandler = null);
}

// Показать home на экране size (dp). statusBar — высота строки состояния.
Future<void> pumpTestApp(
  WidgetTester tester,
  Widget home, {
  required Size size,
  String lang = 'ru',
  double textScale = 1,
  double statusBar = 0,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(top: statusBar * 3);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(EasyLocalization(
    supportedLocales: const [Locale('ru'), Locale('lv'), Locale('en')],
    path: 'assets/translations',
    assetLoader: const _FileLoader(),
    startLocale: Locale(lang),
    fallbackLocale: const Locale('en'),
    saveLocale: false,
    child: Builder(
      builder: (context) => MaterialApp(
        theme: ThemeData.dark(),
        localizationsDelegates: context.localizationDelegates,
        supportedLocales: context.supportedLocales,
        locale: context.locale,
        navigatorObservers: [appRouteObserver],
        home: home,
      ),
    ),
  ));
}
