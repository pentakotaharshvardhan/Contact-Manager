import 'package:equatable/equatable.dart';

class ContactDraft extends Equatable {
  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String company;
  final String city;
  final String bloodGroup;
  final String avatarUrl;

  const ContactDraft({
    this.firstName = '',
    this.lastName = '',
    this.email = '',
    this.phone = '',
    this.company = '',
    this.city = '',
    this.bloodGroup = '',
    this.avatarUrl = '',
  });

  @override
  List<Object?> get props => [
        firstName,
        lastName,
        email,
        phone,
        company,
        city,
        bloodGroup,
        avatarUrl,
      ];
}
