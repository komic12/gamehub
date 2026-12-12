import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamehub_by_komic/main.dart';
import 'package:gamehub_by_komic/engines/checkers_engine.dart';
import 'package:gamehub_by_komic/engines/ludo_engine.dart';
import 'package:gamehub_by_komic/models/player_experience.dart';
import 'package:gamehub_by_komic/models/lan_room.dart';
import 'package:gamehub_by_komic/screens/match_history_screen.dart';
import 'package:gamehub_by_komic/screens/splash_screen.dart';
import 'package:gamehub_by_komic/screens/game_board_screen.dart';
import 'package:gamehub_by_komic/screens/cpu_setup_screen.dart';
import 'package:gamehub_by_komic/screens/room_screen.dart';
import 'package:gamehub_by_komic/screens/tournaments_screen.dart';
import 'package:gamehub_by_komic/services/lan_game_service.dart';
import 'package:gamehub_by_komic/services/player_experience_service.dart';
import 'package:gamehub_by_komic/services/profile_service.dart';
import 'package:gamehub_by_komic/widgets/ludo_board.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('room screens show no host IP address to players', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RoomScreen(
          gameName: 'Chess',
          username: 'Host',
          isHost: true,
          service: _FakeLanGameService(hostMode: true),
        ),
      ),
    );
    await tester.tap(find.text('Create room'));
    await tester.pump();
    await tester.pump();

    expect(find.text('ROOM CODE'), findsOneWidget);
    expect(find.text('ABC234'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    final visibleText = [
      ...tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
      ...tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((text) => text.data),
    ].whereType<String>().join('\n');
    expect(visibleText, isNot(matches(RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}\b'))));
    expect(visibleText, isNot(contains('IPv4')));
    expect(visibleText, isNot(contains('Host:')));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('join screen keeps room code entry without address fields', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RoomScreen(
          gameName: 'Chess',
          username: 'Guest',
          isHost: false,
          service: _FakeLanGameService(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('ROOM CODE'), findsOneWidget);
    expect(find.text('Scan QR'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.textContaining('IPv4'), findsNothing);
    expect(find.textContaining('address'), findsNothing);
    expect(find.text('Port'), findsNothing);
  });

  testWidgets('splash displays the supplied GameHub logo and branding', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

    expect(find.byKey(const ValueKey('gamehub-logo')), findsOneWidget);
    expect(find.text('GameHub', findRichText: true), findsOneWidget);
    expect(find.text('PLAY  •  CONNECT  •  COMPETE'), findsOneWidget);
  });

  testWidgets('shows the home screen when profile initialization completes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final profileService = ProfileService();
    await tester.pumpWidget(GameHubApp(profileService: profileService));
    await tester.pumpAndSettle();

    expect(find.text('PLAY WITH FRIENDS'), findsOneWidget);
    expect(find.text('CREATE GAME'), findsOneWidget);
    expect(find.text('JOIN GAME'), findsOneWidget);
    expect(find.text('Solo Play'), findsOneWidget);
    for (final title in [
      'Leaderboards',
      'Friends & invitations',
      'Achievements',
      'Match history',
      'Settings',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('Solo Play setup launches Chess with the selected difficulty', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: CpuSetupScreen(username: 'Tester')),
    );

    await tester.tap(find.text('Hard'));
    await tester.pump();
    final start = find.byKey(const ValueKey('start-chess-solo'));
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(find.text('Chess • Solo Play • Hard'), findsOneWidget);
    expect(find.text('White • Tester'), findsOneWidget);
    expect(find.text('Black • Computer'), findsOneWidget);
    expect(find.text('Your turn • White'), findsOneWidget);
  });

  testWidgets('Solo Play setup launches Checkers with the chosen difficulty', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: CpuSetupScreen(username: 'Tester')),
    );

    await tester.tap(find.text('Checkers'));
    await tester.pump();
    await tester.tap(find.text('Hard'));
    await tester.pump();
    final start = find.byKey(const ValueKey('start-checkers-solo'));
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(find.text('Checkers • Solo Play • Hard'), findsOneWidget);
    expect(find.text('Red • Tester'), findsOneWidget);
    expect(find.text('Black • Computer'), findsOneWidget);
    expect(find.text('Your turn • Red'), findsOneWidget);
  });

  testWidgets(
    'Solo Play makes a computer reply, blocks moves while thinking, and restarts',
    (tester) async {
      final response = Completer<String>();
      await tester.pumpWidget(
        MaterialApp(
          home: GameBoardScreen.solo(
            username: 'Tester',
            soloDifficulty: 'Easy',
            soloMoveSelector: (_) => response.future,
          ),
        ),
      );

      final e2 = find.byKey(const ValueKey('chess-square-e2'));
      await tester.ensureVisible(e2);
      await tester.tap(e2);
      await tester.pump();
      final e4 = find.byKey(const ValueKey('chess-square-e4'));
      await tester.ensureVisible(e4);
      await tester.tap(e4);
      await tester.pump();

      expect(find.text('Computer thinking…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chess-square-e7')));
      await tester.pump();
      expect(find.byKey(const ValueKey('chess-legal-target-e5')), findsNothing);

      response.complete('e5');
      await tester.pumpAndSettle();
      expect(find.text('Your turn • White'), findsOneWidget);

      await tester.tap(find.byTooltip('Restart match'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move history'));
      await tester.pumpAndSettle();
      expect(find.text('No moves yet.'), findsOneWidget);
    },
  );

  testWidgets('Solo Play resignation declares a computer win', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.solo(
          username: 'Tester',
          soloDifficulty: 'Easy',
          soloMoveSelector: (_) async => 'e5',
        ),
      ),
    );

    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();

    expect(find.text('Computer won!'), findsOneWidget);
    expect(find.text('Play again'), findsOneWidget);
  });

  testWidgets('completed Solo match records stable human attribution', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final experienceService = PlayerExperienceService();
    await experienceService.load();

    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.solo(
          username: 'Tester',
          soloDifficulty: 'Easy',
          experienceService: experienceService,
          currentProfileId: 'GH-AAAAAAAAAAAAAAAA',
          soloMoveSelector: (_) async => 'e5',
        ),
      ),
    );

    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();

    expect(experienceService.matches, hasLength(1));
    final match = experienceService.matches.single;
    expect(match.mode, 'solo');
    expect(match.winnerId, 'computer:chess');
    expect(
      match.participants.map((player) => player.id),
      contains('GH-AAAAAAAAAAAAAAAA'),
    );
    expect(
      match.participants.singleWhere((player) => player.isComputer).id,
      'computer:chess',
    );
  });

  testWidgets('match history refreshes after local history is cleared', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = PlayerExperienceService();
    await service.load();
    await service.recordMatch(
      MatchRecord(
        id: 'history-clear-test',
        game: 'Chess',
        mode: 'same_phone',
        participants: const [
          ExperienceParticipant(id: 'GH-AAAAAAAAAAAAAAAA', username: 'Alice'),
          ExperienceParticipant(id: 'GH-BBBBBBBBBBBBBBBB', username: 'Bob'),
        ],
        finishedAt: DateTime.utc(2025),
        result: 'Alice',
        winnerId: 'GH-AAAAAAAAAAAAAAAA',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MatchHistoryScreen(
          experienceService: service,
          playerId: 'GH-AAAAAAAAAAAAAAAA',
        ),
      ),
    );
    expect(find.text('Chess • Win'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear local history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear history'));
    await tester.pumpAndSettle();

    expect(find.text('No matches match these filters yet.'), findsOneWidget);
    expect(find.text('Chess • Win'), findsNothing);
  });

  testWidgets(
    'Checkers Solo Play replies legally and blocks moves while thinking',
    (tester) async {
      final response = Completer<Map<String, Object?>>();
      await tester.pumpWidget(
        MaterialApp(
          home: GameBoardScreen.solo(
            gameName: 'Checkers',
            username: 'Tester',
            soloDifficulty: 'Easy',
            soloCheckersMoveSelector: (_) => response.future,
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('checkers-square-40')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('checkers-legal-target-33')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('checkers-square-33')));
      await tester.pump();

      expect(find.text('Computer thinking…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('checkers-square-42')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('checkers-legal-target-35')),
        findsNothing,
      );

      response.complete({'from': 17, 'to': 24, 'captures': <int>[]});
      await tester.pumpAndSettle();
      expect(find.text('Your turn • Red'), findsOneWidget);
    },
  );

  testWidgets('Checkers Solo Play ignores a computer reply after restart', (
    tester,
  ) async {
    final response = Completer<Map<String, Object?>>();
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.solo(
          gameName: 'Checkers',
          username: 'Tester',
          soloDifficulty: 'Medium',
          soloCheckersMoveSelector: (_) => response.future,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('checkers-square-40')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('checkers-square-33')));
    await tester.pump();
    expect(find.text('Computer thinking…'), findsOneWidget);

    await tester.tap(find.byTooltip('Restart match'));
    await tester.pumpAndSettle();
    response.complete({'from': 17, 'to': 24, 'captures': <int>[]});
    await tester.pumpAndSettle();

    expect(find.text('Your turn • Red'), findsOneWidget);
    expect(find.textContaining('could not complete its move'), findsNothing);
  });

  testWidgets('Checkers Solo Play rejects an illegal computer move', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.solo(
          gameName: 'Checkers',
          username: 'Tester',
          soloDifficulty: 'Easy',
          soloCheckersMoveSelector:
              (_) async => {'from': 40, 'to': 33, 'captures': <int>[]},
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('checkers-square-40')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('checkers-square-33')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('computer selected an illegal move'),
      findsOneWidget,
    );
    expect(find.text('Retry computer'), findsOneWidget);
  });

  testWidgets('Checkers Solo Play supports resignation and another match', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.solo(
          gameName: 'Checkers',
          username: 'Tester',
          soloDifficulty: 'Medium',
        ),
      ),
    );

    await tester.tap(find.text('Resign'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resign').last);
    await tester.pumpAndSettle();
    expect(find.text('Computer won!'), findsOneWidget);

    await tester.tap(find.text('Play again'));
    await tester.pumpAndSettle();
    expect(find.text('Your turn • Red'), findsOneWidget);
  });

  testWidgets('same-phone chess board applies legal moves locally', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: GameBoardScreen.local(gameName: 'Chess')),
    );

    final e2 = find.byKey(const ValueKey('chess-square-e2'));
    await tester.ensureVisible(e2);
    await tester.pumpAndSettle();
    await tester.tap(e2);
    await tester.pump();
    expect(find.byKey(const ValueKey('chess-legal-target-e4')), findsOneWidget);
    final e4 = find.byKey(const ValueKey('chess-square-e4'));
    await tester.ensureVisible(e4);
    await tester.pumpAndSettle();
    await tester.tap(e4);
    await tester.pumpAndSettle();

    expect(find.text('Black • Local players to move'), findsOneWidget);
    await tester.tap(find.text('Move history'));
    await tester.pumpAndSettle();
    expect(find.text('Move history'), findsWidgets);
    expect(find.textContaining('e4'), findsOneWidget);
  });

  testWidgets('Chess board fits portrait, landscape, and desktop layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in [
      const Size(390, 844),
      const Size(844, 390),
      const Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        const MaterialApp(home: GameBoardScreen.local(gameName: 'Chess')),
      );
      await tester.pumpAndSettle();

      final board = tester.getSize(find.byKey(const ValueKey('chess-board')));
      expect(board.width, greaterThan(200));
      expect(board.height, greaterThan(200));
      expect(board.width, closeTo(board.height, 0.1));
      expect(
        find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> &&
              key.value.startsWith('chess-square-');
        }),
        findsNWidgets(64),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('same-phone Checkers applies a legal diagonal move', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: GameBoardScreen.local(gameName: 'Checkers')),
    );

    await tester.tap(find.byKey(const ValueKey('checkers-square-40')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('checkers-legal-target-33')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('checkers-square-33')));
    await tester.pumpAndSettle();

    expect(find.text('Black • Local players to move'), findsOneWidget);
  });

  testWidgets('Checkers highlights and continues mandatory capture chains', (
    tester,
  ) async {
    final engine = CheckersEngine()..board = List<int>.filled(64, 0);
    engine.board[42] = 1;
    engine.board[33] = -1;
    engine.board[17] = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.localMatch(
          gameName: 'Checkers',
          initialState: {'game': 'Checkers', 'engine': engine.toJson()},
          playerNames: const {'local': 'Local players'},
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('checkers-square-42')));
    await tester.pump();
    expect(find.byKey(const ValueKey('checkers-mandatory-42')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('checkers-capture-target-24')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('checkers-square-24')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('checkers-capture-fade-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('checkers-capture-target-10')),
      findsOneWidget,
    );
    expect(find.textContaining('Continue capture'), findsOneWidget);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('checkers-square-10')));
    await tester.pumpAndSettle();
    expect(find.text('Red wins'), findsOneWidget);
  });

  testWidgets('Checkers displays a crown after promotion', (tester) async {
    final engine = CheckersEngine()..board = List<int>.filled(64, 0);
    engine.board[10] = 1;
    engine.board[17] = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.localMatch(
          gameName: 'Checkers',
          initialState: {'game': 'Checkers', 'engine': engine.toJson()},
          playerNames: const {'local': 'Local players'},
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('checkers-square-10')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('checkers-legal-target-1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('checkers-square-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('checkers-king-crown-1')), findsOneWidget);
  });

  testWidgets('Checkers board fits portrait, landscape, and desktop layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in [
      const Size(390, 844),
      const Size(844, 390),
      const Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        const MaterialApp(home: GameBoardScreen.local(gameName: 'Checkers')),
      );
      await tester.pumpAndSettle();

      final board = tester.getSize(
        find.byKey(const ValueKey('checkers-board')),
      );
      expect(board.width, greaterThan(200));
      expect(board.height, greaterThan(200));
      expect(board.width, closeTo(board.height, 0.1));
      expect(
        find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> &&
              key.value.startsWith('checkers-square-');
        }),
        findsNWidgets(64),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('same-phone Ludo board rolls and renders human token choices', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: GameBoardScreen.local(gameName: 'Ludo')),
    );
    final roll = find.text('Roll dice');
    await tester.ensureVisible(roll);
    await tester.pumpAndSettle();
    await tester.tap(roll);
    await tester.pumpAndSettle();

    expect(find.byType(CustomPaint), findsWidgets);
    expect(
      find.text('Roll dice').evaluate().isNotEmpty ||
          find.textContaining('Move token').evaluate().isNotEmpty,
      isTrue,
    );
  });

  testWidgets(
    'Ludo dice works with assigned local player identities and can roll again',
    (tester) async {
      const owners = {
        0: 'GH-AAAAAAAAAAAAAAAA',
        1: 'LOCAL-BOB',
        2: 'LOCAL-CARA',
        3: 'LOCAL-DAN',
      };
      final engine = LudoEngine(playerCount: 4, sideOwners: owners);
      for (var side = 0; side < 4; side++) {
        engine.tokens[side][0] = 0;
      }

      await tester.pumpWidget(
        MaterialApp(
          home: GameBoardScreen.localMatch(
            gameName: 'Ludo',
            initialState: {
              'game': 'Ludo',
              'engine': engine.toJson(),
              'sideOwners': {
                for (final entry in owners.entries) '${entry.key}': entry.value,
              },
            },
            playerNames: const {
              'GH-AAAAAAAAAAAAAAAA': 'Alice',
              'LOCAL-BOB': 'Bob',
              'LOCAL-CARA': 'Cara',
              'LOCAL-DAN': 'Dan',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dice = find.byKey(const ValueKey('ludo-dice-button'));
      await tester.tap(dice);
      await tester.pumpAndSettle();
      expect(find.textContaining('rolled '), findsOneWidget);

      await tester.tap(find.text('Move token 1'));
      await tester.pumpAndSettle();
      expect(find.text('Roll dice'), findsOneWidget);

      await tester.tap(dice);
      await tester.pumpAndSettle();
      expect(find.textContaining('rolled '), findsOneWidget);
    },
  );

  testWidgets('Ludo board fits portrait and landscape layouts', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in [
      const Size(390, 844),
      const Size(844, 390),
      const Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        const MaterialApp(home: GameBoardScreen.local(gameName: 'Ludo')),
      );
      await tester.pump();

      final board = tester.getSize(find.byKey(const ValueKey('ludo-board')));
      expect(board.width, greaterThan(200));
      expect(board.height, greaterThan(200));
      expect(board.width, closeTo(board.height, 0.1));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Ludo tokens retain their side color in every game state', (
    tester,
  ) async {
    const sideColors = [
      Color(0xFFD84343),
      Color(0xFF37A86B),
      Color(0xFFF0C13E),
      Color(0xFF5280D8),
    ];

    Future<void> expectSideColors(LudoEngine engine) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 450,
              child: LudoBoard(
                engine: engine,
                legalMoves: engine.legalMoves(),
                animationVersions: const {},
                interactive: false,
                onMove: (_) {},
                onTokenAnimationEnd: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (var side = 0; side < engine.playerCount; side++) {
        final expectedHue = HSLColor.fromColor(sideColors[side]).hue;
        for (var token = 0; token < 4; token++) {
          final tokenFinder = find.byKey(
            ValueKey('ludo-token-position-$side-$token'),
          );
          final surface = tester.widget<DecoratedBox>(
            find
                .descendant(
                  of: tokenFinder,
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          final gradient =
              (surface.decoration as BoxDecoration).gradient! as LinearGradient;
          final tokenSurfaceColor = gradient.colors.first;
          final tokenSurface = HSLColor.fromColor(tokenSurfaceColor);

          expect(
            (tokenSurface.hue - expectedHue).abs(),
            lessThan(35),
            reason: 'Side $side token $token should retain its color.',
          );
          expect(
            tokenSurface.saturation,
            greaterThan(0.25),
            reason: 'Side $side token $token should not look grey or white.',
          );
        }
      }
    }

    final engine = LudoEngine(playerCount: 4);
    await expectSideColors(engine);

    for (var side = 0; side < 4; side++) {
      engine
        ..turn = side
        ..dice = 6;
      await expectSideColors(engine);
    }

    engine
      ..dice = null
      ..tokens[0][0] = 4;
    await expectSideColors(engine);

    engine
      ..tokens = List.generate(4, (_) => List<int>.filled(4, 57))
      ..finished = true
      ..winner = 0;
    await expectSideColors(engine);
  });

  testWidgets('tapping a highlighted Ludo token moves it with animation', (
    tester,
  ) async {
    final engine = LudoEngine(
      playerCount: 4,
      sideOwners: {for (var side = 0; side < 4; side++) side: 'local'},
    )..dice = 6;
    final ownerSnapshot = {
      for (var side = 0; side < 4; side++) '$side': 'local',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: GameBoardScreen.localMatch(
          gameName: 'Ludo',
          initialState: {
            'game': 'Ludo',
            'engine': engine.toJson(),
            'sideOwners': ownerSnapshot,
          },
          playerNames: const {'local': 'Local players'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final token = find.byKey(const ValueKey('ludo-token-position-0-0'));
    final start = tester.getTopLeft(token);
    await tester.tap(token);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(token), isNot(start));
    expect(find.text('Roll dice'), findsOneWidget);
  });

  testWidgets('tournament can register participants and start a bracket', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: TournamentsScreen(username: 'Host')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create tournament'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Komic Cup');
    await tester.tap(find.text('Nearby tournament'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local pass-and-play').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Komic Cup'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Guest');
    await tester.tap(find.text('Join').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start tournament'));
    await tester.pumpAndSettle();

    expect(find.text('ROUND 1'), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_circle_outline));
    await tester.pumpAndSettle();

    Future<void> playMove(String from, String to) async {
      final source = find.byKey(ValueKey('chess-square-$from'));
      await tester.ensureVisible(source);
      await tester.pumpAndSettle();
      await tester.tap(source);
      final target = find.byKey(ValueKey('chess-square-$to'));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await playMove('f2', 'f3');
    await playMove('e7', 'e5');
    await playMove('g2', 'g4');
    await playMove('d8', 'h4');
    final recordResult = find.text('Record Guest');
    await tester.ensureVisible(recordResult);
    expect(recordResult, findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(recordResult);
    await tester.pumpAndSettle();

    expect(find.text('Champion'), findsOneWidget);
    expect(find.text('Guest'), findsNWidgets(2));
  });
}

class _FakeLanGameService extends LanGameService {
  _FakeLanGameService({this.hostMode = false});

  final bool hostMode;

  @override
  bool get isHost => hostMode;

  @override
  bool get canStart => false;

  @override
  int get hostPort => 41234;

  @override
  int get maxPlayers => 2;

  @override
  String? get hostPlayerId => 'host-id';

  @override
  String? get roomId => hostMode ? 'fake-room' : null;

  @override
  List<String> get hostAddresses => const ['192.168.1.42'];

  @override
  List<LanRoomPlayer> get players =>
      hostMode
          ? const [
            LanRoomPlayer(
              id: 'host-id',
              username: 'Host',
              isHost: true,
              ready: false,
              connected: true,
            ),
          ]
          : const [];

  @override
  List<LanJoinRequest> get pendingRequests => const [];

  @override
  Stream<List<LanPeer>> get peers => const Stream.empty();

  @override
  Stream<Map<String, dynamic>> get messages => const Stream.empty();

  @override
  Future<String> startHost({
    required String username,
    required String game,
    int maxPlayers = 4,
    String? profileId,
    bool discoverable = true,
  }) async => 'ABC234';

  @override
  Future<void> startDiscovery({
    required String username,
    String? profileId,
  }) async {}

  @override
  Future<void> dispose() async {}
}
