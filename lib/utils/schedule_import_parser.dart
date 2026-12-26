import 'package:qr_attendly/models/ScheduleSession.dart';

class ScheduleImportResult {
  final List<ScheduleSession> sessions;
  final List<String> errors;

  const ScheduleImportResult({required this.sessions, required this.errors});

  bool get hasErrors => errors.isNotEmpty;
}

/// Parses a timetable copied from the school portal: either plain text
/// copied from the printed timetable page / PDF ("In thời khóa biểu"),
/// an HTML table, or CSV/TSV rows from Excel. Each output row is one session.
class ScheduleImportParser {
  static ScheduleImportResult parse(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      return const ScheduleImportResult(
        sessions: [],
        errors: ['Nội dung trống / Input is empty'],
      );
    }
    if (RegExp(r'<table', caseSensitive: false).hasMatch(text)) {
      return _parseHtml(text);
    }
    // Printed timetable text (copy from the print page or PDF): cells may be
    // split across lines/tabs, so it is matched by weekday + period + room.
    if (_looksLikePrintedTimetable(text)) {
      final printed = _parsePrintedText(text);
      if (printed.sessions.isNotEmpty) return printed;
      final delimited = _parseDelimited(text);
      if (delimited.sessions.isNotEmpty) return delimited;
      return printed;
    }
    return _parseDelimited(text);
  }

  static bool _looksLikePrintedTimetable(String text) {
    final lower = text.toLowerCase();
    final hasDay = RegExp(
      r'(?:thứ\s*(?:hai|ba|tư|năm|sáu|bảy|[2-8])|chủ\s*nhật)',
    ).hasMatch(lower);
    final hasClockPeriod = RegExp(
      r'\d{1,2}\s*\(\s*\d{1,2}\s*[gh:]\s*\d{2}',
    ).hasMatch(lower);
    return hasDay && hasClockPeriod;
  }

  // ---------------------------------------------------------------------------
  // Printed timetable text (copy from the print page / PDF)
  // ---------------------------------------------------------------------------

  static ScheduleImportResult _parsePrintedText(String raw) {
    // Drop URLs, page numbers ("1/3") and collapse every whitespace/newline
    // so fragmented cells ("Thứ\nHai", "1\n(07g00)-\n>2\n(08g40)") join up.
    final text = raw
        .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'(?:^|\s)\d{1,2}\s*/\s*\d{1,2}(?=\s|$)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) {
      return const ScheduleImportResult(
        sessions: [],
        errors: ['Nội dung trống / Input is empty'],
      );
    }
    final lower = text.toLowerCase();

    // One session = weekday + "start (07g00) -> end (08g40)" + optional room.
    final anchor = RegExp(
      r'(?:^|\s)((?:thứ\s*(?:hai|ba|tư|năm|sáu|bảy|[2-8])|chủ\s*nhật|cn))\s+'
      r'(\d{1,2})\s*\(\s*\d{1,2}\s*[gh:]\s*\d{2}\s*\)\s*'
      r'(?:-\s*>|->|→|-|–|—|đến)\s*>?\s*'
      r'(\d{1,2})\s*\(\s*\d{1,2}\s*[gh:]\s*\d{2}\s*\)'
      r'(?:\s+((?=[^\s]*\d)(?=[^\s]*[a-z])[a-z0-9][a-z0-9._/-]{0,19})(?=\s|$))?',
    );

    final matches = anchor.allMatches(lower).toList();
    if (matches.isEmpty) {
      return const ScheduleImportResult(
        sessions: [],
        errors: [
          'Không tìm thấy buổi học trong nội dung đã dán (cần có Thứ và Tiết kèm giờ, ví dụ: Thứ Hai 1 (07g00)->2 (08g40)) / No sessions found in the pasted text',
        ],
      );
    }

    final sessions = <ScheduleSession>[];
    final errors = <String>[];
    final usedIds = <String>{};
    var lastCourse = <String, String>{};
    var lastWeeks = <String, String>{'tuan': '1-19', 'tuanChanLe': 'all'};
    var prevEnd = 0;
    var index = 0;

    final weekRe = RegExp(
      r'^\s*(\d{1,2})\s*(?:-|–|—|→|đến)\s*(\d{1,2})'
      r'\s*(?:\(?\s*(lẻ|chẵn|odd|even)\s*\)?)?',
    );

    for (final m in matches) {
      index++;
      final prefix = text.substring(prevEnd, m.start);
      prevEnd = m.end;

      final course = _parsePrintedCourse(prefix);
      if (course.isNotEmpty) {
        lastCourse = course;
      }

      final dayText = m.group(1) ?? '';
      final roomGroup = m.group(4);
      final room = roomGroup != null
          ? text.substring(m.end - roomGroup.length, m.end)
          : '';

      final weekM = weekRe.firstMatch(lower.substring(m.end));
      String weeks;
      String parity;
      if (weekM != null) {
        weeks = '${weekM.group(1)}-${weekM.group(2)}';
        parity = weekM.group(3) ?? 'all';
        lastWeeks = {'tuan': weeks, 'tuanChanLe': parity};
      } else {
        weeks = lastWeeks['tuan']!;
        parity = lastWeeks['tuanChanLe']!;
      }

      final map = <String, String>{
        ...lastCourse,
        'thu': dayText,
        'tietBatDau': m.group(2) ?? '',
        'tietKetThuc': m.group(3) ?? '',
        'phongHoc': room,
        'tuan': weeks,
        'tuanChanLe': parity,
      };

      final parsed = _buildSession(map, index, usedIds, errors);
      if (parsed != null) sessions.add(parsed);
    }

    return ScheduleImportResult(sessions: sessions, errors: errors);
  }

  /// Reads the course block printed before a session row:
  /// "1 261105032805- Kiến trúc hướng dịch vụ ThS.Võ Thị Mỹ 2 CNTT46D (Công nghệ...)"
  static Map<String, String> _parsePrintedCourse(String prefix) {
    final codeM = RegExp(r'(\d{8,14})\s*[-–—]\s*').firstMatch(prefix);
    if (codeM == null) return const {};

    final maLHP = codeM.group(1)!;
    final rest = prefix.substring(codeM.end).trim();
    if (rest.isEmpty) return const {};

    // STC + class code at the end: "2 CNTT46D (Công nghệ thông tin 46D)"
    final tailRe = RegExp(
      r'(\d{1,2})\s+([A-Z]{2,10}\d{2,4}[A-Z0-9]*)\s*(?:\(([^)]*)\))?\s*$',
    );
    final tailM = tailRe.firstMatch(rest);
    var stc = '';
    var maLop = '';
    var head = rest;
    if (tailM != null) {
      stc = tailM.group(1)!;
      maLop = tailM.group(2)!;
      head = rest.substring(0, tailM.start).trim();
    }

    // Lecturer starts with an academic title: ThS., TS., PGS.TS., ...
    final titleRe = RegExp(
      r'(?:^|\s)(pgs\s*\.?\s*ts|pgs|gs\s*\.?\s*ts|gs|ts|ths|th\s*\.\s*s|ks|cn)(?:\s*\.\s*|\s+)(?=\S)',
    );
    final titleM = titleRe.firstMatch(head.toLowerCase());
    String tenMon;
    var giangVien = '';
    if (titleM != null) {
      var titleStart = titleM.start;
      if (titleStart < head.length && head[titleStart] == ' ') titleStart++;
      tenMon = head.substring(0, titleStart).trim();
      giangVien = head.substring(titleStart).trim();
    } else {
      tenMon = head;
    }

    if (maLHP.isEmpty && tenMon.isEmpty) return const {};
    return {
      'maLHP': maLHP,
      'tenMon': tenMon,
      'giangVien': giangVien,
      'stc': stc,
      'maLop': maLop,
    };
  }

  // ---------------------------------------------------------------------------
  // Delimited text (CSV / TSV / Excel copy-paste)
  // ---------------------------------------------------------------------------

  static ScheduleImportResult _parseDelimited(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        // Keep leading tabs: they mark empty cells of merged rows.
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return const ScheduleImportResult(sessions: [], errors: ['No rows found']);
    }

    final delimiter = lines.first.contains('\t')
        ? '\t'
        : (lines.first.contains(';') ? ';' : ',');

    final firstCells = _splitDelimitedLine(lines.first, delimiter);
    final headerMap = _mapHeaders(firstCells);

    final bool hasHeader = headerMap.length >= 3;
    final rows = hasHeader ? lines.skip(1) : lines;

    final sessions = <ScheduleSession>[];
    final errors = <String>[];
    final usedIds = <String>{};
    // Carry-forward values for merged cells (course info printed only once).
    const carryFields = {
      'maLHP',
      'tenMon',
      'giangVien',
      'stc',
      'maLop',
      'nhom',
      'hocKy',
      'namHoc',
    };
    final lastValues = <String, String>{};

    var rowNumber = hasHeader ? 1 : 0;
    for (final line in rows) {
      rowNumber++;
      final cells = _splitDelimitedLine(line, delimiter);
      if (cells.every((c) => c.trim().isEmpty)) continue;

      final map = <String, String>{};
      if (hasHeader) {
        headerMap.forEach((index, field) {
          if (index < cells.length) {
            final key = field == 'maLHP_tenMon' ? 'maLHP' : field;
            map[key] = cells[index].trim();
          }
        });
      } else {
        const defaultOrder = [
          'maLHP',
          'tenMon',
          'giangVien',
          'stc',
          'maLop',
          'thu',
          'tietBatDau',
          'tietKetThuc',
          'phongHoc',
          'tuanBatDau',
          'tuanKetThuc',
          'tuanChanLe',
        ];
        for (var i = 0; i < defaultOrder.length && i < cells.length; i++) {
          map[defaultOrder[i]] = cells[i].trim();
        }
        if (cells.length < 8) {
          errors.add(
            'Dòng $rowNumber: cần ít nhất 8 cột (maLHP, tenMon, giangVien, stc, maLop, thu, tietBatDau, tietKetThuc, phongHoc)',
          );
          continue;
        }
      }
      for (final field in carryFields) {
        final value = (map[field] ?? '').trim();
        if (value.isEmpty) {
          final carried = lastValues[field];
          if (carried != null) map[field] = carried;
        } else {
          lastValues[field] = value;
        }
      }

      final parsed = _buildSession(map, rowNumber, usedIds, errors);
      if (parsed != null) sessions.add(parsed);
    }

    return ScheduleImportResult(sessions: sessions, errors: errors);
  }

  static List<String> _splitDelimitedLine(String line, String delimiter) {
    if (delimiter == '\t') return line.split('\t');
    final result = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delimiter && !inQuotes) {
        result.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
    result.add(buffer.toString());
    return result;
  }

  // ---------------------------------------------------------------------------
  // HTML table (copy/paste from the school portal print page)
  // ---------------------------------------------------------------------------

  static ScheduleImportResult _parseHtml(String html) {
    final rows = RegExp(
      r'<tr[^>]*>([\s\S]*?)</tr>',
      caseSensitive: false,
    ).allMatches(html).toList();

    if (rows.isEmpty) {
      return const ScheduleImportResult(
        sessions: [],
        errors: ['Không tìm thấy bảng HTML / No HTML table rows found'],
      );
    }

    final parsedRows = <List<String>>[];
    for (final row in rows) {
      final cells = RegExp(
        r'<t[dh][^>]*>([\s\S]*?)</t[dh]>',
        caseSensitive: false,
      ).allMatches(row.group(1) ?? '').map((m) => _cleanCell(m.group(1) ?? '')).toList();
      if (cells.isNotEmpty) parsedRows.add(cells);
    }

    // Find the header row: must mention both "thứ" and "tiết".
    int headerIndex = -1;
    Map<int, String> headerMap = {};
    for (var i = 0; i < parsedRows.length; i++) {
      final normalized = parsedRows[i].map(_normalize).toList();
      final hasDay = normalized.any((h) => h.contains('thu'));
      final hasPeriod = normalized.any((h) => h.contains('tiet'));
      if (hasDay && hasPeriod) {
        headerIndex = i;
        headerMap = _mapHeaders(parsedRows[i]);
        break;
      }
    }
    if (headerIndex == -1) {
      return const ScheduleImportResult(
        sessions: [],
        errors: [
          'Không tìm thấy dòng tiêu đề (cần có cột Thứ và Tiết) / Header row not found',
        ],
      );
    }

    final sessions = <ScheduleSession>[];
    final errors = <String>[];
    final usedIds = <String>{};

    // Carry-forward values for merged cells (subject, lecturer, class...).
    final carryFields = {
      'maLHP',
      'tenMon',
      'giangVien',
      'stc',
      'maLop',
      'nhom',
      'hocKy',
      'namHoc',
    };
    final lastValues = <String, String>{};

    for (var r = headerIndex + 1; r < parsedRows.length; r++) {
      final cells = parsedRows[r];
      final map = <String, String>{};

      headerMap.forEach((index, field) {
        final key = field == 'maLHP_tenMon' ? 'maLHP' : field;
        var value = index < cells.length ? cells[index].trim() : '';
        if (value.isEmpty && carryFields.contains(key)) {
          value = lastValues[key] ?? '';
        } else if (value.isNotEmpty && carryFields.contains(key)) {
          lastValues[key] = value;
        }
        map[key] = value;
      });

      // Skip empty/footer rows.
      if ((map['maLHP'] ?? '').isEmpty && (map['tenMon'] ?? '').isEmpty) {
        continue;
      }

      final parsed = _buildSession(map, r + 1, usedIds, errors);
      if (parsed != null) sessions.add(parsed);
    }

    return ScheduleImportResult(sessions: sessions, errors: errors);
  }

  static String _cleanCell(String raw) {
    var text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    const entities = {
      '&nbsp;': ' ',
      '&amp;': '&',
      '&lt;': '<',
      '&gt;': '>',
      '&quot;': '"',
      '&#39;': "'",
    };
    entities.forEach((key, value) => text = text.replaceAll(key, value));
    text = text.replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.tryParse(m.group(1) ?? '') ?? 32),
    );
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // ---------------------------------------------------------------------------
  // Shared field parsing
  // ---------------------------------------------------------------------------

  static ScheduleSession? _buildSession(
    Map<String, String> map,
    int rowNumber,
    Set<String> usedIds,
    List<String> errors,
  ) {
    var maLHP = (map['maLHP'] ?? '').trim();
    var tenMon = (map['tenMon'] ?? '').trim();
    final giangVien = (map['giangVien'] ?? '').trim();
    final maLop = (map['maLop'] ?? '').trim();
    final nhom = (map['nhom'] ?? '').trim();
    final phongHoc = (map['phongHoc'] ?? '').trim();
    final stc = _parseInt(map['stc']) ?? 0;
    final hocKy = (map['hocKy'] ?? '').trim().isEmpty
        ? 'HK1'
        : (map['hocKy'] ?? '').trim();
    final namHoc = (map['namHoc'] ?? '').trim().isEmpty
        ? '2026-2027'
        : (map['namHoc'] ?? '').trim();

    // Portal prints "261105032805- Kiến trúc hướng dịch vụ" in one cell.
    if (tenMon.isEmpty && maLHP.contains('-')) {
      final idx = maLHP.indexOf('-');
      tenMon = maLHP.substring(idx + 1).trim();
      maLHP = maLHP.substring(0, idx).trim();
    }

    final thu = _parseWeekday(map['thu'] ?? '');
    final range = _parsePeriodRange(
      map['tietBatDau'],
      map['tietKetThuc'],
      map['tiet'] ?? '',
    );

    final rowErrors = <String>[];
    if (maLHP.isEmpty) rowErrors.add('thiếu mã LHP');
    if (tenMon.isEmpty) rowErrors.add('thiếu tên môn');
    if (thu == null) rowErrors.add('Thứ không hợp lệ ("${map['thu'] ?? ''}")');
    if (range == null) {
      rowErrors.add('Tiết không hợp lệ ("${map['tiet'] ?? ''}")');
    }
    if (rowErrors.isNotEmpty) {
      errors.add('Dòng $rowNumber: ${rowErrors.join(', ')}');
      return null;
    }

    final start = range!.$1;
    final end = range.$2;

    // Week range: "tuan" can be "1-19", "1" (from week 1 to end), or separate fields.
    int tuanBatDau = _parseInt(map['tuanBatDau']) ?? 1;
    int tuanKetThuc = _parseInt(map['tuanKetThuc']) ?? 19;
    final tuanRaw = (map['tuan'] ?? '').trim();
    if (tuanRaw.isNotEmpty) {
      final m = RegExp(r'(\d+)\s*(?:-|–|—|->|→|đến)\s*(\d+)').firstMatch(tuanRaw);
      if (m != null) {
        tuanBatDau = int.parse(m.group(1)!);
        tuanKetThuc = int.parse(m.group(2)!);
      } else {
        final single = _parseInt(tuanRaw);
        if (single != null) {
          tuanBatDau = single;
          tuanKetThuc = 19;
        }
      }
    }
    tuanBatDau = tuanBatDau.clamp(1, 19);
    tuanKetThuc = tuanKetThuc.clamp(tuanBatDau, 19);

    final chanLe = _parseParity(map['tuanChanLe'] ?? '');

    final baseId = _sanitizeId(
      '${maLop.isEmpty ? 'nolop' : maLop}_${maLHP}_${thu}_${start}_$end',
    );
    var id = baseId;
    var suffix = 2;
    while (usedIds.contains(id)) {
      id = '${baseId}_$suffix';
      suffix++;
    }
    usedIds.add(id);

    return ScheduleSession(
      id: id,
      maLHP: maLHP,
      tenMon: tenMon,
      maLop: maLop,
      nhom: nhom,
      thu: thu!,
      tietBatDau: start,
      tietKetThuc: end,
      phongHoc: phongHoc,
      giangVien: giangVien,
      stc: stc,
      tuanBatDau: tuanBatDau,
      tuanKetThuc: tuanKetThuc,
      tuanChanLe: chanLe,
      hocKy: hocKy,
      namHoc: namHoc,
    );
  }

  static int? _parseInt(String? value) {
    if (value == null) return null;
    final m = RegExp(r'\d+').firstMatch(value.trim());
    return m == null ? null : int.tryParse(m.group(0)!);
  }

  static int? _parseWeekday(String raw) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty) return null;
    final direct = int.tryParse(value.replaceAll(RegExp(r'[^0-9]'), ''));
    if (direct != null) {
      if (direct >= 2 && direct <= 8) return direct;
      // "Thứ 2" typed as 2, but "Chủ nhật" as 1 is common too.
      if (direct == 1) return 8;
      return null;
    }
    if (value.contains('chủ nhật') || value == 'cn' || value.contains('chunhat')) {
      return 8;
    }
    final normalized = _normalize(value);
    if (normalized.contains('hai')) return 2;
    if (normalized.contains('ba')) return 3;
    if (normalized.contains('tu')) return 4;
    if (normalized.contains('nam')) return 5;
    if (normalized.contains('sau')) return 6;
    if (normalized.contains('bay')) return 7;
    if (normalized.contains('nhat')) return 8;
    return null;
  }

  /// Parses "3-5", "1 (07g00) ->2 (08g40)", "8" etc. into (start, end).
  static (int, int)? _parsePeriodRange(
    String? startRaw,
    String? endRaw,
    String rangeRaw,
  ) {
    final startDirect = _parseInt(startRaw);
    final endDirect = _parseInt(endRaw);
    if (startDirect != null && endDirect != null) {
      if (startDirect < 1 || endDirect > 12 || startDirect > endDirect) {
        return null;
      }
      return (startDirect, endDirect);
    }

    final text = rangeRaw.trim();
    if (text.isEmpty) return null;

    final first = RegExp(r'\d+').firstMatch(text);
    if (first == null) return null;
    final start = int.parse(first.group(0)!);

    int end = start;
    final arrow = RegExp(
      r'(?:->|→|–|—|-|đến)\s*\(?\s*(\d+)',
    ).allMatches(text).toList();
    if (arrow.isNotEmpty) {
      end = int.parse(arrow.last.group(1)!);
    } else {
      // "1 (07g00) 2 (08g40)" (no arrow) or a single period.
      final numbers = RegExp(r'\d+').allMatches(text).map((m) => m.group(0)!).toList();
      if (numbers.length >= 2) {
        final candidate = int.tryParse(numbers[1]);
        if (candidate != null && candidate <= 12) end = candidate;
      }
    }
    if (start < 1 || end > 12 || start > end) return null;
    return (start, end);
  }

  static String _parseParity(String raw) {
    final v = _normalize(raw);
    if (v.contains('odd') || v.contains('le')) return 'odd';
    if (v.contains('even') || v.contains('chan')) return 'even';
    return 'all';
  }

  static String _sanitizeId(String raw) {
    final id = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return id.isEmpty ? 'session' : id;
  }

  /// Maps a header row to canonical field names by column index.
  static Map<int, String> _mapHeaders(List<String> cells) {
    final map = <int, String>{};
    for (var i = 0; i < cells.length; i++) {
      final norm = _normalizeHeader(cells[i]);
      if (norm.isEmpty) continue;
      if (norm == 'stt' || norm == 'tt') continue;

      // Combined "Mã LHP/Tên LHP" column from the portal.
      if (norm.contains('malhp') && norm.contains('ten')) {
        map[i] = 'maLHP_tenMon';
        continue;
      }
      if (norm.contains('malhp') || norm == 'mahp' || norm.contains('mahocphan')) {
        map[i] = 'maLHP';
      } else if (norm.contains('tenmon') ||
          norm.contains('tenlhp') ||
          norm.contains('tenhocphan') ||
          norm.contains('tenlophocphan')) {
        map[i] = 'tenMon';
      } else if (norm.contains('giangvien') ||
          norm == 'gv' ||
          norm.contains('tengv')) {
        map[i] = 'giangVien';
      } else if (norm == 'stc' ||
          norm.contains('sotinchi') ||
          norm.contains('tinchi')) {
        map[i] = 'stc';
      } else if (norm.contains('malop') ||
          norm == 'lop' ||
          norm.contains('lophoc')) {
        map[i] = 'maLop';
      } else if (norm.contains('nhom')) {
        map[i] = 'nhom';
      } else if (norm == 'thu' ||
          norm.contains('thutrongtuan') ||
          norm == 'thu2') {
        map[i] = 'thu';
      } else if (norm.contains('tietbatdau')) {
        map[i] = 'tietBatDau';
      } else if (norm.contains('tietketthuc')) {
        map[i] = 'tietKetThuc';
      } else if (norm.contains('tiet')) {
        // Covers "Tiết", "Tiết học", "Tiết(giờ bắt đầu)" from the print page.
        map[i] = 'tiet';
      } else if (norm.contains('phonghoc') || norm == 'phong') {
        map[i] = 'phongHoc';
      } else if (norm.contains('tuanbatdau')) {
        map[i] = 'tuanBatDau';
      } else if (norm.contains('tuanketthuc')) {
        map[i] = 'tuanKetThuc';
      } else if (norm == 'tuan' ||
          norm.contains('tutuan') ||
          norm.contains('tuanhoc')) {
        map[i] = 'tuan';
      } else if (norm.contains('chanle') || norm.contains('lechan')) {
        map[i] = 'tuanChanLe';
      } else if (norm.contains('hocky') || norm == 'hk') {
        map[i] = 'hocKy';
      } else if (norm.contains('namhoc')) {
        map[i] = 'namHoc';
      }
    }
    return map;
  }

  /// Header normalisation: diacritics removed and all spaces/punctuation gone.
  static String _normalizeHeader(String raw) =>
      _normalize(raw).replaceAll(' ', '');

  /// Lowercase, strip Vietnamese diacritics and punctuation/spaces.
  static String _normalize(String raw) {
    var s = raw.toLowerCase().trim();
    const replacements = {
      'à': 'a', 'á': 'a', 'ả': 'a', 'ã': 'a', 'ạ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a',
      'è': 'e', 'é': 'e', 'ẻ': 'e', 'ẽ': 'e', 'ẹ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
      'ì': 'i', 'í': 'i', 'ỉ': 'i', 'ĩ': 'i', 'ị': 'i',
      'ò': 'o', 'ó': 'o', 'ỏ': 'o', 'õ': 'o', 'ọ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ở': 'o', 'ỡ': 'o', 'ợ': 'o',
      'ù': 'u', 'ú': 'u', 'ủ': 'u', 'ũ': 'u', 'ụ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỷ': 'y', 'ỹ': 'y', 'ỵ': 'y',
      'đ': 'd',
    };
    final buffer = StringBuffer();
    for (final ch in s.split('')) {
      buffer.write(replacements[ch] ?? ch);
    }
    s = buffer.toString();
    return s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }
}
