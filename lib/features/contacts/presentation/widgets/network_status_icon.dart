import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';

class NetworkStatusIcon extends ConsumerWidget {
  const NetworkStatusIcon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectivityAsync = ref.watch(connectivityStreamProvider);
    final isOnline = connectivityAsync.value ?? true;

    if (isOnline) {
      return const Padding(
        padding: EdgeInsets.only(right: 12),
        child: Tooltip(
          message: 'Online',
          child: Icon(Icons.wifi, color: Colors.white, size: 20),
        ),
      );
    } else {
      return const Padding(
        padding: EdgeInsets.only(right: 12),
        child: Tooltip(
          message: 'Offline (using local database)',
          child: Icon(Icons.wifi_off, color: Colors.amberAccent, size: 20),
        ),
      );
    }
  }
}
