// Τα εργαλεία σύνδεσης αφήνουν ελάχιστο ίχνος στο Ιστορικό: όνομα, ποιος και
// πότε, για προσθήκη, επεξεργασία, διαγραφή και επαναφορά. Η αλλαγή σειράς
// δεν γράφεται (απόφαση 10/12/2026).
//
//   flutter test test/core/database/remote_tools_repository_audit_test.dart

import 'dart:io';

import 'package:call_logger/core/database/audit_service.dart';
import 'package:call_logger/core/database/database_helper.dart';
import 'package:call_logger/core/database/remote_tools_repository.dart';
import 'package:call_logger/core/models/remote_tool.dart';
import 'package:call_logger/core/models/remote_tool_role.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../test_setup.dart';

void main() {
  late Database db;
  late RemoteToolsRepository repo;

  setUpAll(() async {
    initSqfliteFfiForTests();
    final dir = await Directory.systemTemp.createTemp('rt_audit_test_');
    await DatabaseHelper.bindTestDatabaseFile('${dir.path}/rt_audit.db');
    db = await DatabaseHelper.instance.database;
  });

  setUp(() async {
    await seedIsolatedTestDatabase();
    await db.delete('remote_tools');
    await db.delete('audit_log');
    repo = RemoteToolsRepository(DatabaseHelper.instance);
  });

  tearDownAll(() async {
    await releaseCallLoggerTestDatabase();
  });

  Future<List<String>> actions() async => [
    for (final r in await db.query(
      'audit_log',
      where: 'entity_type = ?',
      whereArgs: [AuditEntityTypes.remoteTool],
      orderBy: 'id',
    ))
      '${r['action']} · ${r['entity_name']}',
  ];

  RemoteTool tool(String name, {int id = 0, int sortOrder = 1}) => RemoteTool(
    id: id,
    name: name,
    role: ToolRole.generic,
    executablePath: r'C:\tools\x.exe',
    sortOrder: sortOrder,
    isActive: true,
  );

  test('προσθήκη, επεξεργασία, διαγραφή και επαναφορά γράφουν από μία γραμμή '
      'με το όνομα', () async {
    final id = await repo.insertTool(tool('AnyDesk'));
    await repo.updateTool(tool('AnyDesk 2', id: id));
    await repo.deleteTool(id);
    await repo.restoreToolClearDeleted(tool('AnyDesk 2', id: id));

    expect(await actions(), [
      '${AuditActions.createRemoteTool} · AnyDesk',
      '${AuditActions.modifyRemoteTool} · AnyDesk 2',
      '${AuditActions.deleteRemoteTool} · AnyDesk 2',
      '${AuditActions.restoreRemoteTool} · AnyDesk 2',
    ]);
  });

  test('η αλλαγή σειράς δεν γράφεται', () async {
    final a = await repo.insertTool(tool('A', sortOrder: 1));
    final b = await repo.insertTool(tool('B', sortOrder: 2));
    await db.delete('audit_log');
    await repo.swapSortOrderBetweenTools(toolIdA: a, toolIdB: b);
    expect(await actions(), isEmpty);
  });
}
