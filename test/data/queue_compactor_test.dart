import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/features/contacts/data/sync/queue_compactor.dart';

void main() {
  const compactor = QueueCompactor();
  const oldPayload = '{"firstName":"Old"}';
  const newPayload = '{"firstName":"New"}';

  test('create+update becomes one create with latest data', () {
    final result = compactor.compact(
      existing: const [
        QueueEntry(id: 1, operation: QueueOp.create, payload: oldPayload),
      ],
      operation: QueueOp.update,
      payload: newPayload,
      contactSynced: false,
    );

    expect(result, hasLength(1));
    expect(result.single.id, 1);
    expect(result.single.operation, QueueOp.create);
    expect(result.single.payload, newPayload);
  });

  test('create+delete removes all queue items', () {
    final result = compactor.compact(
      existing: const [
        QueueEntry(id: 1, operation: QueueOp.create, payload: oldPayload),
      ],
      operation: QueueOp.delete,
      payload: '{}',
      contactSynced: false,
    );

    expect(result, isEmpty);
  });

  test('update+update becomes one update with latest data', () {
    final result = compactor.compact(
      existing: const [
        QueueEntry(id: 2, operation: QueueOp.update, payload: oldPayload),
        QueueEntry(id: 3, operation: QueueOp.update, payload: oldPayload),
      ],
      operation: QueueOp.update,
      payload: newPayload,
      contactSynced: true,
    );

    expect(result, hasLength(1));
    expect(result.single.id, 3);
    expect(result.single.operation, QueueOp.update);
    expect(result.single.payload, newPayload);
  });

  test('update+delete becomes one delete', () {
    final result = compactor.compact(
      existing: const [
        QueueEntry(id: 2, operation: QueueOp.update, payload: oldPayload),
      ],
      operation: QueueOp.delete,
      payload: '{"id":42}',
      contactSynced: true,
    );

    expect(result, hasLength(1));
    expect(result.single.id, isNull);
    expect(result.single.operation, QueueOp.delete);
    expect(result.single.payload, '{"id":42}');
  });
}
