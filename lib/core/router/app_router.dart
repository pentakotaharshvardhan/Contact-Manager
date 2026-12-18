import 'package:go_router/go_router.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contacts_list_screen.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contact_detail_screen.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contact_form_screen.dart';

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const ContactsListScreen(),
      routes: [
        GoRoute(
          path: 'detail/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return ContactDetailScreen(contactId: id);
          },
        ),
        GoRoute(
          path: 'create',
          builder: (context, state) => const ContactFormScreen(),
        ),
        GoRoute(
          path: 'edit/:id',
          builder: (context, state) {
            final id = state.pathParameters['id']!;
            return ContactFormScreen(contactId: id);
          },
        ),
      ],
    ),
  ],
);
