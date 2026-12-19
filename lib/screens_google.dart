// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'crypto_box.dart';
import 'db.dart';
import 'drive_api.dart';
import 'google_sync.dart';
import 'sync.dart';
import 'ui_kit.dart';

String _sz(int b) => b > 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).toStringAsFixed(0)} KB';

/// الانضمام إلى شركة موجودة من جهاز آخر (يُستدعى من شاشة الإعداد الأولي أو من شاشة Google)
Future<bool> joinCompanyFlow(BuildContext context) async {
  try {
    if (!GoogleSync.linked) await GoogleSync.link();
    final snaps = await SyncEngine.snapshots();
    if (!context.mounted) return false;
    if (snaps.isEmpty) {
      toast(context, t('لا توجد لقطة مزامنة على هذا الحساب. فعّل المزامنة أولًا من الجهاز الأول.|No sync snapshot on this account. Enable sync on the first device first.'), err: true);
      return false;
    }
    final f = snaps.length == 1
        ? snaps.first
        : await showDialog<DriveFile>(
            context: context,
            builder: (c) => SimpleDialog(title: Text(t('اختر الشركة|Choose company')), children: [
                  for (final s in snaps) SimpleDialogOption(onPressed: () => Navigator.pop(c, s), child: Text('${s.name.split('-')[1]} — ${s.created.replaceFirst('T', ' ').split('.').first} (${_sz(s.size)})')),
                ]));
    if (f == null || !context.mounted) return false;
    final r = await formDialog(context, t('الانضمام إلى الشركة|Join company'), [
      FD('n', t('اسم هذا الجهاز|This device name'), req: true, init: 'Phone 2'),
      FD('p', t('كلمة مرور المزامنة|Sync password'), type: 'pass', req: true),
    ]);
    if (r == null || !context.mounted) return false;
    if (!await ask(context, t('ستُستبدل بيانات هذا الجهاز ببيانات الشركة (تؤخذ نسخة أمان قبل ذلك). متابعة؟|This device’s data will be replaced by the company data (a safety backup is taken first). Continue?'))) return false;
    await SyncEngine.joinFromSnapshot(f, pass: r['p']!, deviceName: r['n']!);
    try {
      await SyncEngine.syncNow();
    } catch (e) {
      if (context.mounted) toast(context, GoogleSync.explain(e), err: true);
    }
    return true;
  } catch (e) {
    if (context.mounted) toast(context, GoogleSync.explain(e), err: true);
    return false;
  }
}

class GoogleScreen extends StatefulWidget {
  const GoogleScreen({super.key});
  @override
  State<GoogleScreen> createState() => _GoogleState();
}

