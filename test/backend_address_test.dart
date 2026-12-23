import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyra/core/config/env.dart';
import 'package:vyra/core/providers/settings_provider.dart';
import 'package:vyra/features/settings/presentation/screens/settings_screen.dart';

class _FakeSettings extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _FakeSettings()
      : super(const AppSettings(
          themeMode: ThemeMode.dark,
          userName: '',
          ttsEnabled: true,
          voiceEnabled: true,
          speechRate: 0.5,
        ));

  @override
  Future<void> setBackendUrl(String url) async =>
      state = state.copyWith(backendUrl: url);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Env.backendOverride = '');

  test('typed addresses are tidied, nonsense is refused', () {
    const cases = {
      '192.168.1.40': 'http://192.168.1.40:8000',
      ' 192.168.1.40:9000/ ': 'http://192.168.1.40:9000',
      'http://my-pc.local': 'http://my-pc.local:8000',
      'https://example.com/path': 'https://example.com',
      '': '',
    };
    cases.forEach((typed, url) => expect(Env.normalizeBackendUrl(typed), url));
    for (final bad in ['my pc', 'ftp://x', 'http://', 'a:b:c']) {
      expect(Env.normalizeBackendUrl(bad), isNull, reason: bad);
    }
  });

  test('a typed address wins and drives the socket address', () {
    Env.backendOverride = 'http://10.0.0.5:8000';
    expect(Env.hasBackend, isTrue);
    expect(Env.backendWsUrl, 'ws://10.0.0.5:8000');
  });

  for (final up in [true, false]) {
    testWidgets('dialog saves and reports when backend is up: $up',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = true;
      final settings = _FakeSettings();
      Uri? asked;
      await tester.pumpWidget(ProviderScope(
        overrides: [settingsProvider.overrideWith((ref) => settings)],
        child: MaterialApp(
          home: BackendAddressDialog(
            current: '',
            client: MockClient((request) async {
              asked = request.url;
              return http.Response('{}', up ? 200 : 503);
            }),
          ),
        ),
      ));
      await tester.enterText(find.byType(TextField), '192.168.1.40');
      await tester.tap(find.text('Save and test'));
      await tester.pumpAndSettle();
      expect(asked.toString(), 'http://192.168.1.40:8000/healthz');
      expect(settings.state.backendUrl, 'http://192.168.1.40:8000');
      expect(find.textContaining(up ? 'Connected' : 'no answer'), findsOneWidget);
    });
  }
}
