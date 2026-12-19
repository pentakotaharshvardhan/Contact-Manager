import '../../domain/entities/contact.dart';
import '../local/app_database.dart';


extension ContactRowMapper on ContactRow {
  Contact toEntity() {
    return Contact(
      id: id,
      remoteId: remoteId,
      firstName: firstName,
      lastName: lastName,
      email: email,
      phone: phone,
      avatarUrl: avatarUrl,
      company: company,
      city: city,
      bloodGroup: bloodGroup,
      syncStatus: syncStatus,
      isDeleted: isDeleted,
      updatedAt: updatedAt,
    );
  }
}

extension ContactEntityMapper on Contact {
  ContactRow toRow() {
    return ContactRow(
      id: id,
      remoteId: remoteId,
      firstName: firstName,
      lastName: lastName,
      email: email,
      phone: phone,
      avatarUrl: avatarUrl,
      company: company,
      city: city,
      bloodGroup: bloodGroup,
      syncStatus: syncStatus,
      isLocallyModified: false,
      isDeleted: isDeleted,
      updatedAt: updatedAt,
    );
  }
}
