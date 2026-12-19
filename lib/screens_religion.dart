// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'db.dart';
import 'ui_kit.dart';

class ReligionScreen extends StatelessWidget {
  const ReligionScreen({super.key});
  @override
  Widget build(BuildContext context) {
    Widget tile(IconData i, String title, String sub, Widget Function() to) => Card(child: ListTile(leading: CircleAvatar(child: Icon(i)), title: Text(title), subtitle: Text(sub), trailing: const Icon(Icons.chevron_left), onTap: () => go(context, to())));
    return Scaffold(
      appBar: AppBar(title: Text(t('قسم الديانة|Religion'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        tile(Icons.menu_book, t('القرآن الكريم|Holy Quran'), t('سور مختارة + رابط المصحف كاملًا|Selected surahs + link to the full Mushaf'), () => const QuranScreen()),
        tile(Icons.wb_sunny, t('أذكار الصباح|Morning adhkar'), t('اضغط على الذكر لتنقص مرات التكرار|Tap a dhikr to count down'), () => const AdhkarScreen(morning: true)),
        tile(Icons.nights_stay, t('أذكار المساء|Evening adhkar'), t('اضغط على الذكر لتنقص مرات التكرار|Tap a dhikr to count down'), () => const AdhkarScreen(morning: false)),
        tile(Icons.radio_button_checked, t('المسبحة|Tasbih'), t('عدّاد مع هدف وإعادة|Counter with target & reset'), () => const TasbihScreen()),
        Padding(padding: const EdgeInsets.all(12), child: Text(t('هذا القسم يعمل دون إنترنت ومنفصل تمامًا عن البيانات المحاسبية.|This section works offline and is fully separate from accounting data.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
      ]),
    );
  }
}

// ───────────────────────── القرآن الكريم (سور مختارة) ─────────────────────────
class _Surah {
  final String name;
  final bool basmala;
  final List<String> verses;
  const _Surah(this.name, this.basmala, this.verses);
}

const _basmala = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

const _surahs = <_Surah>[
  _Surah('الفاتحة', false, [
    'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
    'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ',
    'الرَّحْمَٰنِ الرَّحِيمِ',
    'مَالِكِ يَوْمِ الدِّينِ',
    'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ',
    'اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ',
    'صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ',
  ]),
  _Surah('آية الكرسي (البقرة: 255)', false, [
    'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ',
  ]),
  _Surah('الإخلاص', true, [
    'قُلْ هُوَ اللَّهُ أَحَدٌ',
    'اللَّهُ الصَّمَدُ',
    'لَمْ يَلِدْ وَلَمْ يُولَدْ',
    'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
  ]),
  _Surah('الفلق', true, [
    'قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ',
    'مِن شَرِّ مَا خَلَقَ',
    'وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ',
    'وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ',
    'وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ',
  ]),
  _Surah('الناس', true, [
    'قُلْ أَعُوذُ بِرَبِّ النَّاسِ',
    'مَلِكِ النَّاسِ',
    'إِلَٰهِ النَّاسِ',
    'مِن شَرِّ الْوَسْوَاسِ الْخَنَّاسِ',
    'الَّذِي يُوَسْوِسُ فِي صُدُورِ النَّاسِ',
    'مِنَ الْجِنَّةِ وَالنَّاسِ',
  ]),
  _Surah('الكوثر', true, [
    'إِنَّا أَعْطَيْنَاكَ الْكَوْثَرَ',
    'فَصَلِّ لِرَبِّكَ وَانْحَرْ',
    'إِنَّ شَانِئَكَ هُوَ الْأَبْتَرُ',
  ]),
  _Surah('العصر', true, [
    'وَالْعَصْرِ',
    'إِنَّ الْإِنسَانَ لَفِي خُسْرٍ',
    'إِلَّا الَّذِينَ آمَنُوا وَعَمِلُوا الصَّالِحَاتِ وَتَوَاصَوْا بِالْحَقِّ وَتَوَاصَوْا بِالصَّبْرِ',
  ]),
  _Surah('الكافرون', true, [
    'قُلْ يَا أَيُّهَا الْكَافِرُونَ',
    'لَا أَعْبُدُ مَا تَعْبُدُونَ',
    'وَلَا أَنتُمْ عَابِدُونَ مَا أَعْبُدُ',
    'وَلَا أَنَا عَابِدٌ مَّا عَبَدتُّمْ',
    'وَلَا أَنتُمْ عَابِدُونَ مَا أَعْبُدُ',
    'لَكُمْ دِينُكُمْ وَلِيَ دِينِ',
  ]),
  _Surah('النصر', true, [
    'إِذَا جَاءَ نَصْرُ اللَّهِ وَالْفَتْحُ',
    'وَرَأَيْتَ النَّاسَ يَدْخُلُونَ فِي دِينِ اللَّهِ أَفْوَاجًا',
    'فَسَبِّحْ بِحَمْدِ رَبِّكَ وَاسْتَغْفِرْهُ ۚ إِنَّهُ كَانَ تَوَّابًا',
  ]),
];

class QuranScreen extends StatelessWidget {
  const QuranScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('القرآن الكريم|Holy Quran'))),
      body: ListView(children: [
        Padding(padding: const EdgeInsets.all(12), child: Text(t('هذه سور مختارة. للمصحف الكامل بالرسم العثماني استخدم الرابط أدناه أو تطبيق مصحف معتمد، وراجع النص دائمًا على مصحف موثوق.|Selected surahs. For the complete Mushaf use the link below or a verified Mushaf app, and always verify against a trusted copy.'), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor))),
        for (var i = 0; i < _surahs.length; i++)
          ListTile(leading: CircleAvatar(child: Text('${i + 1}')), title: Text(_surahs[i].name), subtitle: Text('${_surahs[i].verses.length} ${t('آية|verses')}'), onTap: () => go(context, SurahView(_surahs[i]))),
        Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: Text(t('فتح المصحف كاملًا (يتطلب إنترنت)|Open the full Mushaf (needs internet)')),
                onPressed: () => run(context, () async {
                      final ok = await launchUrl(Uri.parse('https://quran.com/ar'), mode: LaunchMode.externalApplication);
                      if (!ok) throw Exception(t('تعذر فتح الرابط|Could not open the link'));
                    }))),
      ]),
    );
  }
}

