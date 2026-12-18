import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';

class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingAsync = ref.watch(pendingQueueCountProvider);
    final failedAsync = ref.watch(failedQueueCountProvider);

    final pendingCount = pendingAsync.value ?? 0;
    final failedCount = failedAsync.value ?? 0;

    if (pendingCount == 0 && failedCount == 0) {
      return const SizedBox.shrink();
    }

    final isError = failedCount > 0;
    final backgroundColor = isError ? Colors.red.shade100 : Colors.amber.shade100;
    final textColor = isError ? Colors.red.shade900 : Colors.amber.shade900;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: backgroundColor,
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.sync,
            size: 20,
            color: textColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isError
                  ? '$failedCount failed sync operation(s).'
                  : 'Syncing $pendingCount pending change(s)...',
              style: TextStyle(color: textColor, fontWeight: FontWeight.w500),
            ),
          ),
          if (isError)
            TextButton(
              onPressed: () {
                ref.read(contactsRepositoryProvider).retryFailed();
              },
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
