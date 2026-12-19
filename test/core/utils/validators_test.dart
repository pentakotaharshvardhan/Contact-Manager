import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/core/utils/validators.dart';

void main() {
  group('Validators', () {
    test('validateName returns error when empty or null', () {
      expect(Validators.validateName(null), 'Name is required');
      expect(Validators.validateName(''), 'Name is required');
      expect(Validators.validateName('   '), 'Name is required');
      expect(Validators.validateName('John Doe'), null);
      expect(Validators.validateName('${'😀' * 50}${'张' * 150}'), null);
    });

    test('validateEmail checks valid email format', () {
      expect(Validators.validateEmail(null), 'Email is required');
      expect(Validators.validateEmail('invalid-email'), 'Enter a valid email');
      expect(Validators.validateEmail('test@example.com'), null);
    });

    test('validatePhone checks valid phone format', () {
      expect(Validators.validatePhone(null), 'Phone number is required');
      expect(Validators.validatePhone('123'), 'Enter a valid phone number');
      expect(
        Validators.validatePhone('123456789'),
        'Enter a valid phone number',
      );
      expect(Validators.validatePhone('+1 (555) 123-4567'), null);
      expect(Validators.validatePhone('1234567890'), null);
      expect(Validators.validatePhone('+91 98765 43210'), null);
    });
  });
}
