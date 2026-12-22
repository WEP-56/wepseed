import 'dart:math' as math;

enum SeasonKind { spring, summer, autumn, winter }

extension SeasonKindMeta on SeasonKind {
  String get label => switch (this) {
    SeasonKind.spring => '春',
    SeasonKind.summer => '夏',
    SeasonKind.autumn => '秋',
    SeasonKind.winter => '冬',
  };

  String get english => switch (this) {
    SeasonKind.spring => 'Spring',
    SeasonKind.summer => 'Summer',
    SeasonKind.autumn => 'Autumn',
    SeasonKind.winter => 'Winter',
  };

  String get epigraph => switch (this) {
    SeasonKind.spring => '风从纸角吹过，字迹还带着潮意',
    SeasonKind.summer => '白昼拉得很长，适合在阴凉里读慢文章',
    SeasonKind.autumn => '天光落得早了，页边有一点桂花与凉风',
    SeasonKind.winter => '窗外安静，灯下的字比平时更暖',
  };

  String get marginWhisper => switch (this) {
    SeasonKind.spring => '天头批注 · 春光不赶路，读到哪页算哪页',
    SeasonKind.summer => '天头批注 · 蝉声在窗外，纸面留着一片凉荫',
    SeasonKind.autumn => '天头批注 · 秋风翻页，落下一枚银杏书签',
    SeasonKind.winter => '天头批注 · 寒夜读长文，最宜慢火温茶',
  };
}

class SolarTermInfo {
  const SolarTermInfo({
    required this.index,
    required this.id,
    required this.name,
    required this.english,
    required this.season,
    required this.pentads,
    required this.whisper,
  });

  /// 0 = 春分 (0°), ..., 18 = 冬至 (270°), ..., 23 = 惊蛰 (345°).
  final int index;
  final String id;
  final String name;
  final String english;
  final SeasonKind season;

  /// Classical three pentads (初候 / 二候 / 三候).
  final List<String> pentads;
  final String whisper;
}

class MoonPhaseInfo {
  const MoonPhaseInfo({
    required this.index,
    required this.id,
    required this.name,
    required this.english,
    required this.poem,
  });

  final int index;
  final String id;
  final String name;
  final String english;
  final String poem;
}

class MoonSnapshot {
  const MoonSnapshot({
    required this.phase,
    required this.ageDays,
    required this.fraction,
    required this.illumination,
  });

  final MoonPhaseInfo phase;
  final double ageDays;

  /// 0.0 = New Moon, 0.25 = First Quarter, 0.5 = Full Moon, 0.75 = Last Quarter.
  final double fraction;

  /// 0.0..1.0 illuminated disc fraction.
  final double illumination;

  int get illuminationPercent => (illumination * 100).round();
}

class ShichenInfo {
  const ShichenInfo({
    required this.branch,
    required this.name,
    required this.span,
    required this.whisper,
  });

  final String branch;
  final String name;
  final String span;
  final String whisper;
}

class SpecialDayInfo {
  const SpecialDayInfo({
    required this.id,
    required this.name,
    required this.english,
    required this.greeting,
    required this.inscription,
    required this.hint,
  });

  final String id;
  final String name;
  final String english;
  final String greeting;
  final String inscription;
  final String hint;
}

class DailySlip {
  const DailySlip({
    required this.suit,
    required this.avoid,
    required this.note,
  });

  final String suit;
  final String avoid;
  final String note;
}

class AlmanacSnapshot {
  const AlmanacSnapshot({
    required this.now,
    required this.season,
    required this.solarTerm,
    required this.nextSolarTerm,
    required this.pentadIndex,
    required this.daysToNextTerm,
    required this.moon,
    required this.shichen,
    required this.specialDay,
    required this.dailySlip,
    required this.ganZhiYear,
    required this.isSymmetricTime,
    required this.isWeekend,
  });

  final DateTime now;
  final SeasonKind season;
  final SolarTermInfo solarTerm;
  final SolarTermInfo nextSolarTerm;
  final int pentadIndex;
  final int daysToNextTerm;
  final MoonSnapshot moon;
  final ShichenInfo shichen;
  final SpecialDayInfo? specialDay;
  final DailySlip dailySlip;
  final String ganZhiYear;
  final bool isSymmetricTime;
  final bool isWeekend;

  String get currentPentad => solarTerm.pentads[pentadIndex.clamp(0, 2)];

