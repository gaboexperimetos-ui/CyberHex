import 'package:cyberhex/core/player_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('cleanTrackName', () {
    test('quita el número de pista', () {
      expect(cleanTrackName('01 - Canción'), 'Canción');
      expect(cleanTrackName('1) Canción'), 'Canción');
      expect(cleanTrackName('1. Canción'), 'Canción');
      expect(cleanTrackName('1-02 - Canción'), 'Canción');
    });

    test('quita guiones bajos y sufijos de calidad', () {
      expect(cleanTrackName('03_Canción_Real'), 'Canción Real');
      expect(
        cleanTrackName('Artista - Canción (Official Video)'),
        'Artista - Canción',
      );
      expect(cleanTrackName('[4K] Canción'), 'Canción');
    });

    test('no rompe títulos que empiezan por número', () {
      expect(cleanTrackName('99 Luftballons'), '99 Luftballons');
      expect(cleanTrackName('01'), '01');
    });
  });

  group('isWhatsAppVoiceNotePath', () {
    test('reconoce notas de voz de WhatsApp', () {
      expect(
        isWhatsAppVoiceNotePath(
          '/storage/emulated/0/Android/media/com.whatsapp/WhatsApp/Media/'
          'WhatsApp Voice Notes/abc/PTT-20240101-WA0001.opus',
        ),
        isTrue,
      );
      expect(
        isWhatsAppVoiceNotePath(
          '/sdcard/WhatsApp/Media/WhatsApp Audio/PTT-20240101-WA0002.opus',
        ),
        isTrue,
      );
      expect(
        isWhatsAppVoiceNotePath(
          '/sdcard/WhatsApp/Media/WhatsApp Voice Notes/2024/nota.ogg',
        ),
        isTrue,
      );
      expect(isWhatsAppVoiceNotePath('/sdcard/Recordings/nota.amr'), isTrue);
    });

    test('conserva música normal y audios compartidos', () {
      expect(
        isWhatsAppVoiceNotePath('/sdcard/Music/Artista/cancion.mp3'),
        isFalse,
      );
      expect(
        isWhatsAppVoiceNotePath(
          '/sdcard/WhatsApp/Media/WhatsApp Audio/Cancion compartida.mp3',
        ),
        isFalse,
      );
      expect(
        isWhatsAppVoiceNotePath('/sdcard/Download/PTT no es nota.opus'),
        isFalse,
      );
    });
  });

  group('isTrashedPath', () {
    test('reconoce archivos y carpetas de papelera', () {
      expect(
        isTrashedPath('/sdcard/Music/.trashed-1730000000-cancion.mp3'),
        isTrue,
      );
      expect(isTrashedPath('/sdcard/Music/.trashed/cancion.mp3'), isTrue);
      expect(isTrashedPath(r'D:\$RECYCLE.BIN\cancion.mp3'), isTrue);
      expect(isTrashedPath('/home/gabo/.Trash-1000/cancion.flac'), isTrue);
    });

    test('no descarta música normal', () {
      expect(isTrashedPath('/sdcard/Music/Artista/cancion.mp3'), isFalse);
      expect(isTrashedPath('/sdcard/Download/trash metal.mp3'), isFalse);
    });
  });
}
