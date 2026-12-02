import 'package:flutter/material.dart';
import '../services/youtube_account.dart';
import '../theme/app_theme.dart';
import 'youtube_verification_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.youtubeAccount});
  final YoutubeAccount? youtubeAccount;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _account = widget.youtubeAccount ?? YoutubeAccount.instance;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _account.addListener(_accountChanged);
    _account.initialize().then(
      (_) {
        if (mounted) setState(() => _loading = false);
      },
      onError: (Object _) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'Could not load account settings.';
          });
        }
      },
    );
  }

  void _accountChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _signIn() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => YoutubeVerificationScreen(
          session: _account.session,
          account: _account,
        ),
      ),
    );
  }

  Future<void> _disconnect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _account.disconnect();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not sign out. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _account.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.backgroundDark,
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Accounts', style: AppTheme.textTheme.titleLarge),
        const SizedBox(height: 16),
        AppTheme.buildGlassContainer(
          borderRadius: 16,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.account_circle_outlined,
                    color: AppTheme.accentPrimary,
                  ),
                  title: Text('YouTube account'),
                  subtitle: Text(
                    'Sign in with your Google account on YouTube.',
                  ),
                ),
                if (_loading)
                  const LinearProgressIndicator()
                else ...[
                  Text(
                    _account.isSaved
                        ? 'Account saved on this device'
                        : 'No account saved',
                    style: TextStyle(
                      color: _account.isSaved
                          ? Colors.greenAccent
                          : AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your saved account is reused for downloads. YouTube may still require verification for some videos.',
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : _signIn,
                        icon: const Icon(Icons.login),
                        label: Text(
                          _account.isSaved ? 'Manage account' : 'Sign in',
                        ),
                      ),
                      if (_account.isSaved)
                        TextButton(
                          onPressed: _busy ? null : _disconnect,
                          child: Text(_busy ? 'Signing out…' : 'Sign out'),
                        ),
                    ],
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
