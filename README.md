# Contacts Manager (Offline-First Flutter App)

An offline-first contacts management application built with Flutter. The app fetches an initial contact list from DummyJSON, stores contacts in a local SQLite database using Drift, and always displays the contact list from SQLite. Create, edit, and delete operations are applied locally first and synchronized through a persistent operation queue when connectivity is available.

## Flutter Version

```
Flutter 3.38.9 • channel stable • https://github.com/flutter/flutter.git
Framework • revision 67323de285 (11 months ago) • 2026-01-28 13:43:12 -0800
Engine • hash 5eb06b7ad5bb8cbc22c5230264c7a00ceac7674b (revision 587c18f873) (10 months ago) • 2026-01-27 23:23:03.000Z
Tools • Dart 3.10.8 • DevTools 2.51.1
```

## What Is Built

- Contact list loaded from local SQLite after the first successful online fetch.
- Paginated remote fetching (20 contacts per page) from DummyJSON.
- Search across first name, last name, email, phone, company, and city with a 350 ms debounce.
- Remote search merged into SQLite when online; local search results remain available offline.
- Create contact form with validation for name, email, and phone.
- Edit and delete contact actions with delete confirmation dialog.
- Local image selection for contact avatars, stored as base64 data in SQLite.
- Contact detail screen showing avatar, sync status, blood group, email, phone, company, and city.
- Offline-first mutations: create, update, and delete are written to SQLite before any network call.
- Persistent sync queue for pending remote operations.
- Sync status indicators: `synced`, `pending`, and `failed`.
- Global pending/failed sync banner with retry support.
- Failed sync actions on detail screen: retry sync, retry failed delete, or keep contact.
- Automatic sync trigger when connectivity is restored, followed by a server refresh that does not overwrite local changes.
- Responsive handling of long Unicode names and smaller/rotated screens.
- Light/dark theme toggle beside the Wi-Fi status icon in app bars, with theme-aware search field styling.

## Tech Stack

| Area | Technology |
| --- | --- |
| Framework | Flutter 3.38.9, Dart 3.10.8 |
| State management / dependency injection | `flutter_riverpod` |
| Local database | Drift 2.31.0 with SQLite (`drift/native.dart`) |
| Navigation | `go_router` |
| HTTP | `http` + custom `HttpHelper` |
| Connectivity | `internet_connection_checker_plus` |
| IDs | `uuid` |
| Value equality | `equatable` |
| Image selection | `image_picker` |
| Testing | `flutter_test`, `mocktail` |
| Code generation / linting | `drift_dev`, `build_runner`, `flutter_lints` |

## Setup and Run Commands

```bash
flutter pub get
flutter run
```

When changing Drift tables or schema:

```bash
dart run build_runner build --delete-conflicting-outputs
```

Static analysis and tests:

```bash
flutter analyze
flutter test
```

Optional coverage generation:

```bash
flutter test --coverage
```

## Architecture Explanation

The project follows a feature-first, layered structure:

```text
lib/
  main.dart
  app.dart
  config/
    app_config.dart
    contact_options.dart
  core/
    error/failures.dart
    network/connectivity_service.dart
    network/http_helper.dart
    router/app_router.dart
    theme/theme_provider.dart
    utils/validators.dart
  features/contacts/
    data/
      local/
        app_database.dart
        contacts_dao.dart
        sync_queue_dao.dart
        tables.dart
      mappers/contact_mapper.dart
      models/user_dto.dart
      remote/contacts_remote_data_source.dart
      repositories/contacts_repository_impl.dart
      sync/
        queue_compactor.dart
        sync_engine.dart
    domain/
      entities/contact.dart
      entities/contact_draft.dart
      entities/sync_status.dart
      repositories/contacts_repository.dart
    presentation/
      providers/contacts_providers.dart
      screens/contacts_list_screen.dart
      screens/contact_detail_screen.dart
      screens/contact_form_screen.dart
      widgets/avatar_widget.dart
      widgets/network_status_icon.dart
      widgets/theme_toggle_icon.dart
      widgets/sync_status_banner.dart
      widgets/sync_status_pill.dart
```

### Layer Responsibilities

- **Presentation**: screens, form controllers, widgets, Riverpod providers, and UI state.
- **Domain**: `Contact`, `ContactDraft`, `SyncStatus`, and the repository contract.
- **Data**: Drift database/DAOs, remote data source, mapper, repository implementation, queue compactor, and sync engine.
- **Core**: shared networking, failures, routing, and validators.
- **Config**: API base URL, page size, retry count, timeout, search debounce, and blood-group options.

### Data Flow

