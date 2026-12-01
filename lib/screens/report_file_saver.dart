// Saves the report .xlsx file on the current platform.
// Web: browser download (dart:html Blob + AnchorElement).
// Mobile: save to the app documents directory and open the share sheet.
export 'report_file_saver_stub.dart'
    if (dart.library.html) 'report_file_saver_web.dart';
