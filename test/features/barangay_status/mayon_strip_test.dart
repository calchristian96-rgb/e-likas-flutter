import 'package:elikas_mobile/core/connectivity/connectivity_service.dart';
import 'package:elikas_mobile/features/barangay_status/data/volcano_status_repository.dart';
import 'package:elikas_mobile/features/barangay_status/domain/barangay_status.dart';
import 'package:elikas_mobile/features/barangay_status/presentation/barangay_status_providers.dart';
import 'package:elikas_mobile/features/barangay_status/presentation/bulletin_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_staff_auth.dart';

BarangayStatus _b(int id, String status) =>
    BarangayStatus(id: id, name: 'B$id', status: status, label: status);

const _calm = BarangayStatusBoard(eventName: null, barangays: []);

final _ordered = BarangayStatusBoard(
  eventName: 'Typhoon Pepito',
  eventStatus: 'active',
  barangays: [_b(1, 'forced_evacuation'), _b(2, 'watch')],
);

VolcanoStatus _mayon(int level, String meaning) =>
    VolcanoStatus(alertLevel: level, meaning: meaning);

Future<void> _pumpStrip(
  WidgetTester tester, {
  required BarangayStatusBoard board,
  VolcanoStatus? volcano,
}) async {
  await tester.pumpWidget(
    testApp(
      const Scaffold(body: BulletinStrip()),
      overrides: [
        barangayStatusBoardProvider.overrideWith((ref) async => board),
        volcanoStatusProvider.overrideWith((ref) async => volcano),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

class _Online implements ConnectivityService {
  _Online(this.online);

  bool online;

  @override
  Future<bool> get hasConnection async => online;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the live strip and Mayon', () {
    testWidgets('Alert Level 1+ with no evacuation order: the strip shows', (
      tester,
    ) async {
      await _pumpStrip(
        tester,
        board: _calm,
        volcano: _mayon(2, 'Increasing unrest'),
      );
      expect(find.text('MAYON ALERT LEVEL 2'), findsOneWidget);
      expect(find.text('Increasing unrest'), findsOneWidget);
      expect(find.textContaining('EVACUATION ORDERED'), findsNothing);
    });

    testWidgets('level 0 and no order: no strip at all', (tester) async {
      await _pumpStrip(tester, board: _calm, volcano: _mayon(0, 'Normal'));
      expect(find.textContaining('MAYON'), findsNothing);
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('no status ever set and no order: no strip', (tester) async {
      await _pumpStrip(tester, board: _calm);
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('level 0 with an order: the order, no Mayon chip', (
      tester,
    ) async {
      await _pumpStrip(tester, board: _ordered, volcano: _mayon(0, 'Normal'));
      expect(find.text('EVACUATION ORDERED · Typhoon Pepito'), findsOneWidget);
      expect(find.textContaining('MAYON'), findsNothing);
    });

    testWidgets('an order and Alert Level 3: both', (tester) async {
      await _pumpStrip(
        tester,
        board: _ordered,
        volcano: _mayon(3, 'Increased tendency towards a hazardous eruption'),
      );
      expect(find.text('EVACUATION ORDERED · Typhoon Pepito'), findsOneWidget);
      expect(find.text('MAYON ALERT LEVEL 3'), findsOneWidget);
    });
  });

  group('volcano-status, saved for offline', () {
    const body = {
      'success': true,
      'data': {
        'volcano': 'Mayon',
        'status': {
          'alert_level': 1,
          'meaning': 'Low-level unrest',
          'bulletin_url': null,
          'set_at': '2026-11-25T14:40:22+00:00',
        },
      },
    };

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'reads the level and keeps it for when the phone is offline',
      () async {
        final api = FakeApiClient({VolcanoStatusRepository.path: body});
        final net = _Online(true);
        final repo = VolcanoStatusRepository(api, net);
        final live = await repo.get();
        expect(live!.alertLevel, 1);
        expect(live.meaning, 'Low-level unrest');
        expect(live.savedAt, isNull);

        net.online = false;
        final saved = await repo.get();
        expect(saved!.alertLevel, 1);
        expect(saved.savedAt, isNotNull);
      },
    );

    test('a server error falls back to the saved copy', () async {
      final api = FakeApiClient({VolcanoStatusRepository.path: body});
      final repo = VolcanoStatusRepository(api, _Online(true));
      await repo.get();
      api.offline = true;
      expect((await repo.get())!.alertLevel, 1);
    });

    test('no status set yet: null, and nothing saved', () async {
      final api = FakeApiClient({
        VolcanoStatusRepository.path: {
          'data': {'volcano': 'Mayon', 'status': null},
        },
      });
      final net = _Online(true);
      final repo = VolcanoStatusRepository(api, net);
      expect(await repo.get(), isNull);
      net.online = false;
      expect(await repo.get(), isNull);
    });
  });
}
