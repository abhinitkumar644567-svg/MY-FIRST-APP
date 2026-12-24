import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

/// Result of compressing & uploading a gallery avatar to Firebase Storage.
class AvatarUploadResult {
  const AvatarUploadResult({
    required this.downloadUrl,
    required this.compressedBytes,
    required this.contentType,
  });

  final String downloadUrl;
  final int compressedBytes;
  final String contentType;

  String get sizeLabel => '${(compressedBytes / 1024).toStringAsFixed(1)} KB';
}

/// Handles gallery avatar pick -> 1:1 crop -> heavy 256x256 WebP/JPEG compression
/// (~15-40 KB target, hard <= 100 KB rule) -> Firebase Storage upload at `avatars/{uid}.webp`.
class AvatarService {
  AvatarService({
    ImagePicker? picker,
    ImageCropper? cropper,
    FirebaseStorage? storage,
  })  : _picker = picker ?? ImagePicker(),
        _cropper = cropper ?? ImageCropper(),
        _storage = storage;

  final ImagePicker _picker;
  final ImageCropper _cropper;
  final FirebaseStorage? _storage;

  static const int maxUploadBytes = 100 * 1024; // 100 KB strict rule cap
  static const int targetBytes = 40 * 1024; // ~15-40 KB ideal target
  static const int avatarPx = 256;

  Future<AvatarUploadResult?> pickCropCompressAndUpload({
    required String uid,
  }) async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 90,
    );
    if (picked == null) return null;

    var sourcePath = picked.path;
    if (!kIsWeb) {
      final cropped = await _cropper.cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        compressQuality: 90,
        maxWidth: 512,
        maxHeight: 512,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Avatar',
            lockAspectRatio: true,
            hideBottomControls: false,
            initAspectRatio: CropAspectRatioPreset.square,
          ),
          IOSUiSettings(
            title: 'Crop Avatar',
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
        ],
      );
      if (cropped == null) return null;
      sourcePath = cropped.path;
    }

    final compressed = await _compressToAvatar(sourcePath);
    if (compressed.bytes.length > maxUploadBytes) {
      throw Exception(
        'Compressed image is ${(compressed.bytes.length / 1024).toStringAsFixed(1)} KB (max 100 KB). Please pick a simpler image.',
      );
    }

    final storage = _storage ?? FirebaseStorage.instance;
    final ref = storage.ref().child('avatars').child('$uid.webp');
    await ref.putData(
      compressed.bytes,
      SettableMetadata(
        contentType: compressed.contentType,
        cacheControl: 'public,max-age=3600',
      ),
    );
    final url = await ref.getDownloadURL();
    return AvatarUploadResult(
      downloadUrl: url,
      compressedBytes: compressed.bytes.length,
      contentType: compressed.contentType,
    );
  }

  Future<({Uint8List bytes, String contentType})> _compressToAvatar(
    String path,
  ) async {
    const qualities = [75, 60, 45, 32, 22];

    // Primary: 256x256 WebP targeting ~15-40 KB
    for (final q in qualities) {
      try {
        final out = await FlutterImageCompress.compressWithFile(
          path,
          minWidth: avatarPx,
          minHeight: avatarPx,
          quality: q,
          format: CompressFormat.webp,
          keepExif: false,
        );
        if (out != null && out.isNotEmpty) {
          if (out.length <= targetBytes || q == qualities.last) {
            return (bytes: out, contentType: 'image/webp');
          }
        }
      } catch (_) {
        break; // Device encoder lacks WebP; fall back cleanly to JPEG
      }
    }

    // Fallback: 256x256 JPEG targeting <= 100 KB
    for (final q in qualities) {
      final out = await FlutterImageCompress.compressWithFile(
        path,
        minWidth: avatarPx,
        minHeight: avatarPx,
        quality: q,
        format: CompressFormat.jpeg,
        keepExif: false,
      );
      if (out != null && out.isNotEmpty) {
        if (out.length <= targetBytes || q == qualities.last) {
          return (bytes: out, contentType: 'image/jpeg');
        }
      }
    }

    throw Exception('Could not compress the selected image on this device.');
  }
}
