// Web implementation: download the file in the browser via a Blob URL.
// This is the exact download behaviour the web app has always used.

// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

Future<void> saveReportFile(List<int> bytes, String fileName) async {
  final blob = html.Blob(
      [bytes], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..click();
  html.Url.revokeObjectUrl(url);
}