  String get pentadOrdinal => switch (pentadIndex.clamp(0, 2)) {
    0 => '初候',
    1 => '二候',
    _ => '三候',
  };

  static AlmanacSnapshot forDate(DateTime dateTime) {
    final lon = solarLongitudeDeg(dateTime);
    final termIdx = (lon / 15.0).floor() % 24;
    final term = kSolarTerms[termIdx];
    final nextTerm = kSolarTerms[(termIdx + 1) % 24];
    final offsetDeg = lon - termIdx * 15.0;
    final pentadIdx = (offsetDeg / 5.0).floor().clamp(0, 2);
    final remainingDeg = 15.0 - offsetDeg;
    final daysLeft = (remainingDeg / 0.9856).ceil().clamp(1, 16);

    final moon = moonSnapshotFor(dateTime);
    final shichen = shichenForHour(dateTime.hour);
    final specialDay = specialDayFor(dateTime, term);
    final slip = dailySlipFor(dateTime);
    final ganZhi = ganZhiYearFor(dateTime.year);

    final h = dateTime.hour;
    final m = dateTime.minute;
    final hStr = h.toString().padLeft(2, '0');
    final mStr = m.toString().padLeft(2, '0');
    final palindrome = hStr[0] == mStr[1] && hStr[1] == mStr[0];
    final sameDigits = h == m;
    final symmetric = palindrome || sameDigits || m == 0 || m == 30;

    return AlmanacSnapshot(
      now: dateTime,
      season: term.season,
      solarTerm: term,
      nextSolarTerm: nextTerm,
      pentadIndex: pentadIdx,
      daysToNextTerm: daysLeft,
      moon: moon,
      shichen: shichen,
      specialDay: specialDay,
      dailySlip: slip,
      ganZhiYear: ganZhi,
      isSymmetricTime: symmetric,
      isWeekend:
          dateTime.weekday == DateTime.saturday ||
          dateTime.weekday == DateTime.sunday,
    );
  }
}

