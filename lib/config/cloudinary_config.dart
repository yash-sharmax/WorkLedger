// Cloudinary settings for worker document uploads (e.g. Aadhaar).
//
// Account: YS Projects (ysprojects001@gmail.com), free plan,
// cloud name "fiempjob", unsigned preset "workledger-docs".
// The Cloudinary password is in Bitwarden ("cloudinary-workledger").
//
// NOTE (free plan): Cloudinary blocks delivery of PDF (and ZIP) files
// by default on free accounts — uploads succeed, but the file URL
// answers 401 "deny or ACL failure" until "Allow delivery of PDF and
// ZIP files" is turned on in Console → Settings → Security. Photos
// (jpg/png/...) are not affected. If PDF documents ever fail to open
// in the app, check that setting first.
class CloudinaryConfig {
  static const String cloudName = 'fiempjob';
  static const String uploadPreset = 'workledger-docs';

  /// All documents are stored under this folder in Cloudinary.
  static const String folder = 'workledger-docs';

  static bool get isConfigured =>
      cloudName.isNotEmpty && cloudName != 'YOUR_CLOUD_NAME';
}
