import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// The server takes proof photos up to 5 MB, as JPEG, PNG or WebP (FE_GUIDE_FLOW_2 §D2).
const maxProofPhotoBytes = 5 * 1024 * 1024;

/// The longest side of a photo, in pixels. A phone camera gives 4000+; 1600 is plenty to read a bag and a doorway.
const proofPhotoMaxEdge = 1600.0;
const proofPhotoQuality = 80;

enum ImageType {
  jpeg('image/jpeg', 'jpg'),
  png('image/png', 'png'),
  webp('image/webp', 'webp');

  const ImageType(this.mimeType, this.extension);

  final String mimeType;
  final String extension;
}

/// What a file really is, from its first bytes (a name or a header sent by a phone can be wrong). Null for anything else.
ImageType? detectImageType(List<int> head) {
  bool starts(List<int> signature, {int at = 0}) {
    if (head.length < at + signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (head[at + i] != signature[i]) return false;
    }
    return true;
  }

  if (starts([0xFF, 0xD8, 0xFF])) return ImageType.jpeg;
  if (starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return ImageType.png;
  // WebP: "RIFF" + four size bytes + "WEBP".
  if (starts([0x52, 0x49, 0x46, 0x46]) && starts([0x57, 0x45, 0x42, 0x50], at: 8)) return ImageType.webp;
  return null;
}

/// A photo ready to upload.
class PickedPhoto {
  const PickedPhoto({required this.path, required this.sizeBytes, required this.type});

  final String path;
  final int sizeBytes;
  final ImageType type;
}

/// Why a photo cannot be used, in words for the driver.
class PhotoException implements Exception {
  const PhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Takes the proof photo. An interface so the screens can be tested without a camera.
abstract class ProofPhotoService {
  /// Opens the camera. Null when the driver backs out.
  Future<PickedPhoto?> takePhoto();

  /// A photo taken just before Android closed the app to free memory, if there is one. Android can end the app while
  /// the camera is open; the picture is kept and can be fetched when the app starts again.
  Future<PickedPhoto?> recoverLostPhoto();
}

class ImagePickerProofPhotoService implements ProofPhotoService {
  ImagePickerProofPhotoService([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedPhoto?> takePhoto() async {
    try {
      // The camera app is the system's, so no CAMERA permission is declared. The picker shrinks and re-encodes the
      // picture, which keeps it far under the 5 MB limit; the checks below are only a safety net.
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: proofPhotoMaxEdge,
        maxHeight: proofPhotoMaxEdge,
        imageQuality: proofPhotoQuality,
      );
      return file == null ? null : await _check(file);
    } on PlatformException {
      throw const PhotoException('Không mở được camera. Vui lòng thử lại.');
    }
  }

  @override
  Future<PickedPhoto?> recoverLostPhoto() async {
    try {
      final lost = await _picker.retrieveLostData();
      if (lost.isEmpty || lost.file == null) return null;
      return await _check(lost.file!);
    } on PlatformException {
      return null;
    } on PhotoException {
      return null;
    }
  }

  Future<PickedPhoto> _check(XFile file) async {
    final size = await file.length();
    if (size > maxProofPhotoBytes) {
      throw const PhotoException('Ảnh quá lớn (tối đa 5 MB). Vui lòng chụp lại.');
    }
    final head = <int>[];
    await for (final chunk in file.openRead(0, 12)) {
      head.addAll(chunk);
    }
    final type = detectImageType(head);
    if (type == null) throw const PhotoException('Chỉ nhận ảnh JPEG, PNG hoặc WebP.');
    return PickedPhoto(path: file.path, sizeBytes: size, type: type);
  }
}

final proofPhotoServiceProvider = Provider<ProofPhotoService>((ref) => ImagePickerProofPhotoService());