/// Ordered by ecliptic solar longitude (0° = 春分 .. 345° = 惊蛰).
const List<SolarTermInfo> kSolarTerms = [
  SolarTermInfo(
    index: 0,
    id: 'term_chunfen',
    name: '春分',
    english: 'Vernal Equinox',
    season: SeasonKind.spring,
    pentads: ['玄鸟至', '雷乃发声', '始电'],
    whisper: '昼夜平分，适合把一半时间留给沉默',
  ),
  SolarTermInfo(
    index: 1,
    id: 'term_qingming',
    name: '清明',
    english: 'Pure Brightness',
    season: SeasonKind.spring,
    pentads: ['桐始华', '田鼠化为鴽', '虹始见'],
    whisper: '天清气明，翻开一篇写得很诚实的字',
  ),
  SolarTermInfo(
    index: 2,
    id: 'term_guyu',
    name: '谷雨',
    english: 'Grain Rain',
    season: SeasonKind.spring,
    pentads: ['萍始生', '鸣鸠拂其羽', '戴胜降于桑'],
    whisper: '雨生百谷，也生出一点慢慢读完的耐心',
  ),
  SolarTermInfo(
    index: 3,
    id: 'term_lixia',
    name: '立夏',
    english: 'Start of Summer',
    season: SeasonKind.summer,
    pentads: ['蝼蝈鸣', '蚯蚓出', '王瓜生'],
    whisper: '草木开始丰茂，信息流也可以留白',
  ),
  SolarTermInfo(
    index: 4,
    id: 'term_xiaoman',
    name: '小满',
    english: 'Grain Buds',
    season: SeasonKind.summer,
    pentads: ['苦菜秀', '靡草死', '麦秋至'],
    whisper: '将满未满，刚刚好是阅读最舒服的分寸',
  ),
  SolarTermInfo(
    index: 5,
    id: 'term_mangzhong',
    name: '芒种',
    english: 'Grain in Ear',
    season: SeasonKind.summer,
    pentads: ['螳螂生', '鵙始鸣', '反舌无声'],
    whisper: '忙着播种的日子，也别忘了给自己留十分钟',
  ),
  SolarTermInfo(
    index: 6,
    id: 'term_xiazhi',
    name: '夏至',
    english: 'Summer Solstice',
    season: SeasonKind.summer,
    pentads: ['鹿角解', '蜩始鸣', '半夏生'],
    whisper: '白昼最盛，光影落在纸页上久久不退',
  ),
  SolarTermInfo(
    index: 7,
    id: 'term_xiaoshu',
    name: '小暑',
    english: 'Minor Heat',
    season: SeasonKind.summer,
    pentads: ['温风至', '蟋蟀居宇', '鹰始鸷'],
    whisper: '温风至，宜静坐，宜读几段不急不躁的观察',
  ),
  SolarTermInfo(
    index: 8,
    id: 'term_dashu',
    name: '大暑',
    english: 'Major Heat',
    season: SeasonKind.summer,
    pentads: ['腐草为萤', '土润溽暑', '大雨时行'],
    whisper: '腐草为萤，夜里翻页像借了一点萤火',
  ),
  SolarTermInfo(
    index: 9,
    id: 'term_liqiu',
    name: '立秋',
    english: 'Start of Autumn',
    season: SeasonKind.autumn,
    pentads: ['凉风至', '白露生', '寒蝉鸣'],
    whisper: '暑气未散，风里已经夹了一丝秋意',
  ),
  SolarTermInfo(
    index: 10,
    id: 'term_chushu',
    name: '处暑',
    english: 'End of Heat',
    season: SeasonKind.autumn,
    pentads: ['鹰乃祭鸟', '天地始肃', '禾乃登'],
    whisper: '暑热止于此处，思绪慢慢清澈下来',
  ),
  SolarTermInfo(
    index: 11,
    id: 'term_bailu',
    name: '白露',
    english: 'White Dew',
    season: SeasonKind.autumn,
    pentads: ['鸿雁来', '玄鸟归', '群鸟养羞'],
    whisper: '清晨添凉，适合捧一杯热饮把长文读完',
  ),
  SolarTermInfo(
    index: 12,
    id: 'term_qiufen',
    name: '秋分',
    english: 'Autumnal Equinox',
    season: SeasonKind.autumn,
    pentads: ['雷始收声', '蛰虫坯户', '水始涸'],
    whisper: '光暗各半，旧收藏里或许藏着今天需要的句子',
  ),
  SolarTermInfo(
    index: 13,
    id: 'term_hanlu',
    name: '寒露',
    english: 'Cold Dew',
    season: SeasonKind.autumn,
    pentads: ['鸿雁来宾', '雀入大水为蛤', '菊有黄华'],
    whisper: '露气渐寒，纸面上的墨色显得更沉静',
  ),
  SolarTermInfo(
    index: 14,
    id: 'term_shuangjiang',
    name: '霜降',
    english: 'Frost\'s Descent',
    season: SeasonKind.autumn,
    pentads: ['豺乃祭兽', '草木黄落', '蛰虫咸俯'],
    whisper: '草木黄落，正是把零散念头收拢成册的时候',
  ),
  SolarTermInfo(
    index: 15,
    id: 'term_lidong',
    name: '立冬',
    english: 'Start of Winter',
    season: SeasonKind.winter,
    pentads: ['水始冰', '地始冻', '雉入大水为蜃'],
    whisper: '万物收藏，这一页也悄悄为你存着',
  ),
  SolarTermInfo(
    index: 16,
    id: 'term_xiaoxue',
    name: '小雪',
    english: 'Minor Snow',
    season: SeasonKind.winter,
    pentads: ['虹藏不见', '天气上升地气下降', '闭塞而成冬'],
    whisper: '天寒微雪，适合关掉喧嚣读一篇慢写',
  ),
  SolarTermInfo(
    index: 17,
    id: 'term_daxue',
    name: '大雪',
    english: 'Major Snow',
    season: SeasonKind.winter,
    pentads: ['鹖鴠不鸣', '虎始交', '荔挺出'],
    whisper: '雪落无声，翻页的声音便格外清亮',
  ),
  SolarTermInfo(
    index: 18,
    id: 'term_dongzhi',
    name: '冬至',
    english: 'Winter Solstice',
    season: SeasonKind.winter,
    pentads: ['蚯蚓结', '麋角解', '水泉动'],
    whisper: '长夜已极，微阳初生，一灯如豆正宜读书',
  ),
  SolarTermInfo(
    index: 19,
    id: 'term_xiaohan',
    name: '小寒',
    english: 'Minor Cold',
    season: SeasonKind.winter,
    pentads: ['雁北乡', '鹊始巢', '雉始雊'],
    whisper: '旧岁将尽，好文章像炭火一样慢慢烘手',
  ),
  SolarTermInfo(
    index: 20,
    id: 'term_dahan',
    name: '大寒',
    english: 'Major Cold',
    season: SeasonKind.winter,
    pentads: ['鸡始乳', '征鸟厉疾', '水泽腹坚'],
    whisper: '岁末最冷的几天，春意已在纸背悄悄发芽',
  ),
  SolarTermInfo(
    index: 21,
    id: 'term_lichun',
    name: '立春',
    english: 'Start of Spring',
    season: SeasonKind.spring,
    pentads: ['东风解冻', '蛰虫始振', '鱼陟负冰'],
    whisper: '东风解冻，新的一年从这一行字开始',
  ),
  SolarTermInfo(
    index: 22,
    id: 'term_yushui',
    name: '雨水',
    english: 'Rain Water',
    season: SeasonKind.spring,
    pentads: ['獭祭鱼', '鸿雁来', '草木萌动'],
    whisper: '细雨润物，慢慢读比读很多更重要',
  ),
  SolarTermInfo(
    index: 23,
    id: 'term_jingzhe',
    name: '惊蛰',
    english: 'Awakening of Insects',
    season: SeasonKind.spring,
    pentads: ['桃始华', '仓庚鸣', '鹰化为鸠'],
    whisper: '一声春雷，沉睡的灵感和订阅源一起醒来',
  ),
];

