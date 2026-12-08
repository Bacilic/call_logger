// Η ίδια διεύθυνση σε δύο μηχανήματα — χάρτης και Κατάλογος μαζί.
//
// Ολόκληρο αρχείο:
//   flutter test test/features/directory/models/network_address_index_test.dart

import 'package:call_logger/core/models/floor_plan_object.dart';
import 'package:call_logger/core/models/floor_plan_object_kind.dart';
import 'package:call_logger/core/models/remote_tool.dart';
import 'package:call_logger/core/models/remote_tool_role.dart';
import 'package:call_logger/features/calls/models/equipment_model.dart';
import 'package:call_logger/features/directory/models/network_address_index.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_reporter.dart';

const _vncToolId = 1;
const _anyDeskToolId = 2;

final _tools = [
  const RemoteTool(
    id: _vncToolId,
    name: 'UltraVNC',
    role: ToolRole.vnc,
    executablePath: 'vnc.exe',
    sortOrder: 0,
    isActive: true,
  ),
  const RemoteTool(
    id: _anyDeskToolId,
    name: 'AnyDesk',
    role: ToolRole.anydesk,
    executablePath: 'anydesk.exe',
    sortOrder: 1,
    isActive: true,
  ),
];

const _printerKind = FloorPlanObjectKind(
  id: 5,
  name: 'Εκτυπωτής',
  symbol: FloorPlanSymbol.printer,
);

FloorPlanObject _device(
  int id, {
  String? name,
  required String ip,
  int floorId = 1,
}) => FloorPlanObject(
  id: id,
  floorId: floorId,
  kindId: _printerKind.id,
  center: Offset.zero,
  name: name,
  ip: ip,
);

EquipmentModel _pc(int id, String code, {String? vnc, String? anyDesk}) =>
    EquipmentModel(
      id: id,
      code: code,
      remoteParams: {'$_vncToolId': ?vnc, '$_anyDeskToolId': ?anyDesk},
    );

NetworkAddressIndex _index({
  List<FloorPlanObject> devices = const [],
  List<EquipmentModel> equipment = const [],
}) => NetworkAddressIndex.build(
  mapDevices: devices,
  kinds: {_printerKind.id: _printerKind},
  equipment: equipment,
  tools: _tools,
);

void main() {
  group('Η ίδια διεύθυνση σε δύο μηχανήματα', () {
    test('συσκευή του χάρτη με IP υπολογιστή του Καταλόγου → το λέει', () {
      final index = _index(
        devices: [_device(10, name: 'Εκτυπωτής Γραμματείας', ip: '10.0.0.5')],
        equipment: [_pc(100, '3703', vnc: '10.0.0.5')],
      );

      expect(
        index
            .clashFor(
              '10.0.0.5',
              selfKind: NetworkAddressOwnerKind.mapDevice,
              selfId: 10,
            )
            ?.label,
        '3703',
        reason: greekExpectMsg('Ο χάρτης βλέπει τον υπολογιστή του Καταλόγου'),
      );
      expect(
        index
            .clashFor(
              '10.0.0.5',
              selfKind: NetworkAddressOwnerKind.catalogEquipment,
              selfId: 100,
            )
            ?.label,
        'Εκτυπωτής Γραμματείας',
        reason: greekExpectMsg('Ο Κατάλογος βλέπει τη συσκευή του χάρτη'),
      );
    });

    test('δύο συσκευές σε διαφορετικούς ορόφους με την ίδια IP → το λέει', () {
      final index = _index(
        devices: [
          _device(10, ip: '10.0.0.7', floorId: 1),
          _device(11, name: 'Switch ΤΕΠ', ip: '10.0.0.7', floorId: 2),
        ],
      );

      expect(
        index
            .clashFor(
              '10.0.0.7',
              selfKind: NetworkAddressOwnerKind.mapDevice,
              selfId: 10,
            )
            ?.label,
        'Switch ΤΕΠ',
        reason: greekExpectMsg('Ο έλεγχος πιάνει όλους τους ορόφους'),
      );
      expect(
        index
            .clashFor(
              '10.0.0.7',
              selfKind: NetworkAddressOwnerKind.mapDevice,
              selfId: 11,
            )
            ?.label,
        'Εκτυπωτής',
        reason: greekExpectMsg('Συσκευή χωρίς όνομα φαίνεται με το είδος της'),
      );
    });

    test('η δική του αποθηκευμένη τιμή δεν κατηγορεί το μηχάνημα', () {
      final index = _index(
        devices: [_device(10, ip: '10.0.0.5')],
        equipment: [_pc(100, '3703', vnc: '10.0.0.9')],
      );

      expect(
        index.clashFor(
          '10.0.0.5',
          selfKind: NetworkAddressOwnerKind.mapDevice,
          selfId: 10,
        ),
        isNull,
        reason: greekExpectMsg('Συσκευή του χάρτη απέναντι στον εαυτό της'),
      );
      expect(
        index.clashFor(
          '10.0.0.9',
          selfKind: NetworkAddressOwnerKind.catalogEquipment,
          selfId: 100,
        ),
        isNull,
        reason: greekExpectMsg(
          'Μηχάνημα του Καταλόγου απέναντι στον εαυτό του',
        ),
      );
    });

    test('κεφαλαία και κενά δεν κάνουν διαφορετική τη διεύθυνση', () {
      final index = _index(equipment: [_pc(100, '3703', vnc: 'PC3703')]);

      expect(
        index
            .clashFor(' pc3703 ', selfKind: NetworkAddressOwnerKind.mapDevice)
            ?.label,
        '3703',
        reason: greekExpectMsg(
          '«PC3703» και « pc3703 » είναι η ίδια διεύθυνση',
        ),
      );
    });

    test('ο κωδικός AnyDesk δεν είναι διεύθυνση δικτύου', () {
      final index = _index(equipment: [_pc(100, '3703', anyDesk: '123456789')]);

      expect(
        index.clashFor(
          '123456789',
          selfKind: NetworkAddressOwnerKind.mapDevice,
        ),
        isNull,
        reason: greekExpectMsg(
          'Η IP της συσκευής δεν συγκρίνεται με κωδικό AnyDesk',
        ),
      );
    });
  });
}
