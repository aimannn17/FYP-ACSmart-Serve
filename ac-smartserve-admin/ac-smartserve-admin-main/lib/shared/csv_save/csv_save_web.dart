import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<String> saveCsvFile(String fileName, String csv) async {
  final bytes = utf8.encode('﻿$csv');
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'text/csv;charset=utf-8'));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  a.click();
  web.URL.revokeObjectURL(url);
  return 'your browser downloads ($fileName)';
}
