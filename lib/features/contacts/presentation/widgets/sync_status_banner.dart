import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';

class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingCount = ref.watch(pendingQueueCountProvider).value ?? 0;
    final failedCount = ref.watch(failedQueueCountProvider).value ?? 0;

    if (pendingCount == 0 && failedCount == 0) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pendingCount > 0)
          _Banner(
            icon: Icons.sync,
            backgroundColor: Colors.blueGrey.shade50,
            foregroundColor: Colors.blueGrey.shade800,
            message:
                '$pendingCount ${pendingCount == 1 ? 'change' : 'changes'} waiting to sync',
          ),
        if (failedCount > 0)
          _Banner(
            icon: Icons.error_outline,
            backgroundColor: Colors.red.shade100,
            foregroundColor: Colors.red.shade900,
            message:
                '$failedCount ${failedCount == 1 ? 'change' : 'changes'} failed to sync',
            action: TextButton(
              onPressed: () {
                ref.read(contactsRepositoryProvider).retryFailed();
              },
              child: const Text('Retry'),
            ),
          ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String message;
  final Widget? action;

  const _Banner({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: backgroundColor,
      child: Row(
        children: [
          Icon(icon, size: 20, color: foregroundColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foregroundColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