class _GoogleState extends State<GoogleScreen> {
  List<DriveFile>? files;
  List<Rw>? devs;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    SyncEngine.state.addListener(_tick);
  }

  @override
  void dispose() {
    SyncEngine.state.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  Future<void> _guard(Future<void> Function() f, {String? ok}) async {
    setState(() => busy = true);
    try {
      await f();
      if (ok != null && mounted) toast(context, ok);
    } catch (e) {
      if (mounted) toast(context, GoogleSync.explain(e), err: true);
    }
    if (mounted) setState(() => busy = false);
  }

  String _stateText() {
    switch (SyncEngine.stateNow) {
      case 'running':
        return t('جارية الآن…|Syncing…');
      case 'offline':
        return t('دون اتصال — ستُستأنف تلقائيًا|Offline — will resume automatically');
      case 'error':
        return t('خطأ — انظر التفاصيل أدناه|Error — see details below');
      case 'paused':
        return t('موقوفة مؤقتًا|Paused');
      case 'off':
        return t('غير مفعّلة|Off');
      default:
        return t('متصلة ومحدّثة|Connected');
    }
  }

  @override
  Widget build(BuildContext context) {
    final linked = GoogleSync.linked;
    final owner = Session.role == 'owner';
    return Scaffold(
      appBar: AppBar(title: Text(t('Google والمزامنة والنسخ السحابي|Google, sync & cloud backup'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (busy || SyncEngine.state.value == 'running') const LinearProgressIndicator(),
        Card(
            child: ListTile(
          leading: CircleAvatar(child: Icon(linked ? Icons.check : Icons.account_circle)),
          title: Text(linked ? Cfg.get('g_email') : t('غير مربوط|Not linked')),
          subtitle: Text(linked
              ? '${Cfg.get('g_name')}${GoogleSync.oauthState == 'ok' ? ' · ${t('تسجيل Google يعمل|Google sign-in works')}' : ''}\n${t('ربط الحساب لا يعني أن المزامنة أو النسخ نجح — الحالة الفعلية أدناه.|Linking does not mean sync/backup worked — real status is below.')}'
              : (GoogleSync.oauthState == 'error' ? Cfg.get('g_oauth_err') : t('سجّل الدخول لاستخدام النسخ السحابي والمزامنة|Sign in to use cloud backup and sync'))),
          isThreeLine: true,
          trailing: linked
              ? TextButton(
                  onPressed: busy || !owner ? null : () => _guard(() async {
                        if (SyncEngine.enabled && !await ask(context, t('فك الربط لا يوقف المزامنة المفعّلة لكنه سيمنعها حتى تسجّل الدخول مجددًا. متابعة؟|Unlinking blocks sync until you sign in again. Continue?'))) return;
                        await GoogleSync.unlink();
                        files = null;
                      }),
                  child: Text(t('فك الربط|Unlink')))
              : FilledButton(
                  onPressed: busy ? null : () => _guard(() async {
                        await GoogleSync.link();
                      }, ok: t('تم الربط|Linked')),
                  child: Text(t('تسجيل الدخول|Sign in'))),
        )),
        if (linked) ..._syncSection(owner),
        if (linked) ..._backupSection(owner),
        section(context, t('إعداد Google Cloud (مرة واحدة)|Google Cloud setup (once)')),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t('لا يعمل تسجيل الدخول وDrive إلا بعد إنشاء عميل OAuth خاص بك:|Sign-in and Drive only work after you create your own OAuth client:')),
                  const SizedBox(height: 6),
                  Text(t('1) console.cloud.google.com ← مشروع جديد ← فعّل Google Drive API.\n2) شاشة الموافقة OAuth: External وأضف بريدك مستخدمًا تجريبيًا.\n3) Credentials ← OAuth client ID ← Android.\n4) أدخل الحزمة وSHA-1 (بصمة المفتاح الذي وقّعت به التطبيق فعليًا).\n5) ثبّت التطبيق وسجّل الدخول.|1) console.cloud.google.com → new project → enable Google Drive API.\n2) OAuth consent: External, add yourself as test user.\n3) Credentials → OAuth client ID → Android.\n4) Enter package + SHA-1 of the key your app is actually signed with.\n5) Install and sign in.'), style: const TextStyle(height: 1.6)),
                  const SizedBox(height: 8),
                  _copyRow(context, t('اسم الحزمة|Package'), kPackageName),
                  _copyRow(context, 'SHA-1 (debug المضمَّن)', kSha1),
                ]))),
        Padding(padding: const EdgeInsets.all(8), child: Text(t('البيانات تُخزَّن في مجلد التطبيق الخاص appDataFolder على Drive: لا يظهر في ملفاتك ولا يصل إليه غير هذا التطبيق، وكلها مشفرة (AES-256-GCM).|Data lives in the app-private appDataFolder on Drive: hidden from your files, only this app can read it, all AES-256-GCM encrypted.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
      ]),
    );
  }

  // ───────────── المزامنة بين الأجهزة ─────────────
  List<Widget> _syncSection(bool owner) {
    final on = SyncEngine.enabled;
    final note = Cfg.get('sync_note');
    return [
      section(context, t('المزامنة بين الأجهزة|Multi-device sync')),
      if (note == 'restored') _banner(t('المزامنة أُوقفت بعد استعادة نسخة احتياطية على هذا الجهاز كي لا تُمحى تغييرات الأجهزة الأخرى. اختر: إنشاء مزامنة جديدة من هذه البيانات، أو الانضمام من لقطة.|Sync was turned off after a restore so other devices’ changes are not overwritten. Choose: start a new sync from this data, or join from a snapshot.'), Colors.orange),
      if (note == 'revoked') _banner(t('أُلغي هذا الجهاز من الحساب.|This device was revoked from the account.'), Colors.red),
      if (!on) ...[
        Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(t('الجهاز الأول: فعّل المزامنة. الأجهزة الأخرى: «الانضمام إلى شركة موجودة». كل شيء يعمل دون إنترنت وتُرسَل التغييرات عند عودة الاتصال.|First device: enable sync. Other devices: “Join existing company”. Everything works offline; changes upload when you’re back online.'), style: const TextStyle(height: 1.5)))),
        FilledButton.icon(
            icon: const Icon(Icons.sync),
            label: Text(t('تفعيل المزامنة (هذا هو الجهاز الأول)|Enable sync (this is the first device)')),
            onPressed: busy || !owner ? null : () async {
              final r = await formDialog(context, t('تفعيل المزامنة|Enable sync'), [
                FD('n', t('اسم هذا الجهاز|This device name'), req: true, init: 'Phone 1'),
                FD('p', t('كلمة مرور المزامنة (8+ أحرف — لا تُستعاد إن ضاعت)|Sync password (8+ chars — cannot be recovered)'), type: 'pass', req: true),
              ]);
              if (r == null) return;
              await _guard(() => SyncEngine.createCompany(deviceName: r['n']!, pass: r['p']!), ok: t('فُعّلت المزامنة ورُفعت اللقطة الأولى ✓|Sync enabled, first snapshot uploaded ✓'));
            }),
        OutlinedButton.icon(
            icon: const Icon(Icons.login),
            label: Text(t('الانضمام إلى شركة موجودة|Join existing company')),
            onPressed: busy || !owner ? null : () async {
              setState(() => busy = true);
              final ok = await joinCompanyFlow(context);
              if (mounted) setState(() => busy = false);
              if (ok) appTick.value++;
            }),
      ] else ...[
        Card(
            child: Column(children: [
          ListTile(
              leading: Icon(SyncEngine.stateNow == 'error' ? Icons.sync_problem : (SyncEngine.stateNow == 'offline' ? Icons.cloud_off : Icons.cloud_sync)),
              title: Text(_stateText()),
              subtitle: Text('${t('هذا الجهاز|This device')}: ${Cfg.get('sync_dev_name')} (${SyncEngine.dev})\n${t('آخر مزامنة ناجحة|Last successful sync')}: ${Cfg.get('sync_last_ok').isEmpty ? t('لم تتم بعد|never') : Cfg.get('sync_last_ok')}'),
              isThreeLine: true),
          if (Cfg.get('sync_last_err').isNotEmpty) ListTile(dense: true, leading: const Icon(Icons.error_outline, color: Colors.red), title: Text(Cfg.get('sync_last_err'), style: const TextStyle(color: Colors.red, fontSize: 13))),
          FutureBuilder<List<int>>(
              future: Future.wait([SyncEngine.pendingCount(), SyncEngine.conflictCount(), SyncEngine.failed().then((v) => v.length)]),
              builder: (c, s) {
                final v = s.data ?? [0, 0, 0];
                return Column(children: [
                  ListTile(dense: true, leading: const Icon(Icons.upload), title: Text('${t('تغييرات بانتظار الرفع|Pending changes')}: ${v[0]}')),
                  ListTile(dense: true, leading: const Icon(Icons.report_problem_outlined), title: Text('${t('عمليات فشل رفعها|Failed uploads')}: ${v[2]}'), onTap: v[2] == 0 ? null : _showFailed),
                  ListTile(dense: true, leading: Icon(Icons.call_split, color: v[1] > 0 ? Colors.orange : null), title: Text('${t('تعارضات تحتاج قرارك|Conflicts needing your decision')}: ${v[1]}'), trailing: const Icon(Icons.chevron_left), onTap: () async {
                    await go(context, const SyncConflictsScreen());
                    if (mounted) setState(() {});
                  }),
                ]);
              }),
          Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(child: FilledButton.icon(icon: const Icon(Icons.sync), label: Text(t('مزامنة الآن|Sync now')), onPressed: busy || SyncEngine.paused ? null : () => _guard(() => SyncEngine.syncNow(), ok: t('اكتملت المزامنة ✓|Sync complete ✓')))),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: busy ? null : () async {
                  await SyncEngine.setPaused(!SyncEngine.paused);
                  setState(() {});
                }, child: Text(SyncEngine.paused ? t('استئناف|Resume') : t('إيقاف مؤقت|Pause'))),
              ])),
          ListTile(dense: true, leading: const Icon(Icons.devices), title: Text(t('الأجهزة المرتبطة وإلغاء جهاز|Linked devices / revoke')), onTap: busy ? null : _showDevices),
          if (owner) ListTile(dense: true, leading: const Icon(Icons.camera), title: Text(t('رفع لقطة جديدة للانضمام|Upload a new join snapshot')), subtitle: Text(Cfg.get('sync_last_snap').isEmpty ? '' : Cfg.get('sync_last_snap')), onTap: busy ? null : () => _guard(SyncEngine.publishSnapshotNow, ok: t('رُفعت اللقطة ✓|Snapshot uploaded ✓'))),
          if (owner) ListTile(dense: true, leading: const Icon(Icons.sync_disabled, color: Colors.red), title: Text(t('إيقاف المزامنة على هذا الجهاز|Turn sync off on this device'), style: const TextStyle(color: Colors.red)), onTap: busy ? null : () async {
            if (!await ask(context, t('تبقى بياناتك محليًا ولا يُحذف شيء من Drive. متابعة؟|Your data stays local and nothing is deleted from Drive. Continue?'))) return;
            await SyncEngine.turnOff();
            setState(() {});
          }),
        ])),
        Padding(padding: const EdgeInsets.all(8), child: Text(t('ترقيم الفواتير والسندات يتضمن رمز الجهاز لمنع التكرار بين الأجهزة. القيود المحاسبية لا تُدمج عشوائيًا: أي تعارض يُحفظ بنسختيه ويظهر لك.|Invoice/voucher numbers include a device code to avoid duplicates. Accounting data is never merged blindly: any conflict is kept in both versions and shown to you.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
      ],
    ];
  }

  Widget _banner(String m, Color c) => Card(color: c.withOpacity(0.15), child: Padding(padding: const EdgeInsets.all(12), child: Text(m)));

  Future<void> _showFailed() async {
    final rows = await SyncEngine.failed();
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        builder: (c) => ListView(padding: const EdgeInsets.all(12), children: [
              Text(t('عمليات لم تُرفع (ستُعاد المحاولة تلقائيًا ولا تُفقد)|Operations not uploaded (retried automatically, never lost)'), style: Theme.of(c).textTheme.titleSmall),
              for (final r in rows) ListTile(dense: true, title: Text('#${r['seq']}  ${r['tries']}×'), subtitle: Text('${r['err']}')),
            ]));
  }

  Future<void> _showDevices() async {
    setState(() => busy = true);
    try {
      devs = await SyncEngine.devices();
    } catch (e) {
      if (mounted) toast(context, GoogleSync.explain(e), err: true);
    }
    if (mounted) setState(() => busy = false);
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        builder: (c) => ListView(padding: const EdgeInsets.all(12), children: [
              Text(t('الأجهزة|Devices'), style: Theme.of(c).textTheme.titleSmall),
              for (final d in devs ?? const <Rw>[])
                ListTile(
                  leading: Icon(d['me'] == true ? Icons.smartphone : Icons.phone_android),
                  title: Text('${d['name']}${d['me'] == true ? ' (${t('هذا الجهاز|this device')})' : ''}'),
                  subtitle: Text('${d['dev']} · ${t('آخر ظهور|last seen')}: ${d['seen']}'),
                  trailing: d['me'] == true || Session.role != 'owner' ? null : TextButton(onPressed: () async {
                    Navigator.pop(c);
                    if (!await ask(context, t('إلغاء هذا الجهاز؟ سيتوقف عن المزامنة عند اتصاله. لتأمين كامل غيّر كلمة مرور المزامنة (غير مدعوم بعد).|Revoke this device? It stops syncing when it connects. For full security change the sync password (not yet supported).'))) return;
                    await _guard(() => SyncEngine.revoke('${d['dev']}'), ok: t('أُلغي الجهاز|Device revoked'));
                  }, child: Text(t('إلغاء|Revoke'))),
                ),
            ]));
  }

  // ───────────── النسخ الاحتياطي على Drive ─────────────
  List<Widget> _backupSection(bool owner) => [
        section(context, t('النسخ الاحتياطي على Drive (منفصل عن المزامنة)|Drive backup (separate from sync)')),
        Card(
            child: Column(children: [
          ListTile(
              dense: true,
              leading: const Icon(Icons.cloud_done),
              title: Text(Cfg.get('g_last_sync').isEmpty ? t('لم تُرفع نسخة بعد|No backup uploaded yet') : '${t('آخر رفع مؤكَّد|Last confirmed upload')}: ${Cfg.get('g_last_sync')}'),
              subtitle: Text(Cfg.get('g_last_name').isEmpty ? '' : '${Cfg.get('g_last_name')} · ${_sz(int.tryParse(Cfg.get('g_last_size')) ?? 0)}')),
          if (Cfg.get('g_warn').isNotEmpty) ListTile(dense: true, leading: const Icon(Icons.warning_amber, color: Colors.orange), title: Text(Cfg.get('g_warn'), style: const TextStyle(fontSize: 12))),
          SwitchListTile(
              dense: true,
              title: Text(t('رفع تلقائي يوميًا عند توفر الإنترنت|Auto upload daily when online')),
              value: Cfg.on('g_auto'),
              onChanged: (v) async {
                await Cfg.set('g_auto', v ? '1' : '0');
                setState(() {});
              }),
          ListTile(
              dense: true,
              title: Text('${t('الاحتفاظ بآخر|Keep last')} ${GoogleSync.keep} ${t('نسخة|backups')}'),
              trailing: const Icon(Icons.edit, size: 18),
              onTap: !owner ? null : () async {
                final r = await formDialog(context, t('عدد النسخ المحتفَظ بها (3–60)|Backups to keep (3–60)'), [FD('k', t('العدد|Count'), type: 'num', init: '${GoogleSync.keep}', req: true)]);
                if (r == null) return;
                await Cfg.set('g_keep', '${(int.tryParse(r['k']!) ?? 10).clamp(3, 60)}');
                setState(() {});
              }),
          Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(child: FilledButton.icon(icon: const Icon(Icons.cloud_upload), label: Text(t('رفع نسخة الآن|Upload now')), onPressed: busy || !owner ? null : () => _guard(() async {
                      await GoogleSync.uploadNow();
                      files = await GoogleSync.list();
                    }, ok: t('تم الرفع وأكدته Google ✓|Uploaded and confirmed by Google ✓')))),
                const SizedBox(width: 8),
                OutlinedButton.icon(icon: const Icon(Icons.refresh), label: Text(t('عرض|List')), onPressed: busy ? null : () => _guard(() async => files = await GoogleSync.list())),
              ])),
        ])),
        if (files != null && files!.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(t('لا توجد نسخ على Drive بعد.|No backups on Drive yet.'))),
        for (final f in files ?? const <DriveFile>[])
          ListTile(
            leading: const Icon(Icons.cloud_done),
            title: Text(f.name),
            subtitle: Text('${f.created.replaceFirst('T', ' ').split('.').first} · ${_sz(f.size)}'),
            onTap: busy || !owner ? null : () async {
              final r = await formDialog(context, t('كلمة مرور النسخة|Backup password'), [FD('p', t('كلمة المرور|Password'), type: 'pass', req: true)]);
              if (r == null || !mounted) return;
              if (!await ask(context, t('ستُستبدل كل البيانات الحالية بهذه النسخة (مع نسخة أمان قبل ذلك). متابعة؟|All current data will be replaced by this backup (a safety backup is taken first). Continue?')) || !mounted) return;
              await _guard(() async {
                await GoogleSync.restore(f, r['p']!);
                appTick.value++;
              }, ok: t('تمت الاستعادة|Restored'));
            },
            onLongPress: busy || !owner ? null : () async {
              if (!await ask(context, t('حذف هذه النسخة من Drive؟|Delete this backup from Drive?'))) return;
              await _guard(() async {
                await GoogleSync.delete(f);
                files = await GoogleSync.list();
              });
            },
          ),
      ];

  Widget _copyRow(BuildContext c, String k, String v) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(k, style: const TextStyle(fontSize: 12)),
        subtitle: SelectableText(v, textDirection: TextDirection.ltr),
        trailing: IconButton(icon: const Icon(Icons.copy, size: 18), onPressed: () {
          Clipboard.setData(ClipboardData(text: v));
          toast(c, t('تم النسخ|Copied'));
        }),
      );
}

