import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';
import 'package:xml/xml.dart';

import '../decimal_text.dart';

/// 내보낼 셀. Swift `SheetCell` 이식.
sealed class SheetCell {
  const SheetCell();

  const factory SheetCell.text(String value) = SheetText;
  const factory SheetCell.number(Decimal value) = SheetNumber;
  static const SheetCell empty = SheetEmpty();

  /// CSV·미리보기용 문자열.
  String get plainText => switch (this) {
        SheetText(:final value) => value,
        SheetNumber(:final value) => DecimalText.encode(value),
        SheetEmpty() => '',
      };
}

final class SheetText extends SheetCell {
  const SheetText(this.value);

  final String value;

  @override
  bool operator ==(Object other) => other is SheetText && other.value == value;

  @override
  int get hashCode => Object.hash('text', value);

  @override
  String toString() => 'SheetCell.text($value)';
}

final class SheetNumber extends SheetCell {
  const SheetNumber(this.value);

  final Decimal value;

  @override
  bool operator ==(Object other) => other is SheetNumber && other.value == value;

  @override
  int get hashCode => Object.hash('number', value);

  @override
  String toString() => 'SheetCell.number($value)';
}

final class SheetEmpty extends SheetCell {
  const SheetEmpty();

  @override
  bool operator ==(Object other) => other is SheetEmpty;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'SheetCell.empty';
}

class SheetData {
  SheetData({required this.name, required this.rows, this.hasHeader = true});

  String name;
  List<List<SheetCell>> rows;

  /// 첫 행을 굵게 하고 고정한다.
  bool hasHeader;
}

/// 읽어 온 시트. 셀 값은 모두 문자열(날짜 셀은 엑셀 일련번호 문자열로 온다).
class ReadSheet {
  const ReadSheet({required this.name, required this.rows});

  final String name;
  final List<List<String>> rows;
}

enum XLSXErrorKind {
  /// zip 파일이 아니다.
  notZip,

  /// 지원하지 않는 형식(너무 큰 항목 등).
  unsupported,

  /// zip 내용이 깨졌다.
  corrupt,
  missingPart,
  unreadableXML,
}

/// Swift `XLSXError`(+ zip 단계 오류 `ZipError`) 이식.
class XLSXError implements Exception {
  const XLSXError(this.kind, [this.detail = '']);

  const XLSXError.missingPart(String part) : this(XLSXErrorKind.missingPart, part);
  const XLSXError.unreadableXML(String part) : this(XLSXErrorKind.unreadableXML, part);
  static const notZip = XLSXError(XLSXErrorKind.notZip);

  final XLSXErrorKind kind;
  final String detail;

  @override
  bool operator ==(Object other) => other is XLSXError && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);

  @override
  String toString() => 'XLSXError.${kind.name}($detail)';
}

// MARK: - 쓰기

