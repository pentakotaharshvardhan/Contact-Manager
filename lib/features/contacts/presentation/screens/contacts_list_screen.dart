import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:contacts_manager/config/app_config.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/sync_status_banner.dart';

class ContactsListScreen extends ConsumerStatefulWidget {
  const ContactsListScreen({super.key});

  @override
  ConsumerState<ContactsListScreen> createState() => _ContactsListScreenState();
}

class _ContactsListScreenState extends ConsumerState<ContactsListScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(searchQueryProvider);
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(contactsRepositoryProvider).fetchNextPage();
    }
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      const Duration(milliseconds: AppConfig.searchDebounceMs),
      () {
        ref.read(searchQueryProvider.notifier).updateQuery(query);
        ref.read(contactsRepositoryProvider).searchRemote(query);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Colors.teal;
    final contactsAsync = ref.watch(contactsStreamProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts Manager',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search contacts...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          const SyncStatusBanner(),
          Expanded(
            child: contactsAsync.when(
              data: (contacts) {
                if (contacts.isEmpty) {
                  return const Center(
                      child: Text('No contacts found',
                          style: TextStyle(color: Colors.grey)));
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    await ref.read(contactsRepositoryProvider).refresh();
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    itemCount: contacts.length,
                    itemBuilder: (context, index) {
                      final contact = contacts[index];
                      return ContactTile(contact: contact);
                    },
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, st) => Center(child: Text('Error: $e')),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.go('/create'),
        backgroundColor: primaryColor,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}

class ContactTile extends StatelessWidget {
  final Contact contact;

  const ContactTile({super.key, required this.contact});

  @override
  Widget build(BuildContext context) {
    IconData syncIcon;
    Color syncColor;
    String tooltip;

    switch (contact.syncStatus) {
      case SyncStatus.synced:
        syncIcon = Icons.cloud_done;
        syncColor = Colors.green;
        tooltip = 'Synced';
        break;
      case SyncStatus.pending:
        syncIcon = Icons.sync;
        syncColor = Colors.orange;
        tooltip = 'Pending sync';
        break;
      case SyncStatus.failed:
        syncIcon = Icons.error;
        syncColor = Colors.red;
        tooltip = 'Sync failed';
        break;
    }

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Colors.teal.shade100,
        backgroundImage: contact.avatarUrl.isNotEmpty
            ? NetworkImage(contact.avatarUrl)
            : null,
        child: contact.avatarUrl.isEmpty
            ? Text(
                contact.firstName.isNotEmpty
                    ? contact.firstName[0].toUpperCase()
                    : '?',
                style: const TextStyle(
                    color: Colors.teal, fontWeight: FontWeight.bold),
              )
            : null,
      ),
      title: Text(
        contact.fullName,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(contact.phone.isNotEmpty ? contact.phone : contact.email),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (contact.bloodGroup.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Text(
                contact.bloodGroup,
                style: TextStyle(
                    fontSize: 12,
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.bold),
              ),
            ),
          Tooltip(
            message: tooltip,
            child: Icon(syncIcon, color: syncColor, size: 20),
          ),
        ],
      ),
      onTap: () => context.go('/detail/${contact.id}'),
    );
  }
}