const List<MoonPhaseInfo> kMoonPhases = [
  MoonPhaseInfo(
    index: 0,
    id: 'moon_new',
    name: '朔月',
    english: 'New Moon',
    poem: '月隐暗空，正是重新开始一卷的好夜',
  ),
  MoonPhaseInfo(
    index: 1,
    id: 'moon_waxing_crescent',
    name: '蛾眉月',
    english: 'Waxing Crescent',
    poem: '一钩新月挂在檐角，像页眉上极细的注脚',
  ),
  MoonPhaseInfo(
    index: 2,
    id: 'moon_first_quarter',
    name: '上弦月',
    english: 'First Quarter',
    poem: '半轮明月刚刚拉满弓，故事读到一半最动人',
  ),
  MoonPhaseInfo(
    index: 3,
    id: 'moon_waxing_gibbous',
    name: '盈凸月',
    english: 'Waxing Gibbous',
    poem: '月色将圆未圆，字里行间留着一点余韵',
  ),
  MoonPhaseInfo(
    index: 4,
    id: 'moon_full',
    name: '望月',
    english: 'Full Moon',
    poem: '满月照纸，今夜的文字自带清辉',
  ),
  MoonPhaseInfo(
    index: 5,
    id: 'moon_waning_gibbous',
    name: '亏凸月',
    english: 'Waning Gibbous',
    poem: '圆满之后渐渐收敛，适合回味而非追逐',
  ),
  MoonPhaseInfo(
    index: 6,
    id: 'moon_last_quarter',
    name: '下弦月',
    english: 'Last Quarter',
    poem: '后半夜的半枚月亮，陪伴不肯早睡的读者',
  ),
  MoonPhaseInfo(
    index: 7,
    id: 'moon_waning_crescent',
    name: '残月',
    english: 'Waning Crescent',
    poem: '黎明前极薄的一片月光，安静得只剩呼吸',
  ),
];

const List<ShichenInfo> kShichen = [
  ShichenInfo(branch: '子', name: '子时', span: '23:00–01:00', whisper: '夜半万籁俱寂，字句格外清楚'),
  ShichenInfo(branch: '丑', name: '丑时', span: '01:00–03:00', whisper: '灯下独坐，世界缩成一页纸的大小'),
  ShichenInfo(branch: '寅', name: '寅时', span: '03:00–05:00', whisper: '拂晓之前，早醒的人与未眠的人在此相遇'),
  ShichenInfo(branch: '卯', name: '卯时', span: '05:00–07:00', whisper: '晨光初露，今日第一页还带着露水'),
  ShichenInfo(branch: '辰', name: '辰时', span: '07:00–09:00', whisper: '清晨泡茶，顺手看一眼世界发生了什么'),
  ShichenInfo(branch: '巳', name: '巳时', span: '09:00–11:00', whisper: '日色正好，适合收藏一篇留到晚上细读'),
  ShichenInfo(branch: '午', name: '午时', span: '11:00–13:00', whisper: '正午小憩，翻几行短文歇歇眼睛'),
  ShichenInfo(branch: '未', name: '未时', span: '13:00–15:00', whisper: '午后慵懒，最配一篇不急着给结论的慢文'),
  ShichenInfo(branch: '申', name: '申时', span: '15:00–17:00', whisper: '日光斜照桌面，灵感常常在此时敲门'),
  ShichenInfo(branch: '酉', name: '酉时', span: '17:00–19:00', whisper: '日暮归途，一天的喧闹开始退潮'),
  ShichenInfo(branch: '戌', name: '戌时', span: '19:00–21:00', whisper: '华灯初上，把心收回自己的书桌'),
  ShichenInfo(branch: '亥', name: '亥时', span: '21:00–23:00', whisper: '人定夜静，合上今天前再读最后一小段'),
];