abstract final class XLSXWriter {
  static Uint8List write(List<SheetData> sheets) {
    final archive = Archive();
    void add(String name, String text) => archive.addFile(ArchiveFile.bytes(name, utf8.encode(text)));
    final indices = List<int>.generate(sheets.length, (i) => i);

    add('[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '${indices.map((i) => '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join()}'
        '</Types>');
    add('_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>');
    add('xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        '${indices.map((i) => '<sheet name="${escape(sheetName(sheets[i].name, i))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>').join()}'
        '</sheets></workbook>');
    add('xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${indices.map((i) => '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>').join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>');
    add('xl/styles.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        '</styleSheet>');
    for (final index in indices) {
      add('xl/worksheets/sheet${index + 1}.xml', _sheetXML(sheets[index]));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  static String _sheetXML(SheetData sheet) {
    final xml = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    if (sheet.hasHeader) {
      xml.write('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>');
    }
    xml.write('<sheetData>');
    for (var r = 0; r < sheet.rows.length; r++) {
      final row = sheet.rows[r];
      xml.write('<row r="${r + 1}">');
      final style = sheet.hasHeader && r == 0 ? ' s="1"' : '';
      for (var c = 0; c < row.length; c++) {
        final ref = '${XLSXColumn.letters(c)}${r + 1}';
        switch (row[c]) {
          case SheetText(:final value):
            xml.write('<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">${escape(value)}</t></is></c>');
          case SheetNumber(:final value):
            xml.write('<c r="$ref"$style><v>${DecimalText.encode(value)}</v></c>');
          case SheetEmpty():
            continue;
        }
      }
      xml.write('</row>');
    }
    xml.write('</sheetData></worksheet>');
    return xml.toString();
  }

  static String sheetName(String name, int index) {
    final kept = name.runes.where((r) => !r'[]:*?/\'.runes.contains(r)).take(31);
    final cleaned = String.fromCharCodes(kept);
    return cleaned.isEmpty ? 'Sheet${index + 1}' : cleaned;
  }

  static String escape(String text) {
    final out = StringBuffer();
    for (final scalar in text.runes) {
      switch (scalar) {
        case 0x26:
          out.write('&amp;');
        case 0x3C:
          out.write('&lt;');
        case 0x3E:
          out.write('&gt;');
        case 0x22:
          out.write('&quot;');
        case 0x09 || 0x0A || 0x0D:
          out.writeCharCode(scalar);
        default:
          // XML 1.0에서 허용하지 않는 제어 문자는 버린다.
          if (scalar >= 0x20) out.writeCharCode(scalar);
      }
    }
    return out.toString();
  }
}

abstract final class XLSXColumn {
  /// 0 → "A", 26 → "AA".
  static String letters(int index) {
    var n = index + 1;
    var result = '';
    while (n > 0) {
      final r = (n - 1) % 26;
      result = String.fromCharCode(65 + r) + result;
      n = (n - 1) ~/ 26;
    }
    return result;
  }

  /// "AB12" → 27 (0부터).
  static int? indexOfReference(String ref) {
    var n = 0;
    var sawLetter = false;
    for (final ch in ref.toUpperCase().codeUnits) {
      if (ch < 0x41 || ch > 0x5A) break;
      n = n * 26 + (ch - 64);
      sawLetter = true;
    }
    return sawLetter ? n - 1 : null;
  }
}

// MARK: - 읽기

abstract final class XLSXReader {
  /// 압축 폭탄 방지: 항목 하나의 최대 크기.
  static const maxEntrySize = 200 * 1024 * 1024;

  static List<ReadSheet> read(List<int> data) {
    if (!_hasEndOfCentralDirectory(data)) throw XLSXError.notZip;
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(data);
    } catch (_) {
      throw XLSXError.notZip;
    }

    Uint8List? part(String name) {
      final file = zip.findFile(name);
      if (file == null || !file.isFile) return null;
      if (file.size > maxEntrySize) throw const XLSXError(XLSXErrorKind.unsupported, 'too large');
      try {
        return file.readBytes() ?? Uint8List(0);
      } catch (_) {
        throw const XLSXError(XLSXErrorKind.corrupt, 'data');
      }
    }

    final rootRelsData = part('_rels/.rels');
    final rootRels = rootRelsData == null ? <String, _Relationship>{} : _parseRelationships(rootRelsData);
    final officeDoc = rootRels.values.where((r) => r.type.endsWith('/officeDocument')).firstOrNull;
    final workbookPath = officeDoc == null ? 'xl/workbook.xml' : _normalize(officeDoc.target, '');
    final workbookDir = _deletingLastPathComponent(workbookPath);

    final workbookData = part(workbookPath);
    if (workbookData == null) throw XLSXError.missingPart(workbookPath);
    final sheetRefs = _parseWorkbook(workbookData);
    final relsPath = '$workbookDir/_rels/${_lastPathComponent(workbookPath)}.rels';
    final relsData = part(relsPath);
    final rels = relsData == null ? <String, _Relationship>{} : _parseRelationships(relsData);

    var sharedStrings = <String>[];
    final sharedRel = rels.values.where((r) => r.type.endsWith('/sharedStrings')).firstOrNull;
    final sharedPath = sharedRel == null ? '$workbookDir/sharedStrings.xml' : _normalize(sharedRel.target, workbookDir);
    final shared = part(sharedPath);
    if (shared != null) sharedStrings = _parseSharedStrings(shared);

    final result = <ReadSheet>[];
    for (final ref in sheetRefs) {
      final rel = rels[ref.relationshipID];
      if (rel == null) continue;
      final sheetData = part(_normalize(rel.target, workbookDir));
      if (sheetData == null) continue;
      result.add(ReadSheet(name: ref.name, rows: _parseSheet(sheetData, sharedStrings)));
    }
    return result;
  }

  /// zip 끝부분의 중앙 디렉터리 끝(EOCD) 서명을 찾는다. package:archive는 zip이 아니어도
  /// 빈 묶음을 돌려주는 경우가 있어서 Swift ZipReader처럼 먼저 확인한다.
  static bool _hasEndOfCentralDirectory(List<int> b) {
    if (b.length < 22) return false;
    final lowest = b.length - 22 - 65535 < 0 ? 0 : b.length - 22 - 65535;
    for (var p = b.length - 22; p >= lowest; p--) {
      if (b[p] == 0x50 && b[p + 1] == 0x4B && b[p + 2] == 0x05 && b[p + 3] == 0x06) return true;
    }
    return false;
  }

  static String _normalize(String target, String dir) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = dir.split('/').where((p) => p.isNotEmpty).toList();
    for (final part in target.split('/').where((p) => p.isNotEmpty)) {
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (part != '.') {
        parts.add(part);
      }
    }
    return parts.join('/');
  }

  /// NSString.deletingLastPathComponent 와 같게: "xl/workbook.xml" → "xl", "workbook.xml" → "".
  static String _deletingLastPathComponent(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  static String _lastPathComponent(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? path : path.substring(i + 1);
  }
}

class _Relationship {
  const _Relationship(this.target, this.type);

  final String target;
  final String type;
}

class _SheetRef {
  const _SheetRef(this.name, this.relationshipID);

  final String name;
  final String relationshipID;
}

/// SAX 파서(Swift XMLParser)처럼 문서 순서대로 시작·글자·끝 이벤트를 보낸다.
void _run(
  Uint8List data,
  String part, {
  void Function(String name, Map<String, String> attributes)? onStart,
  void Function(String text)? onText,
  void Function(String name)? onEnd,
}) {
  final XmlDocument document;
  try {
    var text = utf8.decode(data);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    document = XmlDocument.parse(text);
  } catch (_) {
    throw XLSXError.unreadableXML(part);
  }
  void walk(XmlNode node) {
    if (node is XmlElement) {
      final name = node.name.local;
      onStart?.call(name, {for (final a in node.attributes) a.name.qualified: a.value});
      for (final child in node.children) {
        walk(child);
      }
      onEnd?.call(name);
    } else if (node is XmlText || node is XmlCDATA) {
      onText?.call(node.value ?? '');
    }
  }

  for (final child in document.children) {
    walk(child);
  }
}

Map<String, _Relationship> _parseRelationships(Uint8List data) {
  final result = <String, _Relationship>{};
  _run(data, 'rels', onStart: (name, attributes) {
    final id = attributes['Id'], target = attributes['Target'];
    if (name != 'Relationship' || id == null || target == null) return;
    result[id] = _Relationship(target, attributes['Type'] ?? '');
  });
  return result;
}

List<_SheetRef> _parseWorkbook(Uint8List data) {
  final sheets = <_SheetRef>[];
  _run(data, 'workbook', onStart: (name, attributes) {
    if (name != 'sheet') return;
    final id = attributes.entries.where((e) => e.key == 'r:id' || e.key.endsWith(':id')).firstOrNull?.value;
    if (id == null) return;
    sheets.add(_SheetRef(attributes['name'] ?? '', id));
  });
  return sheets;
}

List<String> _parseSharedStrings(Uint8List data) {
  final strings = <String>[];
  var current = StringBuffer();
  var inText = false;
  var phoneticDepth = 0;
  _run(
    data,
    'sharedStrings',
    onStart: (name, _) {
      switch (name) {
        case 'si':
          current = StringBuffer();
        case 't':
          inText = true;
        case 'rPh':
          phoneticDepth += 1; // 일본어 후리가나 등 발음 표기는 건너뛴다
      }
    },
    onText: (text) {
      if (inText && phoneticDepth == 0) current.write(text);
    },
    onEnd: (name) {
      switch (name) {
        case 'si':
          strings.add(current.toString());
        case 't':
          inText = false;
        case 'rPh':
          phoneticDepth -= 1;
      }
    },
  );
  return strings;
}

List<List<String>> _parseSheet(Uint8List data, List<String> sharedStrings) {
  final cells = <int, Map<int, String>>{};
  var rowIndex = -1;
  var columnIndex = -1;
  var cellType = '';
  var value = StringBuffer();
  var capturing = false;

  _run(
    data,
    'worksheet',
    onStart: (name, attributes) {
      switch (name) {
        case 'row':
          final r = int.tryParse(attributes['r'] ?? '');
          rowIndex = r != null ? r - 1 : rowIndex + 1;
          columnIndex = -1;
        case 'c':
          final ref = attributes['r'];
          columnIndex = (ref == null ? null : XLSXColumn.indexOfReference(ref)) ?? columnIndex + 1;
          cellType = attributes['t'] ?? 'n';
          value = StringBuffer();
        case 'v' || 't':
          capturing = true;
      }
    },
    onText: (text) {
      if (capturing) value.write(text);
    },
    onEnd: (name) {
      switch (name) {
        case 'v' || 't':
          capturing = false;
        case 'c':
          final raw = value.toString();
          final String resolved;
          switch (cellType) {
            case 's':
              final i = int.tryParse(raw);
              resolved = i != null && i >= 0 && i < sharedStrings.length ? sharedStrings[i] : '';
            case 'b':
              resolved = raw == '1' ? 'TRUE' : 'FALSE';
            default:
              resolved = raw;
          }
          if (resolved.isNotEmpty && rowIndex >= 0 && columnIndex >= 0) {
            cells.putIfAbsent(rowIndex, () => {})[columnIndex] = resolved;
          }
      }
    },
  );

  if (cells.isEmpty) return [];
  final lastRow = cells.keys.reduce((a, b) => a > b ? a : b);
  return List.generate(lastRow + 1, (r) {
    final row = cells[r];
    if (row == null || row.isEmpty) return <String>[];
    final lastColumn = row.keys.reduce((a, b) => a > b ? a : b);
    return List.generate(lastColumn + 1, (c) => row[c] ?? '');
  });
}
