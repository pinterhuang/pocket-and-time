import 'dart:async';
import 'shell/input_bindings.dart';
import 'package:flutter/material.dart';

import 'shell/ads_service.dart';
import 'shell/api_client.dart';
import 'shell/app_settings.dart';
import 'shell/home_page.dart';
import 'shell/tone_synth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.load();
  await InputBindings.instance.load();
  await AdsService.init();
  await ApiClient.init();
  AppSettings.instance.onUnlockedChanged = () => unawaited(ApiClient.instance.syncAchievements());
  unawaited(ApiClient.instance.syncAchievements(createAccount: false));
  final audio = SoloudToneOutput();
  await audio.init();
  runApp(PocketAndTimeApp(audio: audio));
}

class PocketAndTimeApp extends StatelessWidget {
  const PocketAndTimeApp({super.key, required this.audio});
  final SoloudToneOutput audio;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'POCKET & TIME',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(scaffoldBackgroundColor: const Color(0xFF141312)),
        home: HomePage(audio: audio),
      );
}
