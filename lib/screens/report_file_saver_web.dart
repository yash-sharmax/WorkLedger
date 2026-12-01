// Web implementation: download the file in the browser via a Blob URL.
// This is the exact download behaviour the web app has always used.

// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

Future<void> saveReportFile(List<int> bytes, String fileName) async {
  final blob = html.Blob([
    bytes,
  ], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.append(anchor); // attach to DOM before clicking
  anchor.click();
  // Revoke only after the browser has had a chance to start reading the blob.
  Future.delayed(const Duration(milliseconds: 500), () {
    anchor.remove();
    html.Url.revokeObjectUrl(url);
  });
}
