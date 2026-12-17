import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miencoder/app_controller.dart';
import 'package:miencoder/core/frame_parser.dart';
import 'package:miencoder/core/models.dart';
import 'package:miencoder/main.dart';
import 'package:miencoder/services/encoder.dart';
import 'package:miencoder/services/repository.dart';
import 'package:miencoder/ui/session_sheets.dart';
import 'package:sembast/sembast_memory.dart' show newDatabaseFactoryMemory;

import 'controller_test.dart' show SilentFeedback;

void main() {
  late Repository repo;
  late AppController c;
  late List<Player> people;

  Future<AppController> build() async {
    final x = AppController(
      repo: repo,
      feedback: SilentFeedback(),
      encoder: SimulatedEncoderSource(),
    );
    await x.init();
    return x;
  }

  setUp(() async {
    repo = Repository(await newDatabaseFactoryMemory().openDatabase('g.db'));
    c = await build();
    people = [
      for (var i = 1; i <= 14; i++)
        await c.addPlayer('Atleta ${'$i'.padLeft(2, '0')}'),
    ];
  });

  List<String> ids(int from, int to) => [
    for (final p in people.sublist(from - 1, to)) p.id,
  ];

  group('Datos', () {
    test('en varios grupos, y sobrevive a un reinicio', () async {
      final cadete = await c.addGroup('Cadete');
      final porteros = await c.addGroup('Porteros');
      await c.setInGroups(ids(1, 3), {cadete.id: true});
      await c.setInGroups(ids(3, 4), {porteros.id: true});

      final c2 = await build();
      expect(c2.groupPlayers(cadete.id).map((p) => p.id), ids(1, 3));
      expect(c2.groupsOf(people[2].id).map((g) => g.name), [
        'Cadete',
        'Porteros',
      ]);
    });

    test('nombres: sin duplicar y en orden natural', () async {
      final a = await c.addGroup('Sub-10');
      await c.addGroup('Sub-8');
      expect((await c.addGroup(' sub-10 ')).id, a.id);
      expect(c.sortedGroups.map((g) => g.name), ['Sub-8', 'Sub-10']);
      expect(await c.renameGroup(a.id, 'SUB-8'), isFalse);
      expect(await c.renameGroup(a.id, 'SUB-10'), isTrue);
    });

    test('borrar un grupo conserva a los deportistas', () async {
      final g = await c.addGroup('Cadete');
      await c.setInGroups(ids(1, 3), {g.id: true});
      await c.deleteGroup(g.id);
      expect(c.players.length, 14);
      expect((await build()).groups, isEmpty);
    });

    test('borrar un deportista lo saca de sus grupos', () async {
      final g = await c.addGroup('Cadete');
      await c.setInGroups(ids(1, 2), {g.id: true});
      await c.deletePlayer(people.first.id, deleteData: false);
      expect((await repo.groups()).single.playerIds, ids(2, 2));
    });

    test('se sincroniza: cambios pendientes y lápida', () async {
      final g = await c.addGroup('Cadete');
      await c.setInGroups(ids(1, 2), {g.id: true});
      final out = await repo.outgoing('groups');
      expect(out.single['players'], ids(1, 2));

      final other = Repository(
        await newDatabaseFactoryMemory().openDatabase('o.db'),
      );
      expect(await other.applyRemote('groups', out.single), isTrue);
      expect((await other.groups()).single.name, 'Cadete');

      await repo.markSynced('groups', out);
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await c.deleteGroup(g.id);
      final gone = await repo.outgoing('groups');
      await other.applyRemote('groups', gone.single);
      expect(await other.groups(), isEmpty);
    });

    test('convocar y quitar a un grupo entero', () async {
      await c.addToSession(people[1].id);
      await c.addAllToSession(ids(1, 4));
      expect(c.activeSession!.playerIds.toSet(), ids(1, 4).toSet());
      c.setActive(people[2].id);
      await c.removeAllFromSession(ids(2, 4));
      expect(c.activeSession!.playerIds, ids(1, 1));
      expect(c.activePlayerId, isNull);
    });
  });

  group('Pantallas', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await settle(t);
    }

    Future<void> openPlayers(WidgetTester t) async {
      t.view.physicalSize = const Size(800, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MiEncoderApp(controller: c));
      await settle(t);
      await tap(t, find.text('Jugadores'));
    }

    Finder key(String k) => find.byKey(Key(k));

    testWidgets('Editar grupo → Añadir deportistas → tocar a 12', (t) async {
      late PlayerGroup g;
      await t.runAsync(() async => g = await c.addGroup('Cadete'));
      await openPlayers(t);
      await tap(t, key('group-${g.id}'));
      await tap(t, key('group-edit'));
      await tap(t, key('group-add-players'));
      for (final p in people.take(12)) {
        await t.scrollUntilVisible(
          key('add-${p.id}'),
          80,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet).last,
                matching: find.byType(Scrollable),
              )
              .last,
        );
        await tap(t, key('add-${p.id}'));
      }
      expect(c.groupPlayers(g.id), isEmpty); // nada hasta confirmar
      expect(find.text('Añadir a 12 deportistas'), findsOneWidget);
      await tap(t, key('add-confirm'));
      expect(c.groupPlayers(g.id).length, 12);
      expect(t.takeException(), isNull);
    });

    testWidgets('crear deportista eligiendo grupo', (t) async {
      late PlayerGroup a, b;
      await t.runAsync(() async {
        a = await c.addGroup('Cadete');
        b = await c.addGroup('Porteros');
      });
      await openPlayers(t);
      await tap(t, key('group-${a.id}')); // el filtrado viene marcado
      await tap(t, find.byType(FloatingActionButton));
      await t.enterText(key('player-name'), 'Nuria');
      await tap(t, key('player-group-${b.id}'));
      await tap(t, find.widgetWithText(FilledButton, 'Añadir'));
      final p = c.players.firstWhere((p) => p.name == 'Nuria');
      expect(c.groupsOf(p.id).map((g) => g.name), ['Cadete', 'Porteros']);
    });

    testWidgets('editar deportista: cambia nombre y grupos', (t) async {
      late PlayerGroup a, b;
      await t.runAsync(() async {
        a = await c.addGroup('Cadete');
        b = await c.addGroup('Juvenil');
        await c.setInGroups(ids(1, 1), {a.id: true});
      });
      await openPlayers(t);
      await tap(
        t,
        find.descendant(
          of: key('player-${people.first.id}'),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tap(t, find.text('Editar'));
      await t.enterText(key('player-name'), 'Ana');
      await tap(t, key('player-group-${a.id}'));
      await tap(t, key('player-group-${b.id}'));
      await tap(t, find.text('Guardar'));
      expect(c.playerById(people.first.id)!.name, 'Ana');
      expect(c.groupsOf(people.first.id).single.name, 'Juvenil');
    });

    testWidgets('buscar encuentra a cualquiera aunque haya filtro', (t) async {
      late PlayerGroup g;
      await t.runAsync(() async {
        g = await c.addGroup('Cadete');
        await c.setInGroups(ids(1, 2), {g.id: true});
      });
      await openPlayers(t);
      await tap(t, key('group-${g.id}'));
      expect(key('player-${people[5].id}'), findsNothing);
      await t.enterText(key('players-search'), 'atleta 06');
      await settle(t);
      expect(key('player-${people[5].id}'), findsOneWidget);
    });

    testWidgets('selección múltiple: asignar grupo', (t) async {
      late PlayerGroup g;
      await t.runAsync(() async => g = await c.addGroup('Cadete'));
      await openPlayers(t);
      await t.longPress(key('player-${people[0].id}'));
      await settle(t);
      await tap(t, key('player-${people[1].id}'));
      await tap(t, key('players-assign'));
      await tap(t, key('assign-${g.id}'));
      expect(c.groupPlayers(g.id).map((p) => p.id), ids(1, 2));
    });

    testWidgets('convocar un grupo y nueva sesión con grupo', (t) async {
      late PlayerGroup g;
      await t.runAsync(() async {
        g = await c.addGroup('Cadete');
        await c.setInGroups(ids(1, 5), {g.id: true});
      });
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      List<String>? start;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Column(
              children: [
                TextButton(
                  onPressed: () => showConvokeSheet(ctx, c),
                  child: const Text('convocar'),
                ),
                TextButton(
                  onPressed: () async =>
                      start = await askNewSessionPlayers(ctx, c),
                  child: const Text('nueva'),
                ),
              ],
            ),
          ),
        ),
      );
      await tap(t, find.text('convocar'));
      await tap(t, key('group-${g.id}'));
      await tap(t, find.text('Añadir a los 5'));
      expect(c.activeSession!.playerIds.length, 5);
      expect(find.text('Quitar a los 5'), findsOneWidget);
      await tap(t, find.text('Listo'));

      await tap(t, find.text('nueva'));
      await tap(t, key('session-group-${g.id}'));
      expect(start, ids(1, 5));
      expect(t.takeException(), isNull);
    });

    testWidgets('comparar: el grupo sale como filtro', (t) async {
      late PlayerGroup g;
      await t.runAsync(() async {
        g = await c.addGroup('Cadete');
        await c.setInGroups(ids(1, 2), {g.id: true});
        for (final p in people.take(3)) {
          await c.addToSession(p.id);
          c.setActive(p.id);
          c.onFrame(parseFrameText('50.00 0.80 0.85 1.30')!);
        }
      });
      await openPlayers(t);
      await tap(t, find.text('Perfil'));
      await tap(t, find.text('Equipo'));
      await tap(t, key('compare-group-${g.id}'));
      final list = key('compare-list');
      Finder row(int i) =>
          find.descendant(of: list, matching: find.text('Atleta 0$i'));
      expect(row(1), findsOneWidget);
      expect(row(3), findsNothing);
    });
  });
}
