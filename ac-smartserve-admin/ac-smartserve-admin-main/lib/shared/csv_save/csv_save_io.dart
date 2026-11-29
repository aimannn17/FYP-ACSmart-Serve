import 'dart:convert';
import 'dart:io';

Future<String> saveCsvFile(String fileName, String csv) async {
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? Directory.current.path;
  final downloads = Directory('$home${Platform.pathSeparator}Downloads');
  final dir = downloads.existsSync() ? downloads : Directory(home);
  final file = File('${dir.path}${Platform.pathSeparator}$fileName');
  // The BOM makes Excel read "RM" and names with accents correctly.
  await file.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);
  return file.path;
}
