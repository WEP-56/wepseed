import 'dart:convert';
import 'package:crypto/crypto.dart';

String feedIdForUrl(String url) =>
    'f_${sha1.convert(utf8.encode(url)).toString().substring(0, 16)}';
String articleIdForGuid(String feedId, String guid) =>
    'a_${sha1.convert(utf8.encode('$feedId|$guid')).toString().substring(0, 20)}';
