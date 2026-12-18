import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/network/http_helper.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';

class MockHttpHelper extends Mock implements HttpHelper {}

void main() {
  late MockHttpHelper mockHttpHelper;
  late ContactsRemoteDataSource dataSource;

  setUp(() {
    mockHttpHelper = MockHttpHelper();
    dataSource = ContactsRemoteDataSource(httpHelper: mockHttpHelper);
  });

  group('ContactsRemoteDataSource', () {
    test('getContacts returns list of UserDto on success', () async {
      when(() => mockHttpHelper.get('/users',
              queryParameters: any(named: 'queryParameters')))
          .thenAnswer((_) async => {
                'users': [
                  {
                    'id': 1,
                    'firstName': 'John',
                    'lastName': 'Doe',
                    'email': 'john@example.com',
                    'phone': '123456',
                    'image': 'img.png',
                    'company': {'name': 'Acme'},
                    'address': {'city': 'NYC'},
                    'bloodGroup': 'A+'
                  }
                ]
              });

      final result = await dataSource.getContacts(limit: 10, skip: 0);
      expect(result.length, 1);
      expect(result.first.firstName, 'John');
      expect(result.first.company, 'Acme');
    });

    test('searchContacts returns list of UserDto', () async {
      when(() => mockHttpHelper.get('/users/search',
              queryParameters: any(named: 'queryParameters')))
          .thenAnswer((_) async => {
                'users': [
                  {
                    'id': 2,
                    'firstName': 'Jane',
                    'lastName': 'Doe',
                    'email': 'jane@example.com',
                    'phone': '654321',
                    'image': 'img2.png',
                    'company': {'name': 'Corp'},
                    'address': {'city': 'LA'},
                    'bloodGroup': 'O-'
                  }
                ]
              });

      final result = await dataSource.searchContacts('Jane');
      expect(result.length, 1);
      expect(result.first.firstName, 'Jane');
    });

    test('createContact returns UserDto', () async {
      when(() => mockHttpHelper.post('/users/add', body: any(named: 'body')))
          .thenAnswer((_) async => {
                'id': 209,
                'firstName': 'New',
                'lastName': 'User',
                'email': 'new@example.com',
                'phone': '111111',
                'image': '',
                'company': {'name': ''},
                'address': {'city': ''},
                'bloodGroup': 'B+'
              });

      final result = await dataSource.createContact({'firstName': 'New'});
      expect(result.id, 209);
      expect(result.firstName, 'New');
    });

    test('updateContact returns UserDto', () async {
      when(() => mockHttpHelper.put('/users/1', body: any(named: 'body')))
          .thenAnswer((_) async => {
                'id': 1,
                'firstName': 'Updated',
                'lastName': 'Doe',
                'email': 'john@example.com',
                'phone': '123456',
                'image': '',
                'company': {'name': ''},
                'address': {'city': ''},
                'bloodGroup': 'A+'
              });

      final result =
          await dataSource.updateContact(1, {'firstName': 'Updated'});
      expect(result.firstName, 'Updated');
    });

    test('deleteContact returns true on success', () async {
      when(() => mockHttpHelper.delete('/users/1'))
          .thenAnswer((_) async => {'id': 1, 'isDeleted': true});

      final result = await dataSource.deleteContact(1);
      expect(result, true);
    });
  });
}