const List<SpecialDayInfo> kSpecialDays = [
  SpecialDayInfo(
    id: 'day_new_year',
    name: '元旦',
    english: 'New Year\'s Day',
    greeting: '新岁初页，愿今年读到许多让你心头一亮的字',
    inscription: '一月一日翻开的第一页，空白里装着整整一年的可能。',
    hint: '在新年第一天翻开此页',
  ),
  SpecialDayInfo(
    id: 'day_valentine',
    name: '纸短情长',
    english: 'February 14',
    greeting: '纸短情长，愿你与喜爱的文字久别重逢',
    inscription: '二月十四日，送给自己一篇读完会微笑的文章。',
    hint: '在二月中旬某个温柔的日子来访',
  ),
  SpecialDayInfo(
    id: 'day_leap',
    name: '四年一页',
    english: 'Leap Day',
    greeting: '多出来的一天，理应用来读点“无用”的好东西',
    inscription: '二月二十九日，日历悄悄塞进来的夹页。',
    hint: '只有每四年才会出现的那一天',
  ),
  SpecialDayInfo(
    id: 'day_april_fools',
    name: '纸上玩笑',
    english: 'April Fools',
    greeting: '今天读到太离谱的标题，记得多眨两下眼',
    inscription: '四月一日，连标点符号都可能偷偷互换了位置。',
    hint: '四月的开篇，别太相信一切',
  ),
  SpecialDayInfo(
    id: 'day_world_book',
    name: '爱书之日',
    english: 'World Book Day',
    greeting: '世界读书日，向每一位仍愿慢慢读完长文的人致意',
    inscription: '四月二十三日，所有纸页在这一天微微发亮。',
    hint: '属于书籍与阅读者的那一天',
  ),
  SpecialDayInfo(
    id: 'day_labor',
    name: '歇一页',
    english: 'May Day',
    greeting: '今天不赶进度，只读顺眼的字',
    inscription: '五月一日，把待办折叠起来，夹在书页中间。',
    hint: '五月初夏的第一个假日',
  ),
  SpecialDayInfo(
    id: 'day_museum',
    name: '纸上展厅',
    english: 'Museum Day',
    greeting: '你的订阅源与收藏，本身就是一座私人博物馆',
    inscription: '五月十八日，每一篇被珍藏的文章都是一件展品。',
    hint: '五月里属于博物馆的一天',
  ),
  SpecialDayInfo(
    id: 'day_children',
    name: '保留好奇',
    english: 'Children\'s Day',
    greeting: '愿你永远对陌生领域的第一段话保持好奇',
    inscription: '六月一日，像第一次识字那样看世界。',
    hint: '六月伊始，致未曾长大的好奇心',
  ),
  SpecialDayInfo(
    id: 'day_summer_solstice',
    name: '最长白昼',
    english: 'Midsummer Light',
    greeting: '夏至白昼最长，阳光在纸页上多停留了一会儿',
    inscription: '北半球光阴最盛的一天，连傍晚都舍不得合页。',
    hint: '北半球白昼最漫长的节气之日',
  ),
  SpecialDayInfo(
    id: 'day_midyear',
    name: '年岁过半',
    english: 'Midyear Mark',
    greeting: '这一年刚好翻过半本，回头看看你留下的折角吧',
    inscription: '七月一日，书签夹在全年的正中央。',
    hint: '当一年刚好走过一半的那天',
  ),
  SpecialDayInfo(
    id: 'day_programmer',
    name: '1024 诗',
    english: 'Day of 1024',
    greeting: '十月二十四日，向写代码也写长文的手艺人致敬',
    inscription: '0 与 1 之间，同样能排版出像纸一样安静的阅读器。',
    hint: '十月里属于二进制整数的一天',
  ),
  SpecialDayInfo(
    id: 'day_halloween',
    name: '暗页微光',
    english: 'All Hallows\' Eve',
    greeting: '万圣夜，深色模式里好像藏着一点南瓜灯的余温',
    inscription: '十月三十一日，夜色给每一行字戴上了面具。',
    hint: '十月最后一个神秘的夜晚',
  ),
  SpecialDayInfo(
    id: 'day_solitude',
    name: '独读之乐',
    english: 'November 11',
    greeting: '四个一并排站着，像书架上安静立着的四本书',
    inscription: '十一月十一日，一个人安静读完一篇好文章也是盛大节日。',
    hint: '四个相同的数字并排出现的日子',
  ),
  SpecialDayInfo(
    id: 'day_solstice_night',
    name: '最长之夜',
    english: 'Solstice Night',
    greeting: '冬至夜最长，恰好够你读完那篇一直舍不得点开的长文',
    inscription: '昼短夜长至极，此后每一天光都会多留一点。',
    hint: '北半球黑夜最漫长的节气之日',
  ),
  SpecialDayInfo(
    id: 'day_christmas_eve',
    name: '静夜灯火',
    english: 'Silent Eve',
    greeting: '平安夜，屏幕亮着一点温和的光，祝你今夜安宁',
    inscription: '十二月二十四日，窗外有风，灯下无事。',
    hint: '圣诞前夕的安静夜晚',
  ),
  SpecialDayInfo(
    id: 'day_christmas',
    name: '冬日礼笺',
    english: 'Winter Gift',
    greeting: '十二月二十五日，愿今天有一篇文字像拆开礼物一样惊喜',
    inscription: '系上红丝带的冬日读物，送给坚持阅读的你。',
    hint: '十二月下旬那个挂满冬青的日子',
  ),
  SpecialDayInfo(
    id: 'day_new_year_eve',
    name: '终章与序言',
    english: 'Year\'s End',
    greeting: '今年最后一页了，谢谢你曾在这里安静停留',
    inscription: '十二月三十一日，合上旧卷，明天便是新扉页。',
    hint: '一年的最后一天',
  ),
  SpecialDayInfo(
    id: 'day_friday_13',
    name: '十三号周五',
    english: 'Friday the 13th',
    greeting: '传说不吉利的十三号星期五，反而很适合读点奇闻逸事',
    inscription: '罕见重合的星期五与十三日，被你恰好收入匣中。',
    hint: '当星期五恰好遇上十三号',
  ),
];

