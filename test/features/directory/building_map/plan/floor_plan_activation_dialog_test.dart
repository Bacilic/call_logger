import 'package:call_logger/core/models/floor_plan_element.dart';
import 'package:call_logger/features/directory/building_map/plan/widgets/floor_plan_activation_dialog.dart';
import 'package:call_logger/features/directory/models/department_model.dart';
import 'package:flutter_test/flutter_test.dart';

FloorPlanElement _room(int departmentId) => FloorPlanElement(
  id: 0,
  floorId: 1,
  kind: FloorPlanElementKind.room,
  points: const [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10)],
  departmentId: departmentId,
);

void main() {
  test(
    'κρυμμένο τμήμα χωρίς χώρο δεν μετρά ως απώλεια — αναφέρεται χωριστά',
    () {
      final gaps = floorPlanActivationGaps(
        floorId: 1,
        departments: [
          DepartmentModel(id: 10, name: 'Ακτινολογικό', floorId: 1),
          DepartmentModel(
            id: 11,
            name: 'Αποθήκη',
            floorId: 1,
            isHiddenOnMap: true,
          ),
          DepartmentModel(id: 12, name: 'Καρδιολογικό', floorId: 1),
          DepartmentModel(id: 13, name: 'Ορθοπαιδική', floorId: 3),
        ],
        elements: [_room(12)],
      );

      expect(gaps.missing.map((d) => d.name), ['Ακτινολογικό']);
      expect(gaps.hidden.map((d) => d.name), ['Αποθήκη']);
    },
  );

  test('κρυμμένο τμήμα που έχει ήδη χώρο δεν αναφέρεται πουθενά', () {
    final gaps = floorPlanActivationGaps(
      floorId: 1,
      departments: [
        DepartmentModel(
          id: 11,
          name: 'Αποθήκη',
          floorId: 1,
          isHiddenOnMap: true,
        ),
      ],
      elements: [_room(11)],
    );

    expect(gaps.missing, isEmpty);
    expect(gaps.hidden, isEmpty);
  });
}
