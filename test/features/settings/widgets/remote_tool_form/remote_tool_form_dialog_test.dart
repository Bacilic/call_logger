import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/remote_tools_repository.dart';
import 'package:call_logger/core/models/remote_tool.dart';
import 'package:call_logger/core/models/remote_tool_role.dart';
import 'package:call_logger/features/calls/provider/remote_paths_provider.dart';
import 'package:call_logger/features/settings/widgets/remote_tool_form/remote_tool_form_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Κατάλογος εργαλείων στη μνήμη: όσα χρειάζεται η αποθήκευση με επαναφορά.
class _MemoryToolsRepository extends RemoteToolsRepository {
  _MemoryToolsRepository(this.tools) : super(DatabaseHelper.instance);

  final List<RemoteTool> tools;

  @override
  Future<List<RemoteTool>> getAllNonDeletedTools() async =>
      tools.where((t) => t.deletedAt == null).toList();

  @override
  Future<RemoteTool?> findFirstSoftDeletedByNameInsensitive(
    String name, {
    int? excludeToolId,
  }) async {
    final key = RemoteTool.nameKey(name);
    for (final t in tools) {
      if (t.deletedAt == null || t.id == excludeToolId) continue;
      if (RemoteTool.nameKey(t.name) == key) return t;
    }
    return null;
  }

  @override
  Future<void> restoreToolClearDeleted(RemoteTool tool) async {
    final i = tools.indexWhere((t) => t.id == tool.id);
    tools[i] = tool.copyWith(clearDeletedAt: true);
  }

  @override
  Future<void> deleteTool(int id) async {
    final i = tools.indexWhere((t) => t.id == id);
    tools[i] = tools[i].copyWith(deletedAt: DateTime(2026, 12, 2));
  }

  @override
  Future<void> reorderToolToPosition({
    required int toolId,
    required int positionOneBased,
  }) async {}
}

RemoteTool _tool(int id, String name, {bool deleted = false}) => RemoteTool(
  id: id,
  name: name,
  role: ToolRole.anydesk,
  executablePath: r'C:\tools\anydesk.exe',
  sortOrder: id,
  isActive: true,
  deletedAt: deleted ? DateTime(2026, 11, 1) : null,
);

Future<_MemoryToolsRepository> _openDialog(
  WidgetTester tester, {
  required List<RemoteTool> tools,
  RemoteTool? editing,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final repo = _MemoryToolsRepository(tools);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        remoteToolsRepositoryProvider.overrideWithValue(repo),
        remoteToolsAllCatalogProvider.overrideWith((ref) async => repo.tools),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  showRemoteToolFormDialog(context, ref, tool: editing),
              child: const Text('Άνοιγμα'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Άνοιγμα'));
  await tester.pumpAndSettle();
  return repo;
}

/// [saveLabel]: «Δημιουργία» στο νέο εργαλείο, «Αποθήκευση» στην επεξεργασία.
Future<void> _saveAndChooseRestore(
  WidgetTester tester, {
  required String saveLabel,
}) async {
  await tester.tap(find.text(saveLabel));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Επαναφορά διεγραμμένου'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'νέο εργαλείο με όνομα διαγραμμένου → «Επαναφορά»: το παράθυρο κλείνει και λέει τι επανήλθε',
    (tester) async {
      final repo = await _openDialog(
        tester,
        tools: [_tool(1, 'VNC'), _tool(2, 'AnyDesk', deleted: true)],
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Όνομα εργαλείου *'),
        'AnyDesk',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Κοινή διαδρομή εκτελέσιμου *'),
        r'C:\tools\anydesk.exe',
      );
      await tester.pump();
      await _saveAndChooseRestore(tester, saveLabel: 'Δημιουργία');

      expect(repo.tools.firstWhere((t) => t.id == 2).deletedAt, isNull);
      expect(find.byType(RemoteToolFormDialog), findsNothing);
      expect(
        find.text('Επαναφέρθηκε το εργαλείο «AnyDesk»', findRichText: true),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'επεξεργασία που παίρνει όνομα διαγραμμένου → «Επαναφορά»: το μήνυμα λέει και ποιο εργαλείο διαγράφηκε',
    (tester) async {
      final editing = _tool(3, 'AnyDesk 2');
      final repo = await _openDialog(
        tester,
        tools: [_tool(1, 'VNC'), _tool(2, 'AnyDesk', deleted: true), editing],
        editing: editing,
      );
      // Η γραμματοσειρά των τεστ είναι φαρδύτερη από την πραγματική: μια
      // γραμμή των τοπικών ρυθμίσεων ξεχειλίζει κατά λίγα pixel. Δεν αφορά
      // τη συμπεριφορά που ελέγχεται εδώ.
      final layoutError = tester.takeException();
      if (layoutError != null) {
        expect('$layoutError', contains('overflowed'));
      }

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Όνομα εργαλείου'),
        'AnyDesk',
      );
      await tester.pump();
      await _saveAndChooseRestore(tester, saveLabel: 'Αποθήκευση');

      expect(repo.tools.firstWhere((t) => t.id == 2).deletedAt, isNull);
      expect(repo.tools.firstWhere((t) => t.id == 3).deletedAt, isNotNull);
      expect(find.byType(RemoteToolFormDialog), findsNothing);
      expect(
        find.text(
          'Επαναφέρθηκε το εργαλείο «AnyDesk»· '
          'το «AnyDesk 2» σημειώθηκε ως διαγραμμένο.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    },
  );
}
