import 'package:delivery_mobile/core/network/dio_provider.dart';

/// A stand-in for the signed-in user that a test can change.
class TestUserId extends SessionUserId {
  TestUserId(this.initial);

  final String? initial;

  @override
  String? build() => initial;

  void set(String? id) => state = id;
}