const List<DailySlip> kDailySlips = [
  DailySlip(suit: '读一篇超过十分钟的长文', avoid: '只看标题就划走', note: '慢下来的文字，往往藏着真正的答案。'),
  DailySlip(suit: '翻回三个月前收藏的旧文章', avoid: '被未读数字催促', note: '好文章第二次读，像遇见老朋友。'),
  DailySlip(suit: '订阅一个完全陌生领域的源', avoid: '只在熟悉圈子里打转', note: '偶然拐进的小巷，常有意外风景。'),
  DailySlip(suit: '关掉通知，静静看完两页', avoid: '边刷边焦虑', note: '屏幕也能像纸一样不打扰人。'),
  DailySlip(suit: '给喜欢的段落留一点空白发呆', avoid: '急着寻找结论', note: '思考总发生在读完之后的十秒钟里。'),
  DailySlip(suit: '泡一杯热饮配一篇技术或随笔', avoid: '空腹吞下焦虑新闻', note: '阅读的仪式感，有一半来自手边的温度。'),
  DailySlip(suit: '去看看某个久未更新的个人博客', avoid: '忘记独立写作者', note: '缓慢更新的地方，通常字字斟酌。'),
  DailySlip(suit: '试着听一期播客或看一段慢视频', avoid: '让眼睛一直紧绷', note: '换一种感官接收世界，会有新质感。'),
  DailySlip(suit: '取消一个让你疲惫的订阅源', avoid: '勉强自己什么都看', note: '书桌越清爽，留下的字越珍贵。'),
  DailySlip(suit: '把今天最喜欢的一句话记在心里', avoid: '读过即忘不留痕', note: '一句好话足够照亮整个下午。'),
  DailySlip(suit: '在睡前读一篇温柔的散文', avoid: '带着争吵入眠', note: '夜色适合柔软的句号。'),
  DailySlip(suit: '看看网友们对这篇文章的奇思妙想', avoid: '只听一种声音', note: '不同的视角，像给纸页打上侧光。'),
  DailySlip(suit: '从目录刻度跳到最感兴趣的小节', avoid: '被结构束缚', note: '阅读从来不必正襟危坐。'),
  DailySlip(suit: '整理一次收藏夹里的心头好', avoid: '让宝藏蒙尘', note: '拾掇旧藏，本身就是一场小型策展。'),
  DailySlip(suit: '挑一篇带漂亮配图的文章细看', avoid: '忽略构图与留白', note: '文字与画面之间，有呼吸的节奏。'),
  DailySlip(suit: '清晨未完全清醒时读几行短讯', avoid: '一睁眼就陷入喧嚣', note: '温柔的开场决定一天的底色。'),
  DailySlip(suit: '把一篇精彩的文章分享给懂的人', avoid: '独乐而忘言', note: '递出一篇文章，就像递出一枚书签。'),
  DailySlip(suit: '允许自己把一篇读不下去的文直接合上', avoid: '为了读完而读完', note: '书页很大，时间很轻，不必勉强。'),
  DailySlip(suit: '切换到另一种深浅纸色试试手感', avoid: '一成不变', note: '白纸有晨光，墨纸有星夜。'),
  DailySlip(suit: '在通勤或等人的间隙读完一段', avoid: '把碎片交给算法', note: '自己选的订阅，每一分钟都算数。'),
  DailySlip(suit: '重读一篇曾让你驻留很久的文章', avoid: '喜新厌旧', note: '时间变了，同一行字会生出新意。'),
  DailySlip(suit: '给今天留一个不看热搜的夜晚', avoid: '追逐转瞬即逝的吵闹', note: '能留到明天的文字，才值得今天读。'),
  DailySlip(suit: '专注读完一个作者的连续三篇', avoid: '浅尝辄止', note: '连起来看，才能听见作者真正的声音。'),
  DailySlip(suit: '合上设备，抬头看看窗外的天色', avoid: '忘记此刻的季节', note: '最好的阅读器，也比不上真实的风。'),
  DailySlip(suit: '为一段打动你的句子多停留十秒', avoid: '匆匆划过句号', note: '好句子像茶汤，第二口才有回甘。'),
  DailySlip(suit: '挑一篇冷门小站的随笔慢慢看', avoid: '只追随大号热榜', note: '安静的角落里，常长出最真诚的植物。'),
  DailySlip(suit: '在睡前调暗灯光，读两页杂记', avoid: '把白天的急躁带进深夜', note: '夜色温柔，文字也跟着放轻了脚步。'),
  DailySlip(suit: '把想读的长文先收进书签匣', avoid: '害怕错过而囫囵吞枣', note: '留给周末的字，读起来会更甜。'),
  DailySlip(suit: '读一篇与你专业毫无关系的文章', avoid: '把自己关进回音室', note: '跨界的一束光，往往照亮脚下的路。'),
  DailySlip(suit: '听着窗外雨声或风声看几页字', avoid: '把耳机音量开得太满', note: '环境音是最天然的装帧背景。'),
  DailySlip(suit: '试着只凭直觉点开一篇封面图', avoid: '凡事都要先算性价比', note: '偶然的相遇，才叫作惊喜。'),
  DailySlip(suit: '翻开一篇长评，看作者如何拆解世界', avoid: '满足于三行快餐结论', note: '精密的论证本身就有建筑般的美感。'),
  DailySlip(suit: '把今天遇到的好词悄悄记下来', avoid: '让好表达擦肩而过', note: '语言是思想的容器，越擦越亮。'),
  DailySlip(suit: '在清晨或黄昏看看今日月相', avoid: '整周不抬头看天空', note: '天上挂着月亮，地上铺着纸页。'),
  DailySlip(suit: '给书桌留出五分钟什么也不做的空白', avoid: '把每一秒都塞满输入', note: '留白不是浪费，是让字句呼吸的缝隙。'),
  DailySlip(suit: '重温一次你最早订阅的那个源', avoid: '忘了当初为什么出发', note: '最初喜欢的声音，多半还藏着你的本心。'),
];

