import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/avatar_widget.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/network_status_icon.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/sync_status_pill.dart';

class ContactDetailScreen extends ConsumerWidget {
  final String contactId;

  const ContactDetailScreen({super.key, required this.contactId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const primaryColor = Colors.teal;
    final contactAsync = ref.watch(contactDetailStreamProvider(contactId));
    final failedDeleteAsync = ref.watch(failedDeleteProvider(contactId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contact Details'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        actions: const [
          NetworkStatusIcon(),
        ],
      ),
      body: contactAsync.when(
        data: (contact) {
          if (contact == null) {
            return const Center(child: Text('Contact not found'));
          }
          final isFailedDelete = contact.syncStatus == SyncStatus.failed &&
              (failedDeleteAsync.value ?? false);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Center(
                  child: AvatarWidget(
                    avatarUrl: contact.avatarUrl,
                    firstName: contact.firstName,
                    lastName: contact.lastName,
                    radius: 50,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  contact.fullName,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SyncStatusPill(status: contact.syncStatus),
                    if (contact.bloodGroup.isNotEmpty)
                      Chip(
                        label: Text('Blood: ${contact.bloodGroup}'),
                        backgroundColor: Colors.red.shade50,
                        labelStyle: TextStyle(
                            color: Colors.red.shade800,
                            fontWeight: FontWeight.bold),
                      ),
                  ],
                ),
                if (isFailedDelete) ...[
                  const SizedBox(height: 12),
                  _FailureBox(
                    title: 'Delete failed',
                    message:
                        'This contact could not be deleted after 5 attempts.',
                    actions: [
                      ElevatedButton(
                        onPressed: () {
                          ref
                              .read(contactsRepositoryProvider)
                              .retryFailed();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Retry delete'),
                      ),
                      OutlinedButton(
                        onPressed: () {
                          ref
                              .read(contactsRepositoryProvider)
                              .keepContact(contactId);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.teal,
                        ),
                        child: const Text('Keep contact'),
                      ),
                    ],
                  ),
                ] else if (contact.syncStatus == SyncStatus.failed) ...[
                  const SizedBox(height: 12),
                  _FailureBox(
                    title: 'Sync failed',
                    message: 'Syncing this contact failed after 5 attempts.',
                    actions: [
                      ElevatedButton(
                        onPressed: () {
                          ref
                              .read(contactsRepositoryProvider)
                              .retryFailed();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade700,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Retry Sync'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 24),
                Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        DetailRow(
                            icon: Icons.email,
                            label: 'Email',
                            value: contact.email.isNotEmpty
                                ? contact.email
                                : 'N/A'),
                        const Divider(),
                        DetailRow(
                            icon: Icons.phone,
                            label: 'Phone',
                            value: contact.phone.isNotEmpty
                                ? contact.phone
                                : 'N/A'),
                        const Divider(),
                        DetailRow(
                            icon: Icons.business,
                            label: 'Company',
                            value: contact.company.isNotEmpty
                                ? contact.company
                                : 'N/A'),
                        const Divider(),
                        DetailRow(
                            icon: Icons.location_city,
                            label: 'City',
                            value: contact.city.isNotEmpty
                                ? contact.city
                                : 'N/A'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            context.go('/contact/$contactId/edit'),
                        icon: const Icon(Icons.edit, color: Colors.white),
                        label: const Text('Edit'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Delete Contact'),
                              content: Text(
                                  'Are you sure you want to delete ${contact.fullName}?'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Delete',
                                      style: TextStyle(color: Colors.red)),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await ref
                                .read(contactsRepositoryProvider)
                                .delete(contactId);
                            if (context.mounted) {
                              context.go('/');
                            }
                          }
                        },
                        icon: const Icon(Icons.delete, color: Colors.white),
                        label: const Text('Delete'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _FailureBox extends StatelessWidget {
  final String title;
  final String message;
  final List<Widget> actions;

  const _FailureBox({
    required this.title,
    required this.message,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: Colors.red.shade700, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.red.shade900,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.red.shade900,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: actions,
          ),
        ],
      ),
    );
  }
}

class DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const DetailRow(
      {super.key,
      required this.icon,
      required this.label,
      required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.teal),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                Text(value,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
