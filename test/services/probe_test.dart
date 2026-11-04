import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/services/photos.dart';

void main() {
  test('ffprobe json keeps the average rate, the nominal rate, and color tags', () {
    final probe = clipProbeFromFfprobe({
      'streams': [
        {
          'codec_type': 'video',
          'avg_frame_rate': '30000/1001',
          'r_frame_rate': '240/1',
          'nb_frames': '720',
          'width': 1920,
          'height': 1080,
          'pix_fmt': 'yuv420p10le',
          'color_transfer': 'arib-std-b67',
          'color_primaries': 'bt2020',
          'color_space': 'bt2020nc',
          'tags': {'rotate': '90'},
          'side_data_list': [
            {'side_data_type': 'DOVI configuration record'},
          ],
        },
      ],
      'format': {'duration': '12.0'},
    }, photosSlowMotion: true);

    expect(probe.frameRate, 30);
    expect(probe.nominalFrameRate, 240);
    expect(probe.isVariable, isTrue);
    expect(probe.isHdr, isTrue);
    expect(probe.dolbyVision, isTrue);
    expect(probe.frameCount, 720);
    expect(probe.rotation, 90);
    expect(probe.photosSlowMotion, isTrue);
  });
}
