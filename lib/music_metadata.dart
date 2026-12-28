import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class TrackMetadata {
  final String title;
  final String artist;
  final String album;
  final Uint8List? cover;
  const TrackMetadata({this.title = '', this.artist = '', this.album = '', this.cover});
}

Future<TrackMetadata> readTrackMetadata(String path) async {
  try {
    final lower = path.toLowerCase();
    TrackMetadata? meta;
    if (lower.endsWith('.flac')) {
      meta = await _readFlac(path);
    } else if (lower.endsWith('.m4a') || lower.endsWith('.mp4') || lower.endsWith('.m4b')) {
      meta = await _readMp4(path);
    }
    final hasData = meta != null && (meta.title.isNotEmpty || meta.artist.isNotEmpty || meta.album.isNotEmpty || meta.cover != null);
    if (!hasData) {
      final id3 = await _readId3(path);
      if (id3 != null) meta = id3;
    }
    return meta ?? const TrackMetadata();
  } catch (_) {
    return const TrackMetadata();
  }
}

int _be32(Uint8List b, int p) => ((b[p] & 0xff) << 24) | ((b[p + 1] & 0xff) << 16) | ((b[p + 2] & 0xff) << 8) | (b[p + 3] & 0xff);

int _le32(Uint8List b, int p) => (b[p] & 0xff) | ((b[p + 1] & 0xff) << 8) | ((b[p + 2] & 0xff) << 16) | ((b[p + 3] & 0xff) << 24);

int _syncSafe(Uint8List b, int p) => ((b[p] & 0x7f) << 21) | ((b[p + 1] & 0x7f) << 14) | ((b[p + 2] & 0x7f) << 7) | (b[p + 3] & 0x7f);

String _latin1Trim(Uint8List b) {
  var end = b.length;
  for (var i = 0; i < b.length; i++) {
    if (b[i] == 0) {
      end = i;
      break;
    }
  }
  return String.fromCharCodes(b.sublist(0, end)).trim();
}

String _utf8Trim(Uint8List b) {
  var end = b.length;
  for (var i = 0; i < b.length; i++) {
    if (b[i] == 0) {
      end = i;
      break;
    }
  }
  return utf8.decode(b.sublist(0, end), allowMalformed: true).trim();
}

String _utf16(Uint8List b, Endian forced) {
  if (b.length < 2) return '';
  var little = forced == Endian.little;
  var start = 0;
  if (forced == Endian.big) start = 0;
  if (b[0] == 0xFF && b[1] == 0xFE) {
    little = true;
    start = 2;
  } else if (b[0] == 0xFE && b[1] == 0xFF) {
    little = false;
    start = 2;
  }
  final units = <int>[];
  for (var i = start; i + 1 < b.length; i += 2) {
    final unit = little ? (b[i] | (b[i + 1] << 8)) : ((b[i] << 8) | b[i + 1]);
    if (unit == 0) break;
    units.add(unit);
  }
  return String.fromCharCodes(units).trim();
}

String _decodeTextFrame(Uint8List body) {
  if (body.isEmpty) return '';
  final enc = body[0];
  final payload = body.sublist(1);
  switch (enc) {
    case 1:
      return _utf16(payload, Endian.little);
    case 2:
      return _utf16(payload, Endian.big);
    case 3:
      return _utf8Trim(payload);
    default:
      return _latin1Trim(payload);
  }
}

Uint8List _deUnsync(Uint8List b) {
  final out = BytesBuilder(copy: false);
  var i = 0;
  while (i < b.length) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0x00) i += 2;
    else i++;
  }
  return out.toBytes();
}

Uint8List? _decodeApic(Uint8List b) {
  if (b.length < 5) return null;
  final enc = b[0];
  var p = 1;
  while (p < b.length && b[p] != 0) p++;
  p++; // mime terminator
  if (p >= b.length) return null;
  p++; // picture type
  if (enc == 1 || enc == 2) {
    var i = p;
    while (i + 1 < b.length) {
      if ((i - p) % 2 == 0 && b[i] == 0 && b[i + 1] == 0) break;
      i += 2;
    }
    p = i + 2;
  } else {
    while (p < b.length && b[p] != 0) p++;
    p += 1;
  }
  if (p >= b.length) return null;
  return b.sublist(p);
}

Uint8List? _decodePic(Uint8List b) {
  if (b.length < 6) return null;
  final enc = b[0];
  var p = 4; // encoding + 3 char format
  p++; // picture type
  if (enc == 1 || enc == 2) {
    var i = p;
    while (i + 1 < b.length) {
      if ((i - p) % 2 == 0 && b[i] == 0 && b[i + 1] == 0) break;
      i += 2;
    }
    p = i + 2;
  } else {
    while (p < b.length && b[p] != 0) p++;
    p += 1;
  }
  if (p >= b.length) return null;
  return b.sublist(p);
}

