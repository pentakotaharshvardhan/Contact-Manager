import 'package:contacts_manager/core/network/http_helper.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';

class ContactsPage {
  final List<UserDto> users;
  final int total;

  const ContactsPage({required this.users, required this.total});
}

class ContactsRemoteDataSource {
  final HttpHelper _httpHelper;

  ContactsRemoteDataSource({required HttpHelper httpHelper})
    : _httpHelper = httpHelper;

  Future<ContactsPage> getContacts({int limit = 20, int skip = 0}) async {
    final dynamic response = await _httpHelper.get(
      '/users',
      queryParameters: {'limit': limit, 'skip': skip},
    );
    if (response is Map<String, dynamic>) {
      final usersList = response['users'];
      if (usersList is List) {
        return ContactsPage(
          users: usersList
              .map((item) => UserDto.fromJson(item as Map<String, dynamic>))
              .toList(),
          total: response['total'] as int? ?? usersList.length,
        );
      }
    }
    return const ContactsPage(users: [], total: 0);
  }

  Future<List<UserDto>> searchContacts(String query) async {
    final dynamic response = await _httpHelper.get(
      '/users/search',
      queryParameters: {'q': query},
    );
    if (response is Map<String, dynamic>) {
      final usersList = response['users'];
      if (usersList is List) {
        return usersList
            .map((item) => UserDto.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    }
    return [];
  }

  Future<UserDto> createContact(Map<String, dynamic> data) async {
    final dynamic response = await _httpHelper.post('/users/add', body: data);
    if (response is Map<String, dynamic>) {
      return UserDto.fromJson(response);
    }
    throw Exception('Failed to create contact on server');
  }

  Future<UserDto> updateContact(int remoteId, Map<String, dynamic> data) async {
    final dynamic response = await _httpHelper.put(
      '/users/$remoteId',
      body: data,
    );
    if (response is Map<String, dynamic>) {
      return UserDto.fromJson(response);
    }
    throw Exception('Failed to update contact on server');
  }

  Future<bool> deleteContact(int remoteId) async {
    final dynamic response = await _httpHelper.delete('/users/$remoteId');
    if (response is Map<String, dynamic>) {
      return true;
    }
    return false;
  }
}
