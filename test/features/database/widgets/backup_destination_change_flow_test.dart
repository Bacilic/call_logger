import 'dart:async';

import 'package:call_logger/core/widgets/transient_database_notice.dart';
import 'package:call_logger/features/database/providers/database_backup_settings_provider.dart';
import 'package:call_logger/features/database/services/database_backup_service.dart';
import 'package:call_logger/features/database/widgets/backup_destination_change_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Κρατά ό,τι ζητήθηκε να καταγραφεί, χωρίς να αγγίζει τη βάση.
class _RecordingBackupSettingsNotifier extends DatabaseBackupSettingsNotifier {
  _RecordingBackupSettingsNotifier(this.recorded);

  final List<DatabaseBackupResult> recorded;

  @override
  Future<void> recordBackupResult(DatabaseBackupResult result) async {
    recorded.add(result);
  }
}

void main() {
  testWidgets(
    'φεύγοντας από την οθόνη όσο γράφεται το αντίγραφο, το αντίγραφο '
    'σημειώνεται ως ληφθέν και το μήνυμα φτάνει εκεί που βρίσκεται ο χρήστης',
    (tester) async {
      final recorded = <DatabaseBackupResult>[];
      final backupInProgress = Completer<DatabaseBackupResult>();
      final onSettings = ValueNotifier<bool>(true);
      addTearDown(onSettings.dispose);
      late BuildContext settingsContext;
      late WidgetRef settingsRef;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseBackupSettingsProvider.overrideWith(
              () => _RecordingBackupSettingsNotifier(recorded),
            ),
          ],
          child: MaterialApp(
            scaffoldMessengerKey: appScaffoldMessengerKey,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: onSettings,
                builder: (_, showSettings, _) => showSettings
                    ? Consumer(
                        builder: (context, ref, _) {
                          settingsContext = context;
                          settingsRef = ref;
                          return const Text('Ρυθμίσεις');
                        },
                      )
                    : const Text('Κλήσεις'),
              ),
            ),
          ),
        ),
      );

      final flow = runBackupAndReport(
        context: settingsContext,
        ref: settingsRef,
        createFolder: false,
        runBackup: (_) => backupInProgress.future,
      );

      // Ο χρήστης πάει σε άλλη οθόνη πριν τελειώσει το αντίγραφο.
      onSettings.value = false;
      await tester.pump();
      expect(find.text('Κλήσεις'), findsOneWidget);

      backupInProgress.complete(
        const DatabaseBackupResult(success: true, outputPath: r'X:\copy.db'),
      );
      await flow;
      await tester.pump();

      expect(recorded, hasLength(1));
      expect(
        find.text(r'Το αντίγραφο ολοκληρώθηκε: X:\copy.db'),
        findsOneWidget,
      );
    },
  );
}