({String title, String artist, String album, Uint8List? cover}) _parseId3v2(Uint8List data, int version, int flags) {
  var title = '';
  var artist = '';
  var album = '';
  Uint8List? cover;
  var bytes = data;
  if ((flags & 0x80) != 0) bytes = _deUnsync(bytes);
  var pos = 0;
  if ((flags & 0x40) != 0 && bytes.length >= 4) {
    final extSize = version == 4 ? _syncSafe(bytes, 0) : _be32(bytes, 0);
    pos = 4 + extSize;
  }
  void handle(String id, Uint8List body) {
    switch (id) {
      case 'TIT2':
      case 'TT2':
        title = _decodeTextFrame(body);
        break;
      case 'TPE1':
      case 'TP1':
        artist = _decodeTextFrame(body);
        break;
      case 'TALB':
      case 'TAL':
        album = _decodeTextFrame(body);
        break;
      case 'APIC':
        cover ??= _decodeApic(body);
        break;
      case 'PIC':
        cover ??= _decodePic(body);
        break;
    }
  }

  final v22 = version == 2;
  while (pos + (v22 ? 6 : 10) <= bytes.length) {
    if (bytes[pos] == 0) break;
    if (v22) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 3));
      final size = (bytes[pos + 3] << 16) | (bytes[pos + 4] << 8) | bytes[pos + 5];
      final start = pos + 6;
      if (size <= 0 || start + size > bytes.length) break;
      handle(id, bytes.sublist(start, start + size));
      pos = start + size;
    } else {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      final size = version == 4 ? _syncSafe(bytes, pos + 4) : _be32(bytes, pos + 4);
      final start = pos + 10;
      if (size <= 0 || start + size > bytes.length) break;
      handle(id, bytes.sublist(start, start + size));
      pos = start + size;
    }
  }
  return (title: title, artist: artist, album: album, cover: cover);
}

Future<TrackMetadata?> _readId3(String path) async {
  final raf = await File(path).open();
  try {
    final total = await raf.length();
    if (total < 10) return null;
    await raf.setPosition(0);
    final head = await raf.read(10);
    if (head.length < 10) return null;
    var title = '';
    var artist = '';
    var album = '';
    Uint8List? cover;
    if (head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
      final version = head[3];
      final flags = head[5];
      final size = _syncSafe(head, 6);
      if (size > 0 && size <= 24 * 1024 * 1024) {
        final body = await raf.read(size);
        final parsed = _parseId3v2(body, version, flags);
        title = parsed.title;
        artist = parsed.artist;
        album = parsed.album;
        cover = parsed.cover;
      }
    }
    if (title.isEmpty && artist.isEmpty && album.isEmpty && cover == null && total >= 128) {
      await raf.setPosition(total - 128);
      final tag = await raf.read(128);
      if (tag.length == 128 && tag[0] == 0x54 && tag[1] == 0x41 && tag[2] == 0x47) {
        title = _latin1Trim(tag.sublist(3, 33));
        artist = _latin1Trim(tag.sublist(33, 63));
        album = _latin1Trim(tag.sublist(63, 93));
      }
    }
    if (title.isEmpty && artist.isEmpty && album.isEmpty && cover == null) return null;
    return TrackMetadata(title: title, artist: artist, album: album, cover: cover);
  } finally {
    await raf.close();
  }
}

Future<TrackMetadata?> _readFlac(String path) async {
  final raf = await File(path).open();
  try {
    final total = await raf.length();
    if (total < 8) return null;
    await raf.setPosition(0);
    final magic = await raf.read(4);
    if (magic.length < 4 || magic[0] != 0x66 || magic[1] != 0x4c || magic[2] != 0x61 || magic[3] != 0x43) return null;
    var title = '';
    var artist = '';
    var album = '';
    Uint8List? cover;
    while (true) {
      final header = await raf.read(4);
      if (header.length < 4) break;
      final last = (header[0] & 0x80) != 0;
      final type = header[0] & 0x7f;
      final size = (header[1] << 16) | (header[2] << 8) | header[3];
      if (type == 4 && size > 0 && size < 4 * 1024 * 1024) {
        final block = await raf.read(size);
        final pos = await raf.position();
        try {
          final vendorLen = _le32(block, 0);
          var p = 4 + vendorLen;
          if (p + 4 <= block.length) {
            final count = _le32(block, p);
            p += 4;
            for (var i = 0; i < count && p + 4 <= block.length; i++) {
              final len = _le32(block, p);
              p += 4;
              if (len < 0 || p + len > block.length) break;
              final entry = utf8.decode(block.sublist(p, p + len), allowMalformed: true);
              p += len;
              final eq = entry.indexOf('=');
              if (eq <= 0) continue;
              final key = entry.substring(0, eq).toUpperCase();
              final value = entry.substring(eq + 1).trim();
              if (key == 'TITLE' && title.isEmpty) title = value;
              else if (key == 'ARTIST' && artist.isEmpty) artist = value;
              else if (key == 'ALBUM' && album.isEmpty) album = value;
            }
          }
        } catch (_) {}
        await raf.setPosition(pos);
      } else if (type == 6 && size > 0 && size < 16 * 1024 * 1024) {
        final block = await raf.read(size);
        try {
          var p = 4; // picture type
          final mimeLen = _be32(block, p);
          p += 4 + mimeLen;
          final descLen = _be32(block, p);
          p += 4 + descLen;
          p += 16; // width, height, depth, colors
          final dataLen = _be32(block, p);
          p += 4;
          if (dataLen > 0 && p + dataLen <= block.length) {
            cover ??= block.sublist(p, p + dataLen);
          }
        } catch (_) {}
      } else {
        final pos = await raf.position();
        await raf.setPosition(pos + size);
      }
      if (last) break;
    }
    if (title.isEmpty && artist.isEmpty && album.isEmpty && cover == null) return null;
    return TrackMetadata(title: title, artist: artist, album: album, cover: cover);
  } finally {
    await raf.close();
  }
}

