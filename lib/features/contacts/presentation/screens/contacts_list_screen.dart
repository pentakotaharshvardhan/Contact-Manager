import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:contacts_manager/config/app_config.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/avatar_widget.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/network_status_icon.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/sync_status_banner.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/sync_status_pill.dart';

class ContactsListScreen extends ConsumerStatefulWidget {
  const ContactsListScreen({super.key});

  @override
  ConsumerState<ContactsListScreen> createState() => _ContactsListScreenState();
}

class _ContactsListScreenState extends ConsumerState<ContactsListScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _debounceTimer;
  Timer? _initialLoadTimer;
  bool _isInitialLoading = true;
  bool _isInitialFetchPending = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _initialLoadTimedOut = false;
  bool _isOffline = false;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(searchQueryProvider);
    _scrollController.addListener(_onScroll);

    // Initial fetch & sync trigger on app start
    Future.microtask(() {
      _loadInitialPage();
      ref.read(syncEngineProvider).triggerSync();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _debounceTimer?.cancel();
    _initialLoadTimer?.cancel();
    super.dispose();
  }

  Future<void> _onScroll() async {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      await _loadNextPage();
    }
  }

  Future<void> _loadInitialPage() async {
    if (_isInitialFetchPending) return;

    _isInitialFetchPending = true;
    _initialLoadTimer?.cancel();
    _initialLoadTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted || !_isInitialLoading) return;
      setState(() {
        _isInitialLoading = false;
        _initialLoadTimedOut = true;
      });
    });

    try {
      final isOnline = await ref
          .read(connectivityServiceProvider)
          .hasConnection;
      if (!isOnline) {
        if (mounted) {
          setState(() {
            _isOffline = true;
            _isInitialLoading = false;
          });
        }
        return;
      }

      final hasMore = await ref
          .read(contactsRepositoryProvider)
          .fetchNextPage();
      if (mounted) {
        setState(() {
          _hasMore = hasMore;
          _isOffline = false;
          _loadError = null;
          _isInitialLoading = false;
          _initialLoadTimedOut = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = error;
          _isInitialLoading = false;
        });
      }
    } finally {
      _isInitialFetchPending = false;
      _initialLoadTimer?.cancel();
    }
  }

  Future<void> _retryInitialPage() async {
    if (_isInitialFetchPending) return;
    setState(() {
      _isInitialLoading = true;
      _initialLoadTimedOut = false;
      _isOffline = false;
      _loadError = null;
    });
    await _loadInitialPage();
  }

  Future<void> _loadNextPage() async {
    if (_isLoadingMore || !_hasMore) return;

    setState(() {
      _isLoadingMore = true;
      _loadError = null;
      _isOffline = false;
    });
    try {
      final isOnline = await ref
          .read(connectivityServiceProvider)
          .hasConnection;
      if (!isOnline) {
        if (mounted) setState(() => _isOffline = true);
        return;
      }

      final hasMore = await ref
          .read(contactsRepositoryProvider)
          .fetchNextPage();
      if (mounted) {
        setState(() {
          _hasMore = hasMore;
          _loadError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    } finally {
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _refreshContacts() async {
    setState(() {
      _hasMore = true;
      _loadError = null;
      _isOffline = false;
    });
    try {
      await ref.read(syncEngineProvider).triggerSync();
      await ref.read(contactsRepositoryProvider).refresh();
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  Widget _buildRefreshableMessage(Widget message) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return RefreshIndicator(
          onRefresh: _refreshContacts,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(
                height: constraints.maxHeight,
                child: Center(child: message),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    if (_isInitialLoading) {
      return _buildRefreshableMessage(const CircularProgressIndicator());
    }

    if (_initialLoadTimedOut) {
      return _buildRefreshableMessage(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Loading contacts is taking longer than expected.'),
            TextButton(
              onPressed: _isInitialFetchPending ? null : _retryInitialPage,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_loadError != null) {
      return _buildRefreshableMessage(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load contacts.'),
            TextButton(
              onPressed: _retryInitialPage,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (_isOffline) {
      return _buildRefreshableMessage(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 40, color: Colors.grey),
            const SizedBox(height: 8),
            const Text('You are offline. Contacts will appear when connected.'),
            TextButton(
              onPressed: _retryInitialPage,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return _buildRefreshableMessage(
      const Text('No contacts found', style: TextStyle(color: Colors.grey)),
    );
  }

  void _onSearchChanged(String query) {
    final trimmed = query.trim();
    setState(() {}); // Instant update for clear icon
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      const Duration(milliseconds: AppConfig.searchDebounceMs),
      () {
        ref.read(searchQueryProvider.notifier).updateQuery(trimmed);
        _runRemoteSearch(trimmed);
      },
    );
  }

  Future<void> _runRemoteSearch(String query) async {
    try {
      await ref.read(contactsRepositoryProvider).searchRemote(query);
    } catch (_) {
      // Remote search is best-effort; local results stay visible.
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Colors.teal;
    final contactsAsync = ref.watch(contactsStreamProvider);
    final isOnline = ref.watch(connectivityStreamProvider).value;

    ref.listen<AsyncValue<List<Contact>>>(contactsStreamProvider, (_, next) {
      next.when(
        data: (_) {},
        loading: () {},
        error: (error, stackTrace) {
          if (kDebugMode) {
            debugPrint('Contacts stream failed: $error');
            debugPrint(stackTrace.toString());
          }
        },
      );
    });

    // Auto-sync & refresh when internet connectivity is restored
    ref.listen<AsyncValue<bool>>(connectivityStreamProvider, (prev, next) {
      final wasOffline = prev?.value != true;
      final isNowOnline = next.value == true;
      if (wasOffline && isNowOnline) {
        setState(() {
          _isOffline = false;
          _hasMore = true;
        });
        ref.read(syncEngineProvider).triggerSync();
        _refreshContacts();
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Contacts',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        actions: const [NetworkStatusIcon()],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search contact...',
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
          if (isOnline == false || _isOffline)
            Container(
              width: double.infinity,
              color: Colors.blueGrey.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: const Row(
                children: [
                  Icon(Icons.wifi_off, size: 18, color: Colors.blueGrey),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Offline - saved changes stay on this device'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: contactsAsync.when(
              data: (contacts) {
                if (contacts.isEmpty) {
                  return _buildEmptyState();
                }
                return RefreshIndicator(
                  onRefresh: _refreshContacts,
                  child: ListView.builder(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount:
                        contacts.length +
                        (_isLoadingMore || _loadError != null ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == contacts.length) {
                        if (_isLoadingMore) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: Center(
                            child: TextButton(
                              onPressed: _loadNextPage,
                              child: const Text(
                                'Could not load more contacts. Retry',
                              ),
                            ),
                          ),
                        );
                      }
                      final contact = contacts[index];
                      return ContactTile(contact: contact);
                    },
                  ),
                );
              },
              loading: () =>
                  _buildRefreshableMessage(const CircularProgressIndicator()),
              error: (error, stackTrace) => _buildRefreshableMessage(
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load saved contacts.'),
                    TextButton(
                      onPressed: _refreshContacts,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.go('/contact/new'),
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
    final subtitle = contact.phone.isNotEmpty ? contact.phone : contact.email;

    return InkWell(
      onTap: () => context.go('/contact/${contact.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AvatarWidget(
              avatarUrl: contact.avatarUrl,
              firstName: contact.firstName,
              lastName: contact.lastName,
              radius: 22,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    contact.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SyncStatusPill(status: contact.syncStatus),
                      if (contact.bloodGroup.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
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
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
