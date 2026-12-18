class UserDto {
  final int id;
  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String avatarUrl;
  final String company;
  final String city;
  final String bloodGroup;

  const UserDto({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.phone,
    required this.avatarUrl,
    required this.company,
    required this.city,
    required this.bloodGroup,
  });

  factory UserDto.fromJson(Map<String, dynamic> json) {
    final companyMap = json['company'];
    String companyName = '';
    if (companyMap is Map<String, dynamic>) {
      companyName = companyMap['name']?.toString() ?? '';
    } else if (companyMap is String) {
      companyName = companyMap;
    }

    final addressMap = json['address'];
    String cityName = '';
    if (addressMap is Map<String, dynamic>) {
      cityName = addressMap['city']?.toString() ?? '';
    }

    return UserDto(
      id: json['id'] is int
          ? json['id']
          : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      firstName: json['firstName']?.toString() ?? '',
      lastName: json['lastName']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      avatarUrl:
          json['image']?.toString() ?? json['avatarUrl']?.toString() ?? '',
      company: companyName,
      city: cityName,
      bloodGroup: json['bloodGroup']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'phone': phone,
      'image': avatarUrl,
      'company': {'name': company},
      'address': {'city': city},
      'bloodGroup': bloodGroup,
    };
  }
}