double _julianDay(DateTime dt) {
  final u = dt.toUtc();
  return u.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
}

/// Apparent solar ecliptic longitude in degrees [0, 360).
/// 0° = Vernal Equinox (春分), 90° = Summer Solstice (夏至),
/// 180° = Autumnal Equinox (秋分), 270° = Winter Solstice (冬至).
double solarLongitudeDeg(DateTime dt) {
  final jd = _julianDay(dt);
  final n = jd - 2451545.0;
  final l = (280.460 + 0.9856474 * n) % 360.0;
  final g = ((357.528 + 0.9856003 * n) % 360.0) * math.pi / 180.0;
  var lambda = l + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g);
  lambda %= 360.0;
  if (lambda < 0) lambda += 360.0;
  return lambda;
}

/// Synodic lunar phase calculation (epoch 2000-01-06 18:14 UTC New Moon).
MoonSnapshot moonSnapshotFor(DateTime dt) {
  const synodicMonth = 29.53058867;
  const epochNewMoonJd = 2451550.259722;
  final jd = _julianDay(dt);
  final raw = (jd - epochNewMoonJd) % synodicMonth;
  final age = raw < 0 ? raw + synodicMonth : raw;
  final fraction = age / synodicMonth;
  final illumination = 0.5 * (1.0 - math.cos(2.0 * math.pi * fraction));
  final index = ((fraction * 8.0) + 0.5).floor() % 8;
  return MoonSnapshot(
    phase: kMoonPhases[index],
    ageDays: age,
    fraction: fraction,
    illumination: illumination.clamp(0.0, 1.0),
  );
}

