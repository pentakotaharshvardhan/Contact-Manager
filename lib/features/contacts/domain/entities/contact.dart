import 'package:equatable/equatable.dart';
import 'sync_status.dart';

class Contact extends Equatable {
  final String id;
  final int? remoteId;
  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String avatarUrl;
  final String company;
  final String city;
  final String bloodGroup;
  final SyncStatus syncStatus;
  final bool isDeleted;
  final DateTime updatedAt;

  const Contact({
    required this.id,
    this.remoteId,
    this.firstName = '',
    this.lastName = '',
    this.email = '',
    this.phone = '',
    this.avatarUrl = '',
    this.company = '',
    this.city = '',
    this.bloodGroup = '',
    this.syncStatus = SyncStatus.synced,
    this.isDeleted = false,
    required this.updatedAt,
  });

  String get fullName => '$firstName $lastName'.trim();

  Contact copyWith({
    String? id,
    int? remoteId,
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
    String? avatarUrl,
    String? company,
    String? city,
    String? bloodGroup,
    SyncStatus? syncStatus,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return Contact(
      id: id ?? this.id,
      remoteId: remoteId ?? this.remoteId,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      company: company ?? this.company,
      city: city ?? this.city,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      syncStatus: syncStatus ?? this.syncStatus,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        remoteId,
        firstName,
        lastName,
        email,
        phone,
        avatarUrl,
        company,
        city,
        bloodGroup,
        syncStatus,
        isDeleted,
        updatedAt,
      ];
}
