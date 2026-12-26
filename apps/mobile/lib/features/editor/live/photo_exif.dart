import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 사진 파일 속 사진 정보(EXIF·XMP)를 찾고, 위치만 지우고, 저장본에 다시 넣는다.
///
/// - JPEG: APP1 `Exif\0\0` 조각 안의 TIFF.
/// - HEIC/HEIF(아이폰 기본): `meta` 상자의 `Exif` 항목(ISO/IEC 23008-12 · 14496-12 iinf/iloc).
/// - PNG: `eXIf` 조각 (PNG 3판 11.3.3.1.1). 조각마다 확인값(CRC)이 있어 고친 뒤 다시 적는다.
/// - WebP: `EXIF` 조각 (developers.google.com/speed/webp/docs/riff_container).
///
/// 위치 지우기는 **파일 크기를 바꾸지 않고 그 자리의 글자만 0·공백으로 덮는다** — 그림을 다시 굽지 않고
/// (원본 화질 그대로), HEIC 의 상자 위치표(iloc)도 그대로 맞는다.
class PhotoExif {
  new _();

  /// 사진 정보 TIFF 조각 [시작, 끝) (없으면 null).
  static (int, int)? tiffRange(Uint8List b) {
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) return _jpegTiff(b);
    if (_isHeif(b)) return _heifTiff(b);
    if (_isPng(b)) return _chunkTiff(b, _pngChunks(b), 'eXIf');
    if (_isWebp(b)) return _chunkTiff(b, _webpChunks(b), 'EXIF');
    return null;
  }

  /// 위치가 들어 있을 수 있는 자리를 다 찾아볼 수 있는 파일인가. false 면 [stripLocation] 이 '지울 게 없다'고 해도
  /// 믿을 수 없다 — 모르는 형식(TIFF·DNG …), 깨진 구조, 눌러 담은 사진 정보.
  static bool canStripLocation(Uint8List b) {
    try {
      final whole = switch (b) {
        _ when b.length > 4 && b[0] == 0xFF && b[1] == 0xD8 => _jpegWhole(b),
        _ when _isHeif(b) => _heifWhole(b),
        _ when _isPng(b) => _pngWhole(b),
        _ when _isWebp(b) => _webpChunks(b).fold(12, (_, c) => c.$3) >= b.length - 1,
        // 사진 정보 칸이 없는 형식.
        _ => _starts(b, 0, 'GIF8') || _starts(b, 0, 'BM'),
      };
      if (!whole) return false;
      final r = tiffRange(b);
      return r == null || _gpsReadable(b, r.$1, r.$2);
    } on Object {
      return false; // 상자·조각이 파일 밖을 가리킨다 (RangeError).
    }
  }

  /// 사진 정보 전체 (못 읽으면 null). 날짜·위치 읽기용.
  static img.ExifData? read(Uint8List b) {
    final r = tiffRange(b);
    if (r == null) return null;
    try {
      final input = img.InputBuffer(Uint8List.sublistView(b, r.$1, r.$2), bigEndian: true);
      return img.ExifData.fromInputBuffer(input);
    } on Object {
      return null;
    }
  }

  /// 위치(GPS) 묶음 (없으면 null).
  static img.IfdDirectory? gps(Uint8List b) {
    final exif = read(b);
    final dir = exif?.directories['ifd0']?.sub.directories['gps'];
    return dir == null || dir.isEmpty ? null : dir;
  }

  /// 내보낸 JPEG 에 사진 정보를 넣는다: [gps] 가 있으면 위치, [retouched] 면 보정 표기.
  /// 넣을 게 없거나 실패하면 [jpeg] 를 그대로 돌려준다 (저장은 막지 않는다).
  static Uint8List stamp(Uint8List jpeg, {img.IfdDirectory? gps, bool retouched = false}) {
    if (gps == null && !retouched) return jpeg;
    final exif = img.ExifData();
    if (retouched) {
      exif.imageIfd[0x010E] = img.IfdValueAscii(retouchedDescription); // ImageDescription
      exif.imageIfd[0x0131] = img.IfdValueAscii(software); // Software
    }
    if (gps != null) exif.imageIfd.sub['gps'] = gps.clone();
    return img.injectJpgExif(jpeg, exif) ?? jpeg;
  }

  /// 보정 표기 (사진 정보의 설명 칸, 화면 문구 아님).
  static const retouchedDescription = 'Retouched';

  /// 만든 앱 (사진 정보의 Software 칸).
  static const software = 'BeautyChange';

  /// [b] 에서 위치만 지운다 (제자리, 크기 그대로). 지운 게 있으면 true.
  /// EXIF 의 GPS 묶음 + XMP 의 `exif:GPS…` 값.
  static bool stripLocation(Uint8List b) {
    final r = tiffRange(b);
    final gps = r != null && _zeroGps(b, r.$1, r.$2);
    final changed = _blankXmpGps(b) || gps;
    if (changed && _isPng(b)) _pngFixCrc(b);
    return changed;
  }

  // ---- JPEG ----

  static (int, int)? _jpegTiff(Uint8List b) {
    var p = 2;
    while (p + 4 <= b.length) {
      if (b[p] != 0xFF) return null;
      final m = b[p + 1];
      if (m == 0xFF) {
        p++; // 채움 바이트
        continue;
      }
      if (m == 0xD9 || m == 0xDA) return null; // 끝·그림 시작 — 사진 정보는 그 앞에만
      if (m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        p += 2;
        continue;
      }
      final len = (b[p + 2] << 8) | b[p + 3];
      final start = p + 4;
      final end = p + 2 + len;
      if (len < 2 || end > b.length) return null;
      if (m == 0xE1 &&
          end - start > 6 &&
          b[start] == 0x45 && // E
          b[start + 1] == 0x78 && // x
          b[start + 2] == 0x69 && // i
          b[start + 3] == 0x66 && // f
          b[start + 4] == 0 &&
          b[start + 5] == 0) {
        return (start + 6, end);
      }
      p = end;
    }
    return null;
  }

  /// 조각을 하나씩 밟아 그림 시작(또는 끝)까지 갔나.
  static bool _jpegWhole(Uint8List b) {
    var p = 2;
    while (p + 4 <= b.length) {
      if (b[p] != 0xFF) return false;
      final m = b[p + 1];
      if (m == 0xDA || m == 0xD9) return true;
      if (m == 0xFF) {
        p++;
      } else if (m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        p += 2;
      } else {
        p += 2 + _u16(b, p + 2);
      }
    }
    return false;
  }

  // ---- PNG · WebP: (종류, 몸 시작, 몸 끝) 조각이 줄지어 있다 ----

  static bool _starts(Uint8List b, int at, String s) =>
      b.length >= at + s.length && String.fromCharCodes(b, at, at + s.length) == s;

  static bool _isPng(Uint8List b) => _starts(b, 0, '\x89PNG\r\n\x1a\n');
  static bool _isWebp(Uint8List b) => _starts(b, 0, 'RIFF') && _starts(b, 8, 'WEBP');

  /// 길이(4) · 종류(4) · 몸 · 확인값(4).
  static Iterable<(String, int, int)> _pngChunks(Uint8List b) sync* {
    var p = 8;
    while (p + 12 <= b.length) {
      final end = p + 8 + _u32(b, p);
      if (end + 4 > b.length) return;
      yield (String.fromCharCodes(b, p + 4, p + 8), p + 8, end);
      p = end + 4;
    }
  }

  /// 종류(4) · 길이(4, 작은 자리 먼저) · 몸 · 홀수면 빈 바이트 하나.
  static Iterable<(String, int, int)> _webpChunks(Uint8List b) sync* {
    var p = 12;
    while (p + 8 <= b.length) {
      final size = b[p + 4] | (b[p + 5] << 8) | (b[p + 6] << 16) | (b[p + 7] << 24);
      final end = p + 8 + size;
      if (end > b.length) return;
      yield (String.fromCharCodes(b, p, p + 4), p + 8, end);
      p = end + (size & 1);
    }
  }

  static (int, int)? _chunkTiff(Uint8List b, Iterable<(String, int, int)> chunks, String type) {
    for (final (t, start, end) in chunks) {
      // 어떤 앱은 JPEG 처럼 'Exif' 머리를 붙여 넣는다.
      if (t == type) return (_starts(b, start, 'Exif\x00\x00') ? start + 6 : start, end);
    }
    return null;
  }

  /// 끝(IEND)까지 읽히고, 사진 정보를 글자로 바꾸거나 눌러 담은 조각이 없나.
  static bool _pngWhole(Uint8List b) {
    var last = '';
    for (final (t, start, end) in _pngChunks(b)) {
      last = t;
      if (t != 'tEXt' && t != 'zTXt' && t != 'iTXt') continue;
      final zero = b.indexOf(0, start);
      if (zero < 0 || zero >= end) return false;
      final name = latin1.decode(Uint8List.sublistView(b, start, zero));
      final packed = t == 'zTXt' || (t == 'iTXt' && b[zero + 1] != 0);
      // ImageMagick 의 'Raw profile type exif' 는 16진수 글자라 안 눌려 있어도 못 읽는다.
      if (name.startsWith('Raw profile type') || (packed && name.contains('xmp'))) return false;
    }
    return last == 'IEND';
  }

  static void _pngFixCrc(Uint8List b) {
    for (final (t, start, end) in _pngChunks(b)) {
      if (t != 'eXIf' && t != 'iTXt' && t != 'tEXt') continue;
      var c = 0xFFFFFFFF;
      for (var i = start - 4; i < end; i++) {
        c ^= b[i];
        for (var k = 0; k < 8; k++) {
          c = c.isOdd ? (c >> 1) ^ 0xEDB88320 : c >> 1;
        }
      }
      ByteData.sublistView(b).setUint32(end, c ^ 0xFFFFFFFF);
    }
  }

  // ---- HEIF ----

  static bool _isHeif(Uint8List b) {
    if (b.length < 12) return false;
    if (String.fromCharCodes(b, 4, 8) != 'ftyp') return false;
    final brands = String.fromCharCodes(b, 8, 12);
    return const {
      'heic',
      'heix',
      'hevc',
      'hevx',
      'heim',
      'heis',
      'mif1',
      'msf1',
      'avif',
    }.contains(brands);
  }

  static int _u16(Uint8List b, int p) => (b[p] << 8) | b[p + 1];
  static int _u32(Uint8List b, int p) =>
      (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
  static int _uN(Uint8List b, int p, int n) {
    var v = 0;
    for (var i = 0; i < n; i++) {
      v = (v << 8) | b[p + i];
    }
    return v;
  }

  /// [from, to) 안의 상자들: (종류, 몸 시작, 끝).
  static Iterable<(String, int, int)> _boxes(Uint8List b, int from, int to) sync* {
    var p = from;
    while (p + 8 <= to) {
      var size = _u32(b, p);
      final type = String.fromCharCodes(b, p + 4, p + 8);
      var body = p + 8;
      if (size == 1) {
        if (p + 16 > to) return;
        size = _uN(b, p + 8, 8);
        body = p + 16;
      } else if (size == 0) {
        size = to - p;
      }
      if (size < 8 || p + size > to) return;
      yield (type, body, p + size);
      p += size;
    }
  }

  static (int, int)? _heifTiff(Uint8List b) {
    for (final (type, body, end) in _boxes(b, 0, b.length)) {
      if (type != 'meta') continue;
      final children = body + 4; // FullBox 판·깃발
      int? exifId;
      final locs = <int, (int, int)>{};
      for (final (t, cb, ce) in _boxes(b, children, end)) {
        if (t == 'iinf') exifId = _exifItemId(b, cb, ce);
        if (t == 'iloc') locs.addAll(_itemLocations(b, cb, ce));
      }
      final loc = exifId == null ? null : locs[exifId];
      if (loc == null) return null;
      final (start, len) = loc;
      if (start + 4 > b.length || start + len > b.length) return null;
      // Exif 항목 = 4바이트(TIFF 머리까지 거리) + 'Exif\0\0' + TIFF.
      final tiff = start + 4 + _u32(b, start);
      return tiff < start + len ? (tiff, start + len) : null;
    }
    return null;
  }

  /// `meta` 상자가 있고, 사진 정보가 있다면 그 자리도 찾았나.
  static bool _heifWhole(Uint8List b) {
    for (final (type, body, end) in _boxes(b, 0, b.length)) {
      if (type != 'meta') continue;
      for (final (t, cb, ce) in _boxes(b, body + 4, end)) {
        if (t == 'iinf') return _exifItemId(b, cb, ce) == null || _heifTiff(b) != null;
      }
    }
    return false;
  }

  static int? _exifItemId(Uint8List b, int body, int end) {
    final version = b[body];
    final first = body + 4 + (version == 0 ? 2 : 4);
    for (final (t, cb, _) in _boxes(b, first, end)) {
      if (t != 'infe') continue;
      final v = b[cb];
      if (v < 2) continue;
      final idLen = v == 2 ? 2 : 4;
      final id = _uN(b, cb + 4, idLen);
      final typeAt = cb + 4 + idLen + 2;
      if (typeAt + 4 > b.length) continue;
      if (String.fromCharCodes(b, typeAt, typeAt + 4) == 'Exif') return id;
    }
    return null;
  }

  /// iloc: 항목 → (파일 안 시작, 길이). 첫 조각만, 파일 안에 있는 것(construction_method 0)만.
  static Map<int, (int, int)> _itemLocations(Uint8List b, int body, int end) {
    final out = <int, (int, int)>{};
    final version = b[body];
    var p = body + 4;
    final offsetSize = b[p] >> 4;
    final lengthSize = b[p] & 0xF;
    final baseSize = b[p + 1] >> 4;
    final indexSize = version == 1 || version == 2 ? b[p + 1] & 0xF : 0;
    p += 2;
    final count = version < 2 ? _u16(b, p) : _u32(b, p);
    p += version < 2 ? 2 : 4;
    for (var i = 0; i < count && p < end; i++) {
      final id = version < 2 ? _u16(b, p) : _u32(b, p);
      p += version < 2 ? 2 : 4;
      var method = 0;
      if (version == 1 || version == 2) {
        method = _u16(b, p) & 0xF;
        p += 2;
      }
      p += 2; // data_reference_index
      final base = _uN(b, p, baseSize);
      p += baseSize;
      final extents = _u16(b, p);
      p += 2;
      for (var e = 0; e < extents; e++) {
        p += indexSize;
        final off = _uN(b, p, offsetSize);
        p += offsetSize;
        final len = _uN(b, p, lengthSize);
        p += lengthSize;
        if (e == 0 && method == 0) out[id] = (base + off, len);
      }
    }
    return out;
  }

  // ---- 위치 지우기 ----

  static const _typeSize = {
    1: 1,
    2: 1,
    3: 2,
    4: 4,
    5: 8,
    6: 1,
    7: 1,
    8: 2,
    9: 4,
    10: 8,
    11: 4,
    12: 8,
    13: 4,
  };

  /// TIFF 머리와 첫 묶음을 읽을 수 있고, 위치 묶음이 있다면 그것도 조각 안에 있나.
  static bool _gpsReadable(Uint8List b, int start, int end) {
    if (end - start < 8) return false;
    final little = b[start] == 0x49 && b[start + 1] == 0x49;
    if (!little && !(b[start] == 0x4D && b[start + 1] == 0x4D)) return false;
    final d = ByteData.sublistView(b, start, end);
    final e = little ? Endian.little : Endian.big;
    final ifd0 = d.getUint32(4, e);
    for (var i = 0; i < d.getUint16(ifd0, e); i++) {
      final at = ifd0 + 2 + i * 12;
      final value = d.getUint32(at + 8, e);
      if (d.getUint16(at, e) == 0x8825) d.getUint16(value + d.getUint16(value, e) * 12, e);
    }
    return true;
  }

  /// TIFF 안 GPS 묶음의 값·항목을 0 으로 덮고 항목 수를 0 으로 (빈 묶음 = 올바른 TIFF).
  static bool _zeroGps(Uint8List b, int start, int end) {
    if (end - start < 8) return false;
    final little = b[start] == 0x49 && b[start + 1] == 0x49;
    if (!little && !(b[start] == 0x4D && b[start + 1] == 0x4D)) return false;
    int u16(int p) => little ? b[p] | (b[p + 1] << 8) : (b[p] << 8) | b[p + 1];
    int u32(int p) => little
        ? b[p] | (b[p + 1] << 8) | (b[p + 2] << 16) | (b[p + 3] << 24)
        : (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
    bool inside(int p, int n) => p >= start && p + n <= end;

    final ifd0 = start + u32(start + 4);
    if (!inside(ifd0, 2)) return false;
    final n0 = u16(ifd0);
    int? gpsAt;
    for (var i = 0; i < n0; i++) {
      final e = ifd0 + 2 + i * 12;
      if (!inside(e, 12)) return false;
      if (u16(e) == 0x8825) gpsAt = start + u32(e + 8);
    }
    if (gpsAt == null || !inside(gpsAt, 2)) return false;
    final n = u16(gpsAt);
    if (n == 0) return false;
    for (var i = 0; i < n; i++) {
      final e = gpsAt + 2 + i * 12;
      if (!inside(e, 12)) break;
      final size = (_typeSize[u16(e + 2)] ?? 1) * u32(e + 4);
      if (size > 4) {
        final at = start + u32(e + 8);
        if (inside(at, size)) b.fillRange(at, at + size, 0);
      }
      b.fillRange(e, e + 12, 0);
    }
    b[gpsAt] = 0;
    b[gpsAt + 1] = 0;
    return true;
  }

  /// XMP(글자)의 `exif:GPS…="값"`·`<exif:GPS…>값</…>` 값을 같은 길이의 공백으로.
  static bool _blankXmpGps(Uint8List b) {
    // 글자 그대로 한 바이트씩 (latin1) — 위치가 바이트 위치와 같다.
    final text = latin1.decode(b, allowInvalid: true);
    if (!text.contains('GPS')) return false;
    var changed = false;
    void blank(int from, int to) {
      for (var i = from; i < to; i++) {
        if (b[i] != 0x20) {
          b[i] = 0x20;
          changed = true;
        }
      }
    }

    for (final m in _attr.allMatches(text)) {
      final value = m.start + m[0]!.indexOf('"') + 1;
      blank(value, m.end - 1);
    }
    // 요소 안에 다른 태그가 있으면(rdf:Seq 등) 태그는 두고 글자만 지운다 — XML 모양은 그대로.
    for (final m in _elem.allMatches(text)) {
      final open = m.start + m[0]!.indexOf('>') + 1;
      var inTag = false;
      for (var i = open; i < open + m[2]!.length; i++) {
        final c = b[i];
        if (c == 0x3C) inTag = true; // <
        if (!inTag && c != 0x20) {
          b[i] = 0x20;
          changed = true;
        }
        if (c == 0x3E) inTag = false; // >
      }
    }
    return changed;
  }

  static final _attr = RegExp(r'exif:GPS\w+="[^"]*"');
  static final _elem = RegExp(r'<exif:(GPS\w+)>([\s\S]*?)</exif:(GPS\w+)>');
}
