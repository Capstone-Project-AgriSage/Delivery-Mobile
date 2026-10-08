import 'dart:io';

import 'package:delivery_mobile/features/deliveries/data/proof_photo.dart';

/// A camera that returns whatever the test sets up, and counts how often it was opened.
class FakeProofPhotoService implements ProofPhotoService {
  /// What the camera "takes" next. Null means the driver backs out.
  PickedPhoto? next = fakePhoto();

  /// Set to make the camera fail (for example with a [PhotoException]).
  Object? takeError;

  /// A photo kept by Android from before the app was closed. Handed out once.
  PickedPhoto? lost;

  int takes = 0;

  @override
  Future<PickedPhoto?> takePhoto() async {
    takes++;
    if (takeError != null) throw takeError!;
    return next;
  }

  @override
  Future<PickedPhoto?> recoverLostPhoto() async {
    final photo = lost;
    lost = null;
    return photo;
  }
}

/// A photo that is not really on disk: the screens show a stand-in when a picture cannot be read.
PickedPhoto fakePhoto([String name = 'proof-1']) =>
    PickedPhoto(path: '${Directory.systemTemp.path}/$name.jpg', sizeBytes: 123456, type: ImageType.jpeg);