class SurahView extends StatefulWidget {
  final _Surah s;
  const SurahView(this.s, {super.key});
  @override
  State<SurahView> createState() => _SurahViewState();
}

class _SurahViewState extends State<SurahView> {
  double size = Cfg.num('quran_font', 26);

  void _set(double v) {
    setState(() => size = v.clamp(18, 44).toDouble());
    Cfg.set('quran_font', '$size');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final spans = <InlineSpan>[];
    for (var i = 0; i < s.verses.length; i++) {
      spans.add(TextSpan(text: s.verses[i]));
      if (s.verses.length > 1) spans.add(TextSpan(text: ' ﴿${i + 1}﴾ ', style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: size * 0.75)));
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.name), actions: [
        IconButton(icon: const Icon(Icons.text_decrease), onPressed: () => _set(size - 2)),
        IconButton(icon: const Icon(Icons.text_increase), onPressed: () => _set(size + 2)),
      ]),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (s.basmala) Center(child: Text(_basmala, style: TextStyle(fontSize: size, height: 2.0, fontWeight: FontWeight.w600))),
          if (s.basmala) const SizedBox(height: 10),
          Text.rich(TextSpan(children: spans), textAlign: TextAlign.justify, style: TextStyle(fontSize: size, height: 2.1)),
        ]),
      ),
    );
  }
}

// ───────────────────────── الأذكار ─────────────────────────
class _Z {
  final String text;
  final int n;
  const _Z(this.text, this.n);
}

