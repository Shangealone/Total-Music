import 'package:flutter_test/flutter_test.dart';
import 'package:music_player_new/screens/settings_screen.dart';
import 'package:music_player_new/services/youtube_account.dart';
import 'package:music_player_new/services/youtube_session.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void connectAccount(YoutubeSession session, {String? videoId, String? token}) {
  session.connect(
    cookies: {'SAPISID': 'private-test-account-cookie'},
    context: {
      'client': {'clientName': 'WEB', 'clientVersion': 'test-version'},
    },
    userAgent: 'test-browser',
    videoId: videoId,
    mediaToken: token,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'an account can be saved without playing a video or capturing its token',
    () async {
      final session = YoutubeSession();
      connectAccount(session);
      final account = YoutubeAccount(session: session);
      await account.rememberAccount();
      expect(account.isSaved, isTrue);
      expect(session.isConnected, isTrue);
      expect(session.hasPlaybackProof('bEjfvakuDBM'), isFalse);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getKeys(), {YoutubeAccount.preferenceKey});
      expect(preferences.getBool(YoutubeAccount.preferenceKey), isTrue);
    },
  );

  test(
    'a restored account prepares verification only when a download needs it',
    () async {
      SharedPreferences.setMockInitialValues({
        YoutubeAccount.preferenceKey: true,
      });
      var preparations = 0;
      final session = YoutubeSession();
      final account = YoutubeAccount(
        session: session,
        prepareBrowser: (session, videoId) async {
          preparations++;
          connectAccount(session, videoId: videoId.value, token: 'test-proof');
        },
      );
      await account.initialize();
      expect(account.isSaved, isTrue);
      expect(preparations, 0);
      final videoId = VideoId('bEjfvakuDBM');
      await account.prepareVideo(videoId);
      await account.prepareVideo(videoId);
      expect(preparations, 1);
      await account.prepareVideo(VideoId('1iDrQta26zo'));
      expect(preparations, 2);
    },
  );

  test('an unsigned account does not start a background browser', () async {
    var preparations = 0;
    final account = YoutubeAccount(
      session: YoutubeSession(),
      prepareBrowser: (_, _) async {
        preparations++;
      },
    );
    await account.prepareVideo(VideoId('bEjfvakuDBM'));
    expect(preparations, 0);
  });

  test(
    'an expired sign-in is reported without continuing anonymously',
    () async {
      SharedPreferences.setMockInitialValues({
        YoutubeAccount.preferenceKey: true,
      });
      final session = YoutubeSession();
      connectAccount(session);
      final account = YoutubeAccount(
        session: session,
        prepareBrowser: (_, _) async {
          throw const YoutubeAccountException(
            'Sign in again.',
            needsSignIn: true,
          );
        },
      );
      await expectLater(
        account.prepareVideo(VideoId('bEjfvakuDBM')),
        throwsA(isA<YoutubeAccountException>()),
      );
      expect(account.isSaved, isFalse);
      expect(session.isConnected, isFalse);
      expect(
        (await SharedPreferences.getInstance()).containsKey(
          YoutubeAccount.preferenceKey,
        ),
        isFalse,
      );
    },
  );

  test('sign out clears the app session and remembered account', () async {
    var clearedBrowser = false;
    final session = YoutubeSession();
    connectAccount(session, videoId: 'bEjfvakuDBM', token: 'test-proof');
    final account = YoutubeAccount(
      session: session,
      clearBrowser: () async {
        clearedBrowser = true;
      },
    );
    await account.rememberAccount();
    await account.disconnect();
    expect(clearedBrowser, isTrue);
    expect(account.isSaved, isFalse);
    expect(session.isConnected, isFalse);
    expect(session.hasPlaybackProof('bEjfvakuDBM'), isFalse);
    expect(
      (await SharedPreferences.getInstance()).containsKey(
        YoutubeAccount.preferenceKey,
      ),
      isFalse,
    );
  });

  testWidgets(
    'Settings shows the saved account and provides working sign out',
    (tester) async {
      var clearedBrowser = false;
      final account = YoutubeAccount(
        session: YoutubeSession(),
        clearBrowser: () async {
          clearedBrowser = true;
        },
      );
      await account.rememberAccount();
      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(youtubeAccount: account)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Account saved on this device'), findsOneWidget);
      expect(find.text('Manage account'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(clearedBrowser, isTrue);
      expect(find.text('No account saved'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    },
  );
}
