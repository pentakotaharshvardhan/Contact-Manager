import '../entities/contact.dart';
import '../entities/contact_draft.dart';

abstract class ContactsRepository {
  Stream<List<Contact>> watchContacts(String query);

  Stream<Contact?> watchById(String id);

  Future<bool> fetchNextPage();

  Future<void> refresh();

  Future<void> searchRemote(String query);

  Future<void> create(ContactDraft draft);

  Future<void> update(Contact contact);

  Future<void> delete(String id);

  Future<void> keepContact(String id);

  Future<void> retryFailed();
}
