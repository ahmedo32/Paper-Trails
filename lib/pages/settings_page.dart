import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../theme/theme_provider.dart';
import '../services/db_helper.dart';
import '../services/notification_service.dart';
import '../services/pdf_service.dart';
import 'crop_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _defaultPattern = 'OCR_{date}_{time}';

  // 1️ Crop
  CropAspectRatio    _cropAspectRatio  = CropAspectRatio.free;

  // 2️ File & Export
  ExportFormat       _exportFormat     = ExportFormat.pdf;
  final _fileNamePattern = TextEditingController(text: _defaultPattern);
  SaveLocation       _saveLocation     = SaveLocation.temp;

  // 3️ Other settings
  bool               _autoSave         = true;
  String             _appVersion       = 'Loading...';
  double             _textScaleFactor  = 1.0;

  // Notification settings
  bool               _notificationsEnabled = true;
  bool               _notifyOcrComplete    = true;
  bool               _notifyExport         = true;
  bool               _notificationVibrate  = true;
  bool               _notificationSound    = true;

  @override
  void initState() {
    super.initState();
    _loadAllPrefs();
    _loadAppVersion();
  }

  @override
  void dispose() {
    _fileNamePattern.dispose();
    super.dispose();
  }

  Future<void> _loadAllPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _textScaleFactor  = prefs.getDouble('textScaleFactor') ?? 1.0;
      // Crop ratio
      _cropAspectRatio  =
          CropAspectRatio.values[prefs.getInt('cropAspectRatio') ?? 0];
      // Auto‑save
      _autoSave         = prefs.getBool('autoSave')            ?? true;
      // Notifications
      _notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
      _notifyOcrComplete    = prefs.getBool('notify_ocr_complete')   ?? true;
      _notifyExport         = prefs.getBool('notify_export')         ?? true;
      _notificationVibrate  = prefs.getBool('notification_vibrate')  ?? true;
      _notificationSound    = prefs.getBool('notification_sound')    ?? true;
      // Export
      _exportFormat     =
          ExportFormat.values[prefs.getInt('exportFormat') ?? 0];
      _fileNamePattern.text =
          prefs.getString('fileNamePattern') ?? _defaultPattern;
      _saveLocation     =
          SaveLocation.values[prefs.getInt('saveLocation') ?? 0];
    });
  }

  Future<void> _saveBool(String key, bool val) =>
      SharedPreferences.getInstance().then((p) => p.setBool(key, val));

  Future<void> _saveInt(String key, int val) =>
      SharedPreferences.getInstance().then((p) => p.setInt(key, val));

  Future<void> _saveString(String key, String val) =>
      SharedPreferences.getInstance().then((p) => p.setString(key, val));

  Future<void> _saveDouble(String key, double val) =>
      SharedPreferences.getInstance().then((p) => p.setDouble(key, val));

  Future<void> _loadAppVersion() async {
    String version;
    try {
      final info = await PackageInfo.fromPlatform();
      version = 'v${info.version}+${info.buildNumber}';
    } catch (_) {
      version = 'Failed to get version';
    }
    if (mounted) setState(() => _appVersion = version);
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action)),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _requestNotificationPermission() async {
    if (!await NotificationService.requestPermission()) {
      _showMessage(
          'Notifications are blocked. Allow them in your system settings.');
    }
  }

  Future<void> _confirmClearRecords() async {
    if (!await _confirm(
        'Confirm Deletion', 'Delete all saved OCR records?', 'Delete')) {
      return;
    }
    try {
      await DBHelper.clearAll();
      _showMessage('All records cleared');
    } catch (e) {
      _showMessage('Could not clear records: $e');
    }
  }

  Future<void> _confirmResetApp() async {
    if (!await _confirm('Reset App',
        'This will delete ALL data and reset settings. Proceed?', 'Reset')) {
      return;
    }
    if (!mounted) return;
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    try {
      await DBHelper.clearAll();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      await theme.setAppThemeMode(AppThemeMode.system);
      await _loadAllPrefs();
      _showMessage('App reset complete');
    } catch (e) {
      _showMessage('Reset failed: $e');
    }
  }

  Widget _header(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                )),
      );

  Widget _radios<T>(
    T selected,
    Map<T, String> options,
    ValueChanged<T> onChanged,
  ) =>
      RadioGroup<T>(
        groupValue: selected,
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
        child: Column(
          children: [
            for (final option in options.entries)
              RadioListTile<T>(
                title: Text(option.value),
                value: option.key,
              ),
          ],
        ),
      );

  Widget _toggle(
    String title,
    String subtitle,
    bool value,
    String prefKey,
    ValueChanged<bool> assign, {
    bool nested = false,
  }) =>
      SwitchListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        value: value,
        dense: nested,
        contentPadding:
            nested ? const EdgeInsets.only(left: 28, right: 16) : null,
        onChanged: (v) {
          setState(() => assign(v));
          _saveBool(prefKey, v);
        },
      );

  @override
  Widget build(BuildContext context) {
    final themeProv = Provider.of<ThemeProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // ── App Theme ────────────────────────────────
          _header('Appearance'),
          _radios<AppThemeMode>(
            themeProv.appThemeMode,
            const {
              AppThemeMode.system: 'System Default',
              AppThemeMode.light: 'Light',
              AppThemeMode.dark: 'Dark',
            },
            themeProv.setAppThemeMode,
          ),
          ListTile(
            title: const Text('Text Size'),
            subtitle: Slider(
              min: 0.8,
              max: 2.0,
              divisions: 12,
              label: '${(_textScaleFactor * 100).round()}%',
              value: _textScaleFactor,
              onChanged: (v) => setState(() => _textScaleFactor = v),
              onChangeEnd: (v) => _saveDouble('textScaleFactor', v),
            ),
          ),

          const Divider(),

          // ── 1. Crop Aspect Ratio ─────────────────────────
          _header('Crop Aspect Ratio'),
          _radios<CropAspectRatio>(
            _cropAspectRatio,
            const {
              CropAspectRatio.free: 'Free (any)',
              CropAspectRatio.square: 'Square (1:1)',
              CropAspectRatio.ratio4_3: '4:3',
              CropAspectRatio.ratio16_9: '16:9',
            },
            (v) {
              setState(() => _cropAspectRatio = v);
              _saveInt('cropAspectRatio', v.index);
            },
          ),

          const Divider(),

          // ── 2. Export Preferences ─────────────────────────
          _header('Export Preferences'),
          _radios<ExportFormat>(
            _exportFormat,
            const {
              ExportFormat.pdf: 'PDF only',
              ExportFormat.text: 'Text only',
              ExportFormat.both: 'Both PDF & Text',
            },
            (v) {
              setState(() => _exportFormat = v);
              _saveInt('exportFormat', v.index);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _fileNamePattern,
              decoration: const InputDecoration(
                labelText: 'File‑Name Pattern',
                helperText: 'Use {date} and {time} placeholders',
              ),
              onChanged: (v) => _saveString('fileNamePattern', v),
            ),
          ),
          _radios<SaveLocation>(
            _saveLocation,
            const {
              SaveLocation.temp: 'Save to Temporary Directory',
              SaveLocation.documents: 'Save to Documents Directory',
            },
            (v) {
              setState(() => _saveLocation = v);
              _saveInt('saveLocation', v.index);
            },
          ),

          const Divider(),

          // ── 3. Notifications ────────────────────────────
          _header('Notifications'),
          _toggle(
              'Enable Notifications',
              'Allow app to send notifications',
              _notificationsEnabled,
              'notifications_enabled', (v) {
            _notificationsEnabled = v;
            if (v) _requestNotificationPermission();
          }),
          if (_notificationsEnabled) ...[
            _toggle(
                'OCR Completion Alerts',
                'Notify when OCR processing completes',
                _notifyOcrComplete,
                'notify_ocr_complete',
                (v) => _notifyOcrComplete = v,
                nested: true),
            _toggle('Export Notifications', 'Notify when files are exported',
                _notifyExport, 'notify_export', (v) => _notifyExport = v,
                nested: true),
            // iOS has no per-app control over vibration.
            if (Theme.of(context).platform == TargetPlatform.android)
              _toggle(
                  'Vibration',
                  'Vibrate with notifications',
                  _notificationVibrate,
                  'notification_vibrate',
                  (v) => _notificationVibrate = v,
                  nested: true),
            _toggle(
                'Sound',
                'Play sound with notifications',
                _notificationSound,
                'notification_sound',
                (v) => _notificationSound = v,
                nested: true),
          ],

          const Divider(),

          // ── 4. Data ──────────────────────────────────────
          _header('Data'),
          _toggle(
              'Auto‑Save OCR Results',
              'Automatically save each scanned result',
              _autoSave,
              'autoSave',
              (v) => _autoSave = v),
          ListTile(
            title: const Text('Clear All Records'),
            subtitle: const Text('Delete all saved OCR results'),
            trailing: const Icon(Icons.delete_forever, color: Colors.red),
            onTap: _confirmClearRecords,
          ),
          ListTile(
            title: const Text('Reset App', style: TextStyle(color: Colors.red)),
            subtitle: const Text('Delete all data and reset settings'),
            trailing: const Icon(Icons.restart_alt, color: Colors.red),
            onTap: _confirmResetApp,
          ),

          const Divider(),

          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About This App'),
            subtitle: Text(_appVersion),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'PaperTrails',
              applicationVersion: _appVersion,
              applicationLegalese: '© 2025 Ahmet Akın',
              children: const [
                SizedBox(height: 10),
                Text(
                    'This app performs OCR on images and saves the results locally.'),
                SizedBox(height: 5),
                Text('Contact: ahmet.akin045@gmail.com'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