```text
First online load:
ContactsListScreen
  -> ContactsRepository.fetchNextPage()
  -> ContactsRemoteDataSource.getContacts() [DummyJSON /users]
  -> ContactsDao.upsertFromServer()
  -> SQLite contacts table
  -> ContactsDao.watchAll()
  -> contactsStreamProvider
  -> ContactsListScreen list

Offline mutation:
ContactFormScreen / ContactDetailScreen
  -> ContactsRepository.create/update/delete()
  -> SQLite transaction:
       update contacts row
       insert/update/remove sync queue item
  -> SyncEngine.triggerSync()
  -> no connection: returns without remote call
  -> UI updates immediately from SQLite stream

Connectivity restored:
Connectivity stream becomes online
  -> SyncEngine.triggerSync()
  -> process due queue items in order
  -> remote create/update/delete call per item
  -> update SQLite row status / remote ID / deletion tombstone
  -> remove processed queue item
  -> ContactsRepository.refresh() fetches page from DummyJSON
  -> server upsert skips locally modified, pending, failed, and deleted rows
```

### Sync Queue and Conflict Handling

Queue processing is implemented by `SyncEngine` and queue storage by `SyncQueueDao`.

Compaction rules in `QueueCompactor`:

| Existing queue state | New operation | Compaction result |
| --- | --- | --- |
| `create` | `update` | Keep one `create` with the latest payload |
| `create` | `delete` | Remove all queue items; contact is deleted locally without a remote call |
| `update` | `update` | Keep one `update` with the latest payload |
| `update` | `delete` | Replace with one `delete` operation |

Queue behavior:

- Queue rows are processed in ascending ID/creation order.
- A pending item is blocked if an earlier item for the same contact is `failed`.
- Retry delays are 2, 4, 8, and 16 seconds.
- After the fifth failed attempt, the queue item and contact are marked `failed`.
- Network failures and timeouts stop the current sync loop without consuming a retry.
- Only one sync run executes at a time; concurrent `triggerSync()` calls do not duplicate remote calls.
- Delete `404` responses are treated as successful deletion.
- On successful delete of a remotely backed contact, the row is kept as a hidden local tombstone (`isDeleted = true`) so a later server refresh cannot restore it.

### Database Reasoning

Drift schema version is `2`. Version 2 adds `is_locally_modified` to the `contacts` table.

#### `contacts` table

| Column | Purpose |
| --- | --- |
| `id` | Local primary key (`r_<remoteId>` for remote contacts, UUID for locally created contacts) |
| `remoteId` | DummyJSON user ID when available |
| `firstName`, `lastName`, `email`, `phone`, `avatarUrl`, `company`, `city`, `bloodGroup` | Contact fields |
| `syncStatus` | `synced`, `pending`, or `failed` |
| `isLocallyModified` | True when the row was created/edited/deleted locally; survives successful sync so refresh does not overwrite it |
| `isDeleted` | Hidden tombstone flag; `watchAll` excludes deleted rows |
| `updatedAt` | Last local modification time |

#### `sync_queue` table

| Column | Purpose |
| --- | --- |
| `id` | Auto-increment queue item ID and processing order |
| `contactId` | Related contact ID |
| `operation` | `create`, `update`, or `delete` |
| `payload` | JSON body sent to the remote API |
| `retryCount` | Number of failed attempts |
| `nextRetryAt` | Earliest time the item may be retried |
| `lastError` | Last failure message |
| `status` | `pending` or `failed` |

## State Management and Database Reasoning

- Riverpod owns dependency wiring and reactive streams:
  - `databaseProvider` creates the Drift `AppDatabase`.
  - DAO providers expose `ContactsDao` and `SyncQueueDao`.
  - `syncEngineProvider` and `contactsRepositoryProvider` wire local and remote layers.
  - `contactsStreamProvider` watches SQLite filtered by search query.
  - `contactDetailStreamProvider` watches a single SQLite row.
  - Queue count/failed-delete providers power the status banner and detail actions.
  - `connectivityStreamProvider` triggers sync and refresh when internet access returns.
- SQLite is the single source of truth for the UI. The app never renders remote responses directly; fetched contacts are upserted into SQLite and then emitted through Drift watchers.
- Local mutations and queue updates happen in the same database transaction so a saved local change always has a corresponding queue operation.
- Server refresh uses `upsertFromServer`, which skips:
  - contacts whose `syncStatus` is not `synced`;
  - contacts marked `isLocallyModified`;
  - hidden deleted tombstones.
- This prevents DummyJSON refresh responses from reverting local edits or resurrecting deleted contacts.

## Important Note on DummyJSON Temporary Responses

DummyJSON is a demo/fake REST API. Its create, update, and delete endpoints return simulated success responses, but the changes are temporary and are not permanently stored on the DummyJSON server. A later `GET /users` still returns the original dataset.