const _morning = <_Z>[
  _Z('اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ (آية الكرسي)', 1),
  _Z('قُلْ هُوَ اللَّهُ أَحَدٌ... وَقُلْ أَعُوذُ بِرَبِّ الْفَلَقِ... وَقُلْ أَعُوذُ بِرَبِّ النَّاسِ (الإخلاص والمعوذتان)', 3),
  _Z('أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ، رَبِّ أَسْأَلُكَ خَيْرَ مَا فِي هَذَا الْيَوْمِ وَخَيْرَ مَا بَعْدَهُ، وَأَعُوذُ بِكَ مِنْ شَرِّ مَا فِي هَذَا الْيَوْمِ وَشَرِّ مَا بَعْدَهُ، رَبِّ أَعُوذُ بِكَ مِنَ الْكَسَلِ وَسُوءِ الْكِبَرِ، رَبِّ أَعُوذُ بِكَ مِنْ عَذَابٍ فِي النَّارِ وَعَذَابٍ فِي الْقَبْرِ', 1),
  _Z('اللَّهُمَّ بِكَ أَصْبَحْنَا، وَبِكَ أَمْسَيْنَا، وَبِكَ نَحْيَا، وَبِكَ نَمُوتُ، وَإِلَيْكَ النُّشُورُ', 1),
  _Z('اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ، خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ، أَعُوذُ بِكَ مِنْ شَرِّ مَا صَنَعْتُ، أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ، وَأَبُوءُ بِذَنْبِي فَاغْفِرْ لِي فَإِنَّهُ لَا يَغْفِرُ الذُّنُوبَ إِلَّا أَنْتَ (سيد الاستغفار)', 1),
  _Z('اللَّهُمَّ مَا أَصْبَحَ بِي مِنْ نِعْمَةٍ أَوْ بِأَحَدٍ مِنْ خَلْقِكَ فَمِنْكَ وَحْدَكَ لَا شَرِيكَ لَكَ، فَلَكَ الْحَمْدُ وَلَكَ الشُّكْرُ', 1),
  _Z('اللَّهُمَّ عَافِنِي فِي بَدَنِي، اللَّهُمَّ عَافِنِي فِي سَمْعِي، اللَّهُمَّ عَافِنِي فِي بَصَرِي، لَا إِلَهَ إِلَّا أَنْتَ', 3),
  _Z('اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنَ الْكُفْرِ، وَالْفَقْرِ، وَأَعُوذُ بِكَ مِنْ عَذَابِ الْقَبْرِ، لَا إِلَهَ إِلَّا أَنْتَ', 3),
  _Z('رَضِيتُ بِاللَّهِ رَبًّا، وَبِالْإِسْلَامِ دِينًا، وَبِمُحَمَّدٍ صلى الله عليه وسلم نَبِيًّا', 3),
  _Z('بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ', 3),
  _Z('حَسْبِيَ اللَّهُ لَا إِلَهَ إِلَّا هُوَ عَلَيْهِ تَوَكَّلْتُ وَهُوَ رَبُّ الْعَرْشِ الْعَظِيمِ', 7),
  _Z('سُبْحَانَ اللَّهِ وَبِحَمْدِهِ', 100),
  _Z('لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ', 10),
  _Z('أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ', 100),
  _Z('اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ', 10),
];

