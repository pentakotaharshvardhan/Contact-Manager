import 'package:flutter/material.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class SyncStatusPill extends StatelessWidget {
  final SyncStatus status;
  final bool asChip;

  const SyncStatusPill({super.key, required this.status, this.asChip = false});

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final Color textColor;
    late final Color backgroundColor;

    switch (status) {
      case SyncStatus.synced:
        label = 'Synced';
        textColor = Colors.green.shade800;
        backgroundColor = Colors.green.shade50;
        break;
      case SyncStatus.pending:
        label = 'Pending';
        textColor = Colors.orange.shade800;
        backgroundColor = Colors.orange.shade50;
        break;
      case SyncStatus.failed:
        label = 'Failed';
        textColor = Colors.red.shade800;
        backgroundColor = Colors.red.shade50;
        break;
    }

    if (asChip) {
      return Chip(
        label: Text(label),
        backgroundColor: backgroundColor,
        labelStyle: TextStyle(color: textColor, fontWeight: FontWeight.bold),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: textColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
