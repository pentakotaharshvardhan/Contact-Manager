enum QueueOp { create, update, delete }

class QueueEntry {
  final int? id;
  final QueueOp operation;
  final String payload;

  const QueueEntry({
    this.id,
    required this.operation,
    required this.payload,
  });
}

class QueueCompactor {
  const QueueCompactor();

  List<QueueEntry> compact({
    required List<QueueEntry> existing,
    required QueueOp operation,
    required String payload,
    required bool contactSynced,
  }) {
    switch (operation) {
      case QueueOp.create:
        final create = existing
            .where((entry) => entry.operation == QueueOp.create)
            .firstOrNull;
        if (create != null) {
          return [
            QueueEntry(
              id: create.id,
              operation: QueueOp.create,
              payload: payload,
            ),
          ];
        }
        return [QueueEntry(operation: QueueOp.create, payload: payload)];

      case QueueOp.update:
        final create = existing
            .where((entry) => entry.operation == QueueOp.create)
            .firstOrNull;
        if (create != null) {
          return [
            QueueEntry(
              id: create.id,
              operation: QueueOp.create,
              payload: payload,
            ),
          ];
        }
        final delete = existing
            .where((entry) => entry.operation == QueueOp.delete)
            .firstOrNull;
        if (delete != null) {
          return [delete];
        }
        final update = existing
            .where((entry) => entry.operation == QueueOp.update)
            .lastOrNull;
        if (update != null) {
          return [
            QueueEntry(
              id: update.id,
              operation: QueueOp.update,
              payload: payload,
            ),
          ];
        }
        return [QueueEntry(operation: QueueOp.update, payload: payload)];

      case QueueOp.delete:
        if (!contactSynced) {
          return [];
        }
        final delete = existing
            .where((entry) => entry.operation == QueueOp.delete)
            .firstOrNull;
        if (delete != null) {
          return [delete];
        }
        return [QueueEntry(operation: QueueOp.delete, payload: payload)];
    }
  }
}
