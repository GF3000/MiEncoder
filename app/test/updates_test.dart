import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miencoder/app_controller.dart';
import 'package:miencoder/main.dart';
import 'package:miencoder/services/encoder.dart';
import 'package:miencoder/services/repository.dart';
import 'package:miencoder/services/updates.dart';
import 'package:sembast/sembast_memory.dart';

import 'controller_test.dart' show SilentFeedback;

const apk = 'https://github.com/GF3000/MiEncoder/releases/download/x/x.apk';

http.Response release(String tag, {bool withApk = true}) => http.Response(
  jsonEncode({
    'tag_name': tag,
    'html_url': 'https://github.com/page',
    'assets': [
      {'name': 'notas.txt', 'browser_download_url': 'https://github.com/txt'},
      if (withApk) {'name': 'x.apk', 'browser_download_url': apk},
    ],
  }),
  200,
);

void main() {
  late Repository repo;
  late int calls;
  late DateTime now;
  late http.Response Function() answer;

  setUp(() async {
    repo = Repository(await newDatabaseFactoryMemory().openDatabase('u.db'));
    calls = 0;
    now = DateTime(2026, 12, 17, 9);
    answer = () => release('v1.10.0');
  });

  UpdateService service([String installed = '1.3.0']) => UpdateService(
    repo: repo,
    installed: installed,
    clock: () => now,
    client: MockClient((_) async {
      calls++;
      return answer();
    }),
  );

  test('compara versiones por números, no como texto', () {
    expect(isNewerVersion('v1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('2.0.0', '1.9.9'), isTrue);
    expect(isNewerVersion('1.3.0', '1.3.0'), isFalse);
    expect(isNewerVersion('1.2.9', '1.3.0'), isFalse);
    expect(isNewerVersion('beta', '1.3.0'), isFalse);
  });

  test('una consulta al día, también tras reiniciar', () async {
    final u = await service().checkDaily();
    expect(u!.version, '1.10.0');
    expect(u.url, apk);

    now = DateTime(2026, 12, 17, 23, 59);
    final restarted = service();
    await restarted.init();
    expect(await restarted.checkDaily(), isNull);
    expect(calls, 1);
    expect(restarted.available.value!.version, '1.10.0'); // recordada

    now = DateTime(2026, 12, 18, 0, 1);
    expect(await restarted.checkDaily(), isNotNull);
    expect(calls, 2);
  });

  test('dos comprobaciones a la vez hacen una sola llamada', () async {
    final s = service();
    await Future.wait([s.checkDaily(), s.checkDaily()]);
    expect(calls, 1);
  });

  test('sin conexión no gasta el día; un error de GitHub sí', () async {
    final s = service();
    answer = () => throw http.ClientException('sin red');
    expect(await s.checkDaily(), isNull);
    answer = () => http.Response('limit', 403);
    expect(await s.checkDaily(), isNull);
    expect(calls, 2);
    expect(await s.checkDaily(), isNull);
    expect(calls, 2);
  });

  test('al día: sin aviso, y se olvida tras actualizar', () async {
    expect(await service('1.10.0').checkDaily(), isNull);
    final s = service('1.10.0');
    await s.init();
    expect(s.available.value, isNull);
  });

  test('sin APK adjunto lleva a la página de la versión', () async {
    answer = () => release('v1.10.0', withApk: false);
    expect((await service().checkDaily())!.url, 'https://github.com/page');
  });

  testWidgets('avisa al abrir y queda en Ajustes', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = AppController(
      repo: repo,
      feedback: SilentFeedback(),
      encoder: SimulatedEncoderSource(),
    );
    await tester.runAsync(c.init);
    await tester.pumpWidget(MiEncoderApp(controller: c, updates: service()));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Nueva versión disponible'), findsOneWidget);
    await tester.tap(find.text('Ahora no'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Nueva versión disponible'), findsNothing);

    await tester.tap(find.text('Ajustes'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Disponible la 1.10.0'), findsOneWidget);
    expect(calls, 1);
  });
}