- When a contact is created while offline or online, it is saved in SQLite and placed in the sync queue.
- Before the create operation completes sync, create/update/delete operations can still be performed on that contact locally; queue compaction updates the outgoing payload or cancels the pair as appropriate.
- After the create operation completes sync, the contact has been saved in SQLite and has a temporary remote ID returned by DummyJSON, but DummyJSON did not retain the contact.
- Any later remote operation that depends on that temporary remote ID cannot find the contact on DummyJSON. In particular, a subsequent update enters the failed sync state after retries because `PUT /users/<temporary-id>` responds with `404`.
- Delete is a special case: the app treats a `404` delete response as successful and removes/hides the contact locally.
- Therefore, SQLite correctly preserves user changes locally, while permanent changes on a remote server require a real backend API instead of DummyJSON.

## Test Command and Test Cases

### Test Commands

```bash
flutter analyze
flutter test
flutter test test/data/sync_engine_test.dart
flutter test test/data/offline_persistence_test.dart
```

### Queue and Sync Tests

- `test/data/queue_compactor_test.dart`
  - `create + update` becomes one create with the latest payload.
  - `create + delete` removes all queue items.
  - `update + update` becomes one update with the latest payload.
  - `update + delete` becomes one delete with the remote ID payload.

- `test/data/sync_queue_dao_test.dart`
  - `nextDue` returns the oldest due pending queue item.
  - `nextDue` skips an item blocked by an earlier failed item for the same contact.
  - `watchFailedDelete` emits true when a failed delete queue item is inserted and false after it is removed.

- `test/data/sync_engine_test.dart`
  - Multiple queued updates compact to the final field values before sending.
  - Successful create clears the queue and stores the returned remote ID.
  - Failures schedule backoff delays of 2, 4, 8, and 16 seconds.
  - Scheduled retry timers eventually mark the fifth failure as failed.
  - Fifth failure marks both queue item and contact as failed.
  - Offline trigger makes no remote calls and leaves the queue pending.
  - Network failure stops the loop without consuming a retry.
  - Connection loss mid-sync leaves remaining items pending.
  - Failed delete makes the contact visible again with failed status.
  - Concurrent sync calls make only one remote request.
  - Delete `404` is counted as success.

- `test/data/offline_persistence_test.dart`
  - Uses a real temporary SQLite file, closes and reopens the database to simulate app reload.
  - Creates, updates, and deletes contacts offline and verifies direct SQLite rows.
  - Confirms no remote calls happen while offline.
  - Reconnects, syncs, and refreshes from a server that still returns the original DummyJSON-like users.
  - Verifies edited values survive, deleted contacts stay hidden, created contacts remain, and the expected remote create/update/delete calls are made.

### Other Data Tests

- `test/data/contacts_dao_test.dart`: reactive insert, server upsert does not overwrite pending rows, search across fields, case-insensitive search, multi-word search, deleted-row exclusion, empty results.
- `test/data/contacts_repository_test.dart`: create queueing, paginated fetch, failed page retry, remote search online/offline, create+edit compaction, create+delete cancellation, update+delete compaction, offline queue handling, failed delete and keep-contact behavior.
- `test/data/contacts_remote_data_source_test.dart`: remote list, search, create, update, and delete responses.
- Database schema is generated with Drift and versioned through `schemaVersion = 2` in `lib/features/contacts/data/local/app_database.dart`.

### Presentation and Utility Tests

- `test/presentation/sync_status_banner_test.dart`: pending banner, failed banner with retry-all action, both banners together.
- `test/presentation/contacts_search_test.dart`: debounce timing, final query only after rapid typing, clearing query restores full list.
- `test/presentation/contacts_list_screen_test.dart`: stream rendering, pending/failed labels, offline pending state without fetch, pagination connection drop and retry, long Unicode names on small rotated screens, cached rows after page error, fresh offline launch, empty state, initial retry, loading timeout, stream error handling.
- `test/presentation/contact_detail_screen_test.dart`: detail rendering, failed sync and failed delete actions, retry/keep contact behavior, delete confirmation cancel/confirm handling, long Unicode and small-screen layout.
- `test/presentation/contact_form_screen_test.dart`: validation messages, invalid form does not save, double-tap Save sends one create request, long Unicode input, small rotated screen at large text scale.
- `test/presentation/theme_toggle_test.dart`: toggle appears right of the Wi-Fi icon and switches light/dark theme and icon.
- `test/presentation/avatar_widget_test.dart`: initials fallback for names and Unicode-safe avatar initials.
- `test/core/utils/validators_test.dart`: name, email, and phone validators, including long Unicode names.
- `test/widget_test.dart`: app smoke test and app-level light/dark theme toggle.

### Current Test Status

`flutter analyze` completes with no issues, and `flutter test` passes all 78 tests.



### Completed  

- Offline-first SQLite persistence and reactive UI.
- Remote initial fetch and pagination from DummyJSON.
- Create/edit/delete flows with queue compaction.
- Retry, failure, connectivity recovery, and manual retry/keep-contact actions.
- Local modification protection and deletion tombstones across server refresh.
- Widget and data-layer test coverage for offline, sync, queue, UI, validation, and theme behavior.
- README documentation.