const _evening = <_Z>[
  _Z('اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ (آية الكرسي)', 1),
  _Z('قُلْ هُوَ اللَّهُ أَحَدٌ... وَقُلْ أَعُوذُ بِرَبِّ الْفَلَقِ... وَقُلْ أَعُوذُ بِرَبِّ النَّاسِ (الإخلاص والمعوذتان)', 3),
  _Z('أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ، رَبِّ أَسْأَلُكَ خَيْرَ مَا فِي هَذِهِ اللَّيْلَةِ وَخَيْرَ مَا بَعْدَهَا، وَأَعُوذُ بِكَ مِنْ شَرِّ مَا فِي هَذِهِ اللَّيْلَةِ وَشَرِّ مَا بَعْدَهَا، رَبِّ أَعُوذُ بِكَ مِنَ الْكَسَلِ وَسُوءِ الْكِبَرِ، رَبِّ أَعُوذُ بِكَ مِنْ عَذَابٍ فِي النَّارِ وَعَذَابٍ فِي الْقَبْرِ', 1),
  _Z('اللَّهُمَّ بِكَ أَمْسَيْنَا، وَبِكَ أَصْبَحْنَا، وَبِكَ نَحْيَا، وَبِكَ نَمُوتُ، وَإِلَيْكَ الْمَصِيرُ', 1),
  _Z('اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ، خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ، أَعُوذُ بِكَ مِنْ شَرِّ مَا صَنَعْتُ، أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ، وَأَبُوءُ بِذَنْبِي فَاغْفِرْ لِي فَإِنَّهُ لَا يَغْفِرُ الذُّنُوبَ إِلَّا أَنْتَ (سيد الاستغفار)', 1),
  _Z('اللَّهُمَّ مَا أَمْسَى بِي مِنْ نِعْمَةٍ أَوْ بِأَحَدٍ مِنْ خَلْقِكَ فَمِنْكَ وَحْدَكَ لَا شَرِيكَ لَكَ، فَلَكَ الْحَمْدُ وَلَكَ الشُّكْرُ', 1),
  _Z('أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ', 3),
  _Z('اللَّهُمَّ عَافِنِي فِي بَدَنِي، اللَّهُمَّ عَافِنِي فِي سَمْعِي، اللَّهُمَّ عَافِنِي فِي بَصَرِي، لَا إِلَهَ إِلَّا أَنْتَ', 3),
  _Z('رَضِيتُ بِاللَّهِ رَبًّا، وَبِالْإِسْلَامِ دِينًا، وَبِمُحَمَّدٍ صلى الله عليه وسلم نَبِيًّا', 3),
  _Z('بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ', 3),
  _Z('حَسْبِيَ اللَّهُ لَا إِلَهَ إِلَّا هُوَ عَلَيْهِ تَوَكَّلْتُ وَهُوَ رَبُّ الْعَرْشِ الْعَظِيمِ', 7),
  _Z('سُبْحَانَ اللَّهِ وَبِحَمْدِهِ', 100),
  _Z('لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ', 10),
  _Z('أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ', 100),
  _Z('اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ', 10),
];

class AdhkarScreen extends StatefulWidget {
  final bool morning;
  const AdhkarScreen({super.key, required this.morning});
  @override
  State<AdhkarScreen> createState() => _AdhkarState();
}

class _AdhkarState extends State<AdhkarScreen> {
  late List<int> left;
  double size = Cfg.num('adhkar_font', 20);

  List<_Z> get items => widget.morning ? _morning : _evening;

  @override
  void initState() {
    super.initState();
    left = [for (final z in items) z.n];
  }

  @override
  Widget build(BuildContext context) {
    final done = left.where((e) => e == 0).length;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.morning ? t('أذكار الصباح|Morning adhkar') : t('أذكار المساء|Evening adhkar')), actions: [
        IconButton(icon: const Icon(Icons.text_decrease), onPressed: () => setState(() => size = (size - 2).clamp(14, 36).toDouble())),
        IconButton(icon: const Icon(Icons.text_increase), onPressed: () => setState(() => size = (size + 2).clamp(14, 36).toDouble())),
        IconButton(
            tooltip: t('إعادة الكل|Reset all'),
            icon: const Icon(Icons.restart_alt),
            onPressed: () => setState(() {
                  left = [for (final z in items) z.n];
                })),
      ]),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(children: [
          LinearProgressIndicator(value: done / items.length),
          Padding(padding: const EdgeInsets.all(8), child: Text('${t('أُنجز|Done')} $done / ${items.length}')),
          Expanded(
              child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final z = items[i];
                    final finished = left[i] == 0;
                    return Card(
                        color: finished ? cs.primaryContainer.withOpacity(0.5) : null,
                        child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: finished
                                ? null
                                : () {
                                    setState(() => left[i]--);
                                    if (left[i] == 0) {
                                      sfx(kind: 'done');
                                      HapticFeedback.mediumImpact();
                                    } else {
                                      sfx();
                                    }
                                  },
                            child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(z.text, style: TextStyle(fontSize: size, height: 1.9)),
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    Icon(finished ? Icons.check_circle : Icons.touch_app, color: finished ? Colors.green : cs.primary, size: 20),
                                    const SizedBox(width: 6),
                                    Text(finished ? t('تم|Done') : '${t('المتبقي|Left')}: ${left[i]} ${t('من|of')} ${z.n}'),
                                  ]),
                                ]))));
                  })),
        ]),
      ),
    );
  }
}

