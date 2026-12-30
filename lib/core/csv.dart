/// SMB CSV text and the one-sheet Excel workbook made from it.
library;

import 'dart:convert';
import 'dart:typed_data';

/// SMB CSV export columns (`export.service.js` CSV_HEADERS).
abstract final class SmbCsv {
  static const headers = [
    '類型',
    '記帳時間',
    '交易帳戶',
    '交易帳本',
    '貨幣符號',
    '交易金額',
    '當期帳戶餘額',
    '一級分類',
    '二級分類',
    '備註',
    '附加項目',
    '退款&轉銷',
    '收回',
    '歸還',
    '匯率',
  ];

  static String escape(String value) {
    var v = value;
    // Keep spreadsheet programs from running a note as a formula.
    if (v.isNotEmpty && '=+@\t\r'.contains(v[0])) v = "'$v";
    return RegExp('[,"\n\r]').hasMatch(v) ? '"${v.replaceAll('"', '""')}"' : v;
  }

  /// Splits CSV text into rows, honouring quotes and line breaks inside quotes.
  static List<List<String>> parse(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    final chars = text.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n');
    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      if (!(row.length == 1 && row[0].isEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < chars.length; i++) {
      final c = chars[i];
      if (quoted) {
        if (c != '"') {
          field.write(c);
        } else if (i + 1 < chars.length && chars[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == ',') {
        endField();
      } else if (c == '\n' || c == '\r') {
        endField();
        endRow();
      } else {
        field.write(c);
      }
    }
    endField();
    endRow();
    return rows;
  }
}

/// A one-sheet workbook: the XML parts in an uncompressed zip.
abstract final class Xlsx {
  static Uint8List workbook(List<List<String>> rows) {
    String escape(String t) => t.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    String column(int c) =>
        c < 26 ? String.fromCharCode(65 + c) : column(c ~/ 26 - 1) + String.fromCharCode(65 + c % 26);
    final sheet = StringBuffer();
    for (var r = 0; r < rows.length; r++) {
      sheet.write('<row r="${r + 1}">');
      for (var c = 0; c < rows[r].length; c++) {
        final value = rows[r][c], ref = '${column(c)}${r + 1}';
        final number = double.tryParse(value);
        if (r > 0 && number != null && number.isFinite) {
          sheet.write('<c r="$ref"><v>$value</v></c>');
        } else {
          sheet.write('<c r="$ref" t="inlineStr"><is><t xml:space="preserve">${escape(value)}</t></is></c>');
        }
      }
      sheet.write('</row>');
    }
    const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
    const package = 'http://schemas.openxmlformats.org/package/2006';
    const office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
    return _zip([
      (
        '[Content_Types].xml',
        '$head<Types xmlns="$package/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="$type.worksheet+xml"/></Types>',
      ),
      (
        '_rels/.rels',
        '$head<Relationships xmlns="$package/relationships"><Relationship Id="rId1" Type="$office/officeDocument" Target="xl/workbook.xml"/></Relationships>',
      ),
      (
        'xl/workbook.xml',
        '$head<workbook xmlns="$main" xmlns:r="$office"><sheets><sheet name="StrawMB" sheetId="1" r:id="rId1"/></sheets></workbook>',
      ),
      (
        'xl/_rels/workbook.xml.rels',
        '$head<Relationships xmlns="$package/relationships"><Relationship Id="rId1" Type="$office/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
      ),
      ('xl/worksheets/sheet1.xml', '$head<worksheet xmlns="$main"><sheetData>$sheet</sheetData></worksheet>'),
    ]);
  }

  static int crc32(List<int> data) {
    var crc = 0xFFFFFFFF;
    for (final byte in data) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
      }
    }
    return crc ^ 0xFFFFFFFF;
  }

  static Uint8List _zip(List<(String, String)> files) {
    final out = <int>[], directory = <int>[];
    void put(List<int> data, int value, int bytes) {
      for (var i = 0; i < bytes; i++) {
        data.add((value >> (8 * i)) & 0xFF);
      }
    }

    for (final (name, text) in files) {
      final body = utf8.encode(text), path = utf8.encode(name);
      final crc = crc32(body), offset = out.length;
      // version, flags (UTF-8), method (stored), time, date, crc, sizes, name length, extra length
      final common = <int>[];
      for (final (value, size) in [
        (20, 2),
        (0x800, 2),
        (0, 2),
        (0, 2),
        (0x21, 2),
        (crc, 4),
        (body.length, 4),
        (body.length, 4),
        (path.length, 2),
        (0, 2),
      ]) {
        put(common, value, size);
      }
      put(out, 0x04034B50, 4);
      out
        ..addAll(common)
        ..addAll(path)
        ..addAll(body);
      put(directory, 0x02014B50, 4);
      put(directory, 20, 2);
      directory.addAll(common);
      for (final (value, size) in [(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)]) {
        put(directory, value, size);
      }
      directory.addAll(path);
    }
    final start = out.length;
    out.addAll(directory);
    put(out, 0x06054B50, 4);
    for (final (value, size) in [
      (0, 2),
      (0, 2),
      (files.length, 2),
      (files.length, 2),
      (directory.length, 4),
      (start, 4),
      (0, 2),
    ]) {
      put(out, value, size);
    }
    return Uint8List.fromList(out);
  }
}
