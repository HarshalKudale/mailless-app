import 'package:flutter_test/flutter_test.dart';
import 'package:mailless/api.dart';
import 'package:mailless/firebase_config.dart';

const _project = {
  'apiKey': 'AIzaKey',
  'appId': '1:42:android:abc',
  'messagingSenderId': '42',
  'projectId': 'mine',
};

void main() {
  test('a project is all four values, or nothing', () {
    expect(FirebaseConfig.from(_project)?.projectId, 'mine');
    expect(
      FirebaseConfig.from({..._project, 'appId': ' 1:42:android:abc '})?.appId,
      '1:42:android:abc',
    );
    for (final key in _project.keys) {
      expect(FirebaseConfig.from({..._project}..remove(key)), null);
      expect(FirebaseConfig.from({..._project, key: ''}), null);
      expect(FirebaseConfig.from({..._project, key: 42}), null);
    }
    expect(FirebaseConfig.from(null), null);
    expect(FirebaseConfig.from('mine'), null);
  });

  test('what is kept is read back the same, and a bad copy is nothing', () {
    final project = FirebaseConfig.from(_project)!;
    expect(FirebaseConfig.parse(project.toJson()), project);
    expect(FirebaseConfig.parse(null), null);
    expect(FirebaseConfig.parse('{not json'), null);
    expect(FirebaseConfig.parse('[1]'), null);
  });

  Future<ServerInfo> info(Map<String, dynamic> body) => Api(
    Uri.parse('https://x.example'),
    send: (m, u, b, {cookie}) async => Reply(200, body: body),
  ).info();

  test(
    'a server names its project at the top, or MailLess Cloud among its facts',
    () async {
      final own = await info({
        'mode': 'password',
        'version': '1',
        'push': true,
        'push_config': _project,
      });
      expect(own.firebase?.projectId, 'mine');
      final cloud = await info({
        'mode': 'accounts',
        'version': '1',
        'extension': {'push': true, 'push_config': _project},
      });
      expect(cloud.firebase?.projectId, 'mine');
    },
  );

  test('a project is only taken from a server that sends', () async {
    expect(
      (await info({
        'mode': 'password',
        'version': '1',
        'push_config': _project,
      })).firebase,
      null,
    );
    expect(
      (await info({
        'mode': 'password',
        'version': '1',
        'push': true,
        'push_config': {'appId': 'x'},
      })).firebase,
      null,
    );
  });
}