// ───────────────────────── المسبحة ─────────────────────────
class TasbihScreen extends StatefulWidget {
  const TasbihScreen({super.key});
  @override
  State<TasbihScreen> createState() => _TasbihState();
}

class _TasbihState extends State<TasbihScreen> {
  static const phrases = [
    'سُبْحَانَ اللَّهِ',
    'الْحَمْدُ لِلَّهِ',
    'اللَّهُ أَكْبَرُ',
    'لَا إِلَهَ إِلَّا اللَّهُ',
    'أَسْتَغْفِرُ اللَّهَ',
    'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
    'اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ',
  ];
  int count = Cfg.num('tasbih_n').toInt();
  int total = Cfg.num('tasbih_total').toInt();
  int rounds = Cfg.num('tasbih_rounds').toInt();
  int target = Cfg.num('tasbih_target', 33).toInt();
  int di = Cfg.num('tasbih_i').toInt().clamp(0, phrases.length - 1).toInt();

  void _save() {
    Cfg.set('tasbih_n', '$count');
    Cfg.set('tasbih_total', '$total');
    Cfg.set('tasbih_rounds', '$rounds');
    Cfg.set('tasbih_target', '$target');
    Cfg.set('tasbih_i', '$di');
  }

  void _tap() {
    setState(() {
      count++;
      total++;
      if (count >= target) {
        rounds++;
        count = 0;
        sfx(kind: 'done');
        HapticFeedback.heavyImpact();
      } else {
        sfx();
      }
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('المسبحة|Tasbih')), actions: [
        IconButton(
            tooltip: t('إعادة العدّاد|Reset'),
            icon: const Icon(Icons.restart_alt),
            onPressed: () {
              setState(() {
                count = 0;
                rounds = 0;
              });
              _save();
            }),
      ]),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Center(child: Text(phrases[di], textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, height: 1.8))),
          const SizedBox(height: 14),
          Center(
              child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _tap,
                      child: Container(
                          width: 230,
                          height: 230,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [cs.primary, cs.tertiary]), boxShadow: [BoxShadow(color: cs.primary.withOpacity(0.35), blurRadius: 24, spreadRadius: 2)]),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('$count', style: TextStyle(fontSize: 64, fontWeight: FontWeight.bold, color: cs.onPrimary)),
                            Text('/ $target', style: TextStyle(color: cs.onPrimary.withOpacity(0.85))),
                          ]))))),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            Column(children: [Text('$rounds', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), Text(t('دورات مكتملة|Rounds'))]),
            Column(children: [Text('$total', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), Text(t('إجمالي التسبيحات|Total'))]),
          ]),
          const SizedBox(height: 12),
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            for (final n in [33, 99, 100, 1000])
              ChoiceChip(
                  label: Text('$n'),
                  selected: target == n,
                  onSelected: (_) {
                    setState(() {
                      target = n;
                      count = 0;
                    });
                    _save();
                  }),
          ]),
          const SizedBox(height: 10),
          Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < phrases.length; i++)
              ChoiceChip(
                  label: Text(phrases[i], style: const TextStyle(fontSize: 12)),
                  selected: di == i,
                  onSelected: (_) {
                    setState(() {
                      di = i;
                      count = 0;
                    });
                    _save();
                  }),
          ]),
          const SizedBox(height: 8),
          Center(
              child: TextButton(
                  onPressed: () {
                    setState(() => total = 0);
                    _save();
                  },
                  child: Text(t('تصفير الإجمالي|Reset total')))),
        ]),
      ),
    );
  }
}
