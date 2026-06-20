import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authStateProvider).asData?.value;
});

Future<void> signInWithGoogle() async {
  await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
}

Future<void> signOut() async {
  await FirebaseAuth.instance.signOut();
}