/// شاشة التعارضات: كل تعارض يحفظ النسخة المحلية والنسخة الواردة؛ القرار لك
class SyncConflictsScreen extends StatefulWidget {
  const SyncConflictsScreen({super.key});
  @override
  State<SyncConflictsScreen> createState() => _ConfState();
}

class _ConfState extends State<SyncConflictsScreen> {
  List<Rw> rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    rows = await SyncEngine.conflicts();
    if (mounted) setState(() {});
  }

  Future<void> _do(Rw r, String choice) async {
    try {
      await SyncEngine.resolve(r['id'] as int, choice);
      appTick.value++;
    } catch (e) {
      if (mounted) toast(context, GoogleSync.explain(e), err: true);
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('تعارضات المزامنة|Sync conflicts'))),
      body: rows.isEmpty
          ? Center(child: Text(t('لا توجد تعارضات ✓|No conflicts ✓')))
          : ListView(padding: const EdgeInsets.all(10), children: [
              for (final r in rows)
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['tbl']} · ${r['field']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          if ('${r['field']}'.startsWith('!')) ...[
                            Text('${r['field']}' == '!unbalanced' ? t('قيد غير متوازن بعد الدمج — عالجه بقيد عكسي موثّق.|Unbalanced entry after merge — fix with a documented reversal.') : ('${r['field']}' == '!double_reversal' ? t('عُكس القيد نفسه على جهازين — راجع القيدين العكسيين وأبقِ واحدًا.|Same entry reversed on two devices — review both reversals and keep one.') : '${r['local_v']}'), style: const TextStyle(fontSize: 13)),
                            Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: () => _do(r, 'dismiss'), child: Text(t('تم الاطلاع|Acknowledge')))),
                          ] else if ('${r['field']}' == '*deleted*') ...[
                            Text(t('حُذف هذا السجل على جهاز آخر بينما عدّلته هنا.|This record was deleted on another device while you edited it here.')),
                            Wrap(spacing: 8, children: [
                              FilledButton(onPressed: () => _do(r, 'keep'), child: Text(t('إبقاء سجلي|Keep mine'))),
                              OutlinedButton(onPressed: () => _do(r, 'delete'), child: Text(t('حذفه|Delete'))),
                            ]),
                          ] else ...[
                            Text('${t('قيمتي|Mine')}: ${r['local_v']}\n${t('القيمة الواردة|Incoming')}: ${r['remote_v']}   (${r['dev']})'),
                            Wrap(spacing: 8, children: [
                              FilledButton(onPressed: () => _do(r, 'mine'), child: Text(t('اعتماد قيمتي|Use mine'))),
                              OutlinedButton(onPressed: () => _do(r, 'theirs'), child: Text(t('اعتماد الواردة|Use incoming'))),
                            ]),
                          ],
                        ]))),
            ]),
    );
  }
}
