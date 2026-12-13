// Unit tests: το χρονικό πλαίσιο της Αναφοράς Lansweeper.
//
//   flutter test test/features/history/lansweeper_report_scope_test.dart

import 'package:call_logger/features/history/models/dashboard_filter_model.dart';
import 'package:call_logger/core/models/owner_filter.dart';
import 'package:call_logger/features/calls/models/call_model.dart';
import 'package:call_logger/features/history/models/lansweeper_report_scope.dart';
import 'package:call_logger/features/history/providers/lansweeper_report_scope_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Τετάρτη 05/08/2026, μεσημέρι — η ώρα που περνούν οι κλήσεις στο Lansweeper.
  final now = DateTime(2026, 8, 5, 13, 20);

  group('resolveFilter', () {
    test('«Σήμερα» δίνει τη σημερινή ημέρα και στα δύο άκρα', () {
      final filter = LansweeperReportScope.today.resolveFilter(now);

      expect(filter.dateFrom, DateTime(2026, 8, 5));
      expect(filter.dateTo, DateTime(2026, 8, 5));
    });

    test('η ώρα της ημέρας δεν επηρεάζει το διάστημα', () {
      final earlyMorning = LansweeperReportScope.today.resolveFilter(
        DateTime(2026, 8, 5, 7, 5),
      );
      final lateNight = LansweeperReportScope.today.resolveFilter(
        DateTime(2026, 8, 5, 23, 59),
      );

      expect(earlyMorning.dateFrom, lateNight.dateFrom);
      expect(earlyMorning.dateTo, lateNight.dateTo);
    });

    test('«Χθες» δίνει την προηγούμενη ημέρα', () {
      final filter = const LansweeperReportScope.range(
        LansweeperReportRange.yesterday,
      ).resolveFilter(now);

      expect(filter.dateFrom, DateTime(2026, 8, 4));
      expect(filter.dateTo, DateTime(2026, 8, 4));
    });

    test('«Χθες» περνά σωστά την αλλαγή μήνα', () {
      final filter = const LansweeperReportScope.range(
        LansweeperReportRange.yesterday,
      ).resolveFilter(DateTime(2026, 8, 1, 13));

      expect(filter.dateFrom, DateTime(2026, 7, 31));
      expect(filter.dateTo, DateTime(2026, 7, 31));
    });

    // Η Κυριακή 29/03/2026 έχει 23 ώρες: η Δευτέρα μείον 24 ώρες έπεφτε στο
    // Σάββατο, και το «7 ημέρες» έπιανε οκτώ.
    test('«Χθες» και «7 ημέρες» μετά την αλλαγή ώρας του Μαρτίου', () {
      final monday = DateTime(2026, 3, 30, 10);
      final yesterday = const LansweeperReportScope.range(
        LansweeperReportRange.yesterday,
      ).resolveFilter(monday);
      expect(yesterday.dateFrom, DateTime(2026, 3, 29));

      final week = const LansweeperReportScope.range(
        LansweeperReportRange.last7Days,
      ).resolveFilter(monday);
      expect(week.dateFrom, DateTime(2026, 3, 24));
    });

    test('«7 ημέρες» μετράει τη σημερινή μέσα στις επτά', () {
      final filter = const LansweeperReportScope.range(
        LansweeperReportRange.last7Days,
      ).resolveFilter(now);

      expect(filter.dateFrom, DateTime(2026, 7, 30));
      expect(filter.dateTo, DateTime(2026, 8, 5));
    });

    test('«Όλο το ιστορικό» δεν βάζει όριο ημερομηνίας', () {
      final filter = const LansweeperReportScope.range(
        LansweeperReportRange.allTime,
      ).resolveFilter(now);

      expect(filter.dateFrom, isNull);
      expect(filter.dateTo, isNull);
    });

    test('τα φίλτρα των Στατιστικών περνούν αυτούσια', () {
      final dashboard = DashboardFilterModel(
        dateFrom: DateTime(2026, 6, 5),
        dateTo: DateTime(2026, 7, 28),
        department: 'Γραμματεία ΤΕΠ',
      );

      final filter = LansweeperReportScope.dashboard(dashboard)
          .resolveFilter(now);

      expect(filter.dateFrom, DateTime(2026, 6, 5));
      expect(filter.dateTo, DateTime(2026, 7, 28));
      expect(filter.department, 'Γραμματεία ΤΕΠ');
    });
  });

  group('label', () {
    test('κάθε προκαθορισμένο διάστημα έχει το δικό του όνομα', () {
      expect(LansweeperReportScope.today.label, 'Σήμερα');
      expect(
        const LansweeperReportScope.range(LansweeperReportRange.yesterday)
            .label,
        'Χθες',
      );
      expect(
        const LansweeperReportScope.range(LansweeperReportRange.last7Days)
            .label,
        '7 ημέρες',
      );
      expect(
        const LansweeperReportScope.range(LansweeperReportRange.allTime).label,
        'Όλο το ιστορικό',
      );
    });

    test('τα φίλτρα των Στατιστικών δεν έχουν δικό τους όνομα', () {
      final scope = LansweeperReportScope.dashboard(
        const DashboardFilterModel(),
      );

      expect(scope.label, isNull);
    });

    test('κάθε προσφερόμενο διάστημα έχει όνομα να δείξει στο chip', () {
      for (final range in LansweeperReportScope.presets) {
        expect(
          LansweeperReportScope.range(range).label,
          isNotNull,
          reason: 'το $range θα εμφανιζόταν ως κενό chip',
        );
      }
    });
  });

  group('αποθήκευση διαστήματος', () {
    test('ό,τι αποθηκεύεται διαβάζεται πίσω ίδιο', () {
      for (final range in LansweeperReportScope.presets) {
        final raw = LansweeperReportRangeSetting.encode(range);

        expect(LansweeperReportRangeSetting.decode(raw), range);
      }
    });

    test('κενή ή άγνωστη τιμή δεν επιβάλλει διάστημα', () {
      expect(LansweeperReportRangeSetting.decode(null), isNull);
      expect(LansweeperReportRangeSetting.decode(''), isNull);
      expect(LansweeperReportRangeSetting.decode('   '), isNull);
      expect(LansweeperReportRangeSetting.decode('περσινό'), isNull);
    });

    test('τα φίλτρα των Στατιστικών δεν επιβιώνουν ως επιλογή', () {
      // Είναι το πλαίσιο μιας συγκεκριμένης εισόδου· αν επέστρεφαν στο επόμενο
      // άνοιγμα, η αναφορά θα έδειχνε φίλτρα άλλης οθόνης χωρίς να το λέει.
      expect(
        LansweeperReportRangeSetting.decode(
          LansweeperReportRange.dashboardFilters.name,
        ),
        isNull,
      );
    });
  });

  group('συμβουλή άδειας λίστας', () {
    LansweeperEmptyListAdvice advice(
      LansweeperReportRange range, {
      required bool everyone,
      bool othersHaveQueued = false,
    }) => lansweeperEmptyListAdvice(
      range: range,
      everyone: everyone,
      othersHaveQueued: othersHaveQueued,
    );

    test('άλλοι χρήστες έχουν ακαταχώρητες: φταίει ο χρήστης, όχι το '
        'διάστημα', () {
      expect(
        advice(
          LansweeperReportRange.allTime,
          everyone: false,
          othersHaveQueued: true,
        ),
        LansweeperEmptyListAdvice.otherUsers,
      );
      expect(
        advice(
          LansweeperReportRange.today,
          everyone: false,
          othersHaveQueued: true,
        ),
        LansweeperEmptyListAdvice.otherUsers,
      );
    });

    test('κανείς άλλος δεν έχει: προτείνεται μεγαλύτερο διάστημα, αν δεν '
        'είναι ήδη επιλεγμένο', () {
      expect(
        advice(LansweeperReportRange.today, everyone: false),
        LansweeperEmptyListAdvice.allTime,
      );
      expect(
        advice(LansweeperReportRange.today, everyone: true),
        LansweeperEmptyListAdvice.allTime,
      );
      expect(
        advice(LansweeperReportRange.allTime, everyone: true),
        LansweeperEmptyListAdvice.nothing,
      );
      expect(
        advice(LansweeperReportRange.allTime, everyone: false),
        LansweeperEmptyListAdvice.nothing,
      );
    });
  });

  test('«άλλοι έχουν ακαταχώρητες»: μετρά μόνο τις ακαταχώρητες των άλλων', () {
    final mine = CallModel(lansweeperState: 'unsent', createdByOperatorId: 1);
    final othersSent = CallModel(
      lansweeperState: 'sent',
      createdByOperatorId: 2,
    );
    final othersFailed = CallModel(
      lansweeperState: 'failed',
      createdByOperatorId: 2,
    );
    const me = OwnerFilter.byOperator(1);

    expect(othersHaveQueuedCalls([mine, othersSent], me), isFalse);
    expect(othersHaveQueuedCalls([mine, othersFailed], me), isTrue);
    expect(
      othersHaveQueuedCalls([othersFailed], OwnerFilter.everyone),
      isFalse,
    );
  });
}