class _Atom {
  final String type;
  final int start;
  final int end;
  const _Atom(this.type, this.start, this.end);
}

List<_Atom> _atoms(Uint8List data, int start, int end) {
  final result = <_Atom>[];
  var pos = start;
  while (pos + 8 <= end) {
    var size = _be32(data, pos);
    final type = String.fromCharCodes(data.sublist(pos + 4, pos + 8));
    var header = 8;
    if (size == 1) {
      if (pos + 16 > end) break;
      size = _be32(data, pos + 8) * 0x100000000 + _be32(data, pos + 12);
      header = 16;
    } else if (size == 0) {
      size = end - pos;
    }
    if (size < header || pos + size > end) break;
    result.add(_Atom(type, pos + header, pos + size));
    pos += size;
  }
  return result;
}

Future<Uint8List?> _findTopAtom(RandomAccessFile raf, int total, String type) async {
  var pos = 0;
  while (pos + 8 <= total) {
    await raf.setPosition(pos);
    final head = await raf.read(16);
    if (head.length < 8) break;
    var size = _be32(head, 0);
    final t = String.fromCharCodes(head.sublist(4, 8));
    var header = 8;
    if (size == 1) {
      if (head.length < 16) break;
      size = _be32(head, 8) * 0x100000000 + _be32(head, 12);
      header = 16;
    } else if (size == 0) {
      size = total - pos;
    }
    if (size < header || pos + size > total) break;
    if (t == type) {
      await raf.setPosition(pos);
      return await raf.read(size);
    }
    pos += size;
  }
  return null;
}

Future<TrackMetadata?> _readMp4(String path) async {
  final raf = await File(path).open();
  try {
    final total = await raf.length();
    final moov = await _findTopAtom(raf, total, 'moov');
    if (moov == null || moov.length < 16) return null;
    _Atom? metaAtom;
    for (final a in _atoms(moov, 8, moov.length)) {
      if (a.type == 'udta') {
        for (final b in _atoms(moov, a.start, a.end)) {
          if (b.type == 'meta') {
            metaAtom = b;
            break;
          }
        }
      } else if (a.type == 'meta') {
        metaAtom = a;
      }
      if (metaAtom != null) break;
    }
    if (metaAtom == null) return null;
    _Atom? ilstAtom;
    for (final a in _atoms(moov, metaAtom.start + 4, metaAtom.end)) {
      if (a.type == 'ilst') {
        ilstAtom = a;
        break;
      }
    }
    if (ilstAtom == null) return null;
    var title = '';
    var artist = '';
    var album = '';
    Uint8List? cover;
    for (final item in _atoms(moov, ilstAtom.start, ilstAtom.end)) {
      for (final child in _atoms(moov, item.start, item.end)) {
        if (child.type != 'data' || child.start + 8 > child.end) continue;
        final payload = moov.sublist(child.start + 8, child.end);
        switch (item.type) {
          case '©nam':
            if (title.isEmpty) title = utf8.decode(payload, allowMalformed: true).trim();
            break;
          case '©ART':
            if (artist.isEmpty) artist = utf8.decode(payload, allowMalformed: true).trim();
            break;
          case '©alb':
            if (album.isEmpty) album = utf8.decode(payload, allowMalformed: true).trim();
            break;
          case 'covr':
            cover ??= payload;
            break;
        }
      }
    }
    if (title.isEmpty && artist.isEmpty && album.isEmpty && cover == null) return null;
    return TrackMetadata(title: title, artist: artist, album: album, cover: cover);
  } finally {
    await raf.close();
  }
}