ShichenInfo shichenForHour(int hour) {
  final h = ((hour % 24) + 24) % 24;
  final idx = ((h + 1) ~/ 2) % 12;
  return kShichen[idx];
}

SpecialDayInfo? specialDayFor(DateTime dt, SolarTermInfo term) {
  final m = dt.month;
  final d = dt.day;
  String? id;
  if (m == 1 && d == 1) {
    id = 'day_new_year';
  } else if (m == 2 && d == 14) {
    id = 'day_valentine';
  } else if (m == 2 && d == 29) {
    id = 'day_leap';
  } else if (m == 4 && d == 1) {
    id = 'day_april_fools';
  } else if (m == 4 && d == 23) {
    id = 'day_world_book';
  } else if (m == 5 && d == 1) {
    id = 'day_labor';
  } else if (m == 5 && d == 18) {
    id = 'day_museum';
  } else if (m == 6 && d == 1) {
    id = 'day_children';
  } else if (term.id == 'term_xiazhi' && m == 6 && (d == 20 || d == 21 || d == 22)) {
    id = 'day_summer_solstice';
  } else if (m == 7 && d == 1) {
    id = 'day_midyear';
  } else if (m == 10 && d == 24) {
    id = 'day_programmer';
  } else if (m == 10 && d == 31) {
    id = 'day_halloween';
  } else if (m == 11 && d == 11) {
    id = 'day_solitude';
  } else if (term.id == 'term_dongzhi' && m == 12 && (d == 21 || d == 22)) {
    id = 'day_solstice_night';
  } else if (m == 12 && d == 24) {
    id = 'day_christmas_eve';
  } else if (m == 12 && d == 25) {
    id = 'day_christmas';
  } else if (m == 12 && d == 31) {
    id = 'day_new_year_eve';
  } else if (d == 13 && dt.weekday == DateTime.friday) {
    id = 'day_friday_13';
  }
  if (id == null) return null;
  for (final item in kSpecialDays) {
    if (item.id == id) return item;
  }
  return null;
}

DailySlip dailySlipFor(DateTime dt) {
  final seed = dt.year * 10000 + dt.month * 100 + dt.day;
  final hash = ((seed * 2654435761) & 0x7fffffff) % kDailySlips.length;
  return kDailySlips[hash];
}

String ganZhiYearFor(int year) {
  const stems = ['甲', '乙', '丙', '丁', '戊', '己', '庚', '辛', '壬', '癸'];
  const branches = ['子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥'];
  final s = ((year - 4) % 10 + 10) % 10;
  final b = ((year - 4) % 12 + 12) % 12;
  return '${stems[s]}${branches[b]}年';
}
