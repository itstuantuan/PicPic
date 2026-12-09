import 'dart:convert';

import 'pose_vision.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

class Pose {
  const Pose(
    this.id,
    this.category,
    this.title,
    this.asset,
    this.aspectRatio,
    this.heightFraction,
    this.steps, {
    this.people = 1,
    this.guideAsset,
    this.guideBounds,
    this.guideSize,
    this.svg,
  });
  final String id, category, title, asset;
  final int people;
  final double aspectRatio, heightFraction;
  final List<String> steps;
  final String? svg, guideAsset;
  // Visible figure within the guide canvas, in source pixels.
  final Rect? guideBounds;
  final Size? guideSize;
  static final rigs = <String, Rig>{};
  static final duoRigs = <String, List<Rig>>{};
  bool get supportsGuidance => rigs.containsKey(id) || duoRigs.containsKey(id);
  static Pose fromCustom(String id, String name, String svg, double aspect) =>
      Pose(id, '自定义', name, '', aspect, .62, [
        '观察身体朝向',
        '调整双手和重心',
        '对照轮廓微调姿势',
      ], svg: svg);
  static void registerCustom(Map<String, Object?> row) {
    final id = row['id'] as String;
    final rig = decodeRig(jsonDecode(row['rig'] as String));
    rigs[id] = rig;
    values.removeWhere((p) => p.id == id);
    values.add(
      fromCustom(
        id,
        row['name'] as String,
        row['svg'] as String,
        (row['aspect'] as num).toDouble(),
      ),
    );
  }

  String get tip => steps.first;
  String get scene => switch (category) {
    '坐姿' => '长椅 · 台阶',
    '旅行' || '背影' => '公园 · 海滩',
    '自拍' || '人像' => '镜子 · 室内',
    '朋友' || '情侣' || '双人' => '街道 · 公园',
    _ => '街道 · 建筑',
  };
  String get difficulty => people == 2
      ? '配合练习'
      : (title.contains('抬膝') || title.contains('后踢腿') ? '进阶' : '入门');
  String get advice => people == 2
      ? '横向留出两人的间距，让两个人的四肢都入框。'
      : (category == '自拍'
            ? '手机略高于视线，给手臂留出空间。'
            : category == '坐姿'
            ? '从侧前方取景，给膝盖和脚尖留出空间。'
            : '镜头保持平稳，先让双脚完整进入画面。');

  static const cameraBalance = Pose(
    'cameraBalance',
    '站姿',
    '活力俏皮',
    'assets/camera/guide.png',
    130 / 376,
    376 / 585,
    ['双臂自然交叉在胸前', '踮起脚尖，另一条腿轻轻抬起', '放松肩膀，头部轻轻侧倾'],
  );

  static const crouch = Pose(
    'crouch',
    '坐姿',
    '蹲姿托腮',
    'assets/crouch.png',
    498 / 756,
    .43,
    ['手肘搭在膝盖上，轻轻托腮', '重心放低，让双膝自然分开', '侧过脸，视线朝向镜头'],
  );
  static const stand = Pose(
    'stand',
    '站姿',
    '侧身扶头',
    'assets/stand.png',
    418 / 1012,
    .60,
    ['单手扶住后脑，另一只手轻搭腰间', '身体稍微侧向镜头', '放松肩膀，把重心移到一条腿上'],
  );
  static const lookBack = Pose(
    'lookBack',
    '背影',
    '回眸',
    'assets/poses/01-回眸.png',
    806 / 1952,
    .60,
    ['背向镜头，双脚前后错开', '从肩膀上方回头看镜头', '手臂自然垂下'],
  );
  static const shade = Pose(
    'shade',
    '人像',
    '遮阳',
    'assets/poses/02-遮阳.png',
    810 / 1940,
    .60,
    ['一只手抬到眉毛上方', '手掌微弯，像在挡阳光', '另一只手放松垂下'],
  );
  static const walk = Pose(
    'walk',
    '行走',
    '迈步',
    'assets/poses/03-迈步.png',
    806 / 1952,
    .60,
    ['朝镜头斜前方迈出一步', '让后脚跟自然抬起', '双臂随步伐轻摆'],
  );
  static const fold = Pose(
    'fold',
    '人像',
    '交叉抱臂',
    'assets/poses/04-交叉抱臂.png',
    807 / 1949,
    .60,
    ['身体稍微转向一侧', '两臂在胸前轻轻交叠', '肩膀放松，双脚分开'],
  );
  static const wave = Pose(
    'wave',
    '街拍',
    '踮脚挥手',
    'assets/poses/05-踮脚挥手.png',
    806 / 1952,
    .60,
    ['侧身站好，后脚轻轻踮起', '一只手抬到肩旁挥手', '另一只手搭在腰间'],
  );
  static const crossLegs = Pose(
    'crossLegs',
    '坐姿',
    '盘腿坐',
    'assets/poses/06-盘腿坐.png',
    1130 / 1392,
    .45,
    ['面向镜头盘腿坐下', '双手轻放在两膝上', '挺直身体，放松肩膀'],
  );
  static const sideSit = Pose(
    'sideSit',
    '坐姿',
    '侧坐撑地',
    'assets/poses/07-侧坐撑地.png',
    1594 / 987,
    .40,
    ['坐下，把双腿收向同一侧', '身后一只手轻轻撑地', '另一只手搭在腿上'],
  );
  static const kneel = Pose(
    'kneel',
    '街拍',
    '单膝跪姿',
    'assets/poses/08-单膝跪姿.png',
    1056 / 1490,
    .48,
    ['单膝跪地，另一只脚踩稳', '前臂搭在抬起的膝盖上', '上身略向镜头侧转'],
  );
  static const stretch = Pose(
    'stretch',
    '旅行',
    '伸展',
    'assets/poses/09-伸展.png',
    806 / 1952,
    .65,
    ['双手举过头顶，轻轻相握', '上身向一侧舒展', '双脚踩稳，保持平衡'],
  );
  static const lean = Pose(
    'lean',
    '人像',
    '背手前倾',
    'assets/poses/10-背手前倾.png',
    806 / 1952,
    .54,
    ['侧身站立，双手在背后相握', '从髋部轻轻向前倾', '抬起下巴，放松双肩'],
  );
  static const anns01 = Pose(
    'anns01',
    '街拍',
    '前伸点地',
    'assets/poses/anns-01.png',
    1080 / 1457,
    .60,
    ['将重心放在后脚', '另一只脚朝镜头前方伸出', '双手在胸前轻握杯子'],
  );
  static const anns02 = Pose(
    'anns02',
    '站姿',
    '交叉站立',
    'assets/poses/anns-02.png',
    1024 / 1536,
    .60,
    ['把一只脚交叉放在另一只脚前', '一手抬起扶住后脑', '另一只手自然落在身侧'],
  );
  static const anns03 = Pose(
    'anns03',
    '站姿',
    '斜站展臂',
    'assets/poses/anns-03.png',
    1086 / 1449,
    .60,
    ['身体稍微转侧，双脚前后站', '两肘微弯，双手向外展开', '轻轻低头看向前脚'],
  );
  static const anns04 = Pose(
    'anns04',
    '行走',
    '街头跨步',
    'assets/poses/anns-04.png',
    1085 / 1449,
    .60,
    ['侧身向前迈一大步', '让两脚在画面里自然分开', '转头朝镜头看'],
  );
  static const anns05 = Pose(
    'anns05',
    '街拍',
    '靠墙轻倚',
    'assets/poses/anns-05.png',
    1024 / 1536,
    .60,
    ['靠近墙面，肩背轻倚', '双腿一前一后轻轻交错', '双手放松落到身侧'],
  );
  static const anns06 = Pose(
    'anns06',
    '背影',
    '栏边抬手回望',
    'assets/poses/anns-06.png',
    1087 / 1447,
    .60,
    ['侧身站在栏边，双脚靠近', '抬起一只手放在额前', '轻轻回头，让视线落在镜头旁'],
  );
  static const anns07 = Pose(
    'anns07',
    '坐姿',
    '坐姿单腿前伸',
    'assets/poses/anns-07.png',
    1086 / 1448,
    .48,
    ['坐在长椅边，侧身对着镜头', '一脚向前伸，另一腿弯曲', '一手撑在身侧，另一手靠近后颈'],
  );
  static const anns08 = Pose(
    'anns08',
    '坐姿',
    '斜坐叠膝',
    'assets/poses/anns-08.png',
    1024 / 1536,
    .48,
    ['在座位边缘坐稳，身体略微转侧', '把一条腿轻轻叠在另一条腿上', '双手自然搭在膝盖上'],
  );
  static const anns09 = Pose(
    'anns09',
    '坐姿',
    '交错垂腿',
    'assets/poses/anns-09.png',
    1094 / 1437,
    .48,
    ['坐在矮台边，双脚放松', '让两腿交错，一只脚斜向外伸', '上身略微转侧，视线看向旁边'],
  );
  static const anns10 = Pose(
    'anns10',
    '坐姿',
    '台阶前倾',
    'assets/poses/anns-10.png',
    1024 / 1536,
    .48,
    ['坐在台阶边，双膝靠近', '从髋部往前倾，双臂放松', '轻轻歪头，看向镜头'],
  );
  static const anns11 = Pose(
    'anns11',
    '坐姿',
    '屈膝捧杯',
    'assets/poses/anns-11.png',
    1024 / 1536,
    .48,
    ['在座面上屈膝坐好', '一手拿杯，另一只手轻触额前', '放松肩膀，脸朝镜头'],
  );
  static const anns12 = Pose(
    'anns12',
    '坐姿',
    '台阶错层坐',
    'assets/poses/anns-12.png',
    1086 / 1448,
    .48,
    ['侧坐在台阶边缘，一只脚踩高一级', '另一条腿斜向前伸，脚踩低一级', '一手轻托脸侧，另一手在身旁撑稳'],
  );

  static const formal = <Pose>[
    Pose(
      'formal-stand01',
      '站姿',
      '经典站姿',
      'assets/formal_poses/stand01.webp',
      524 / 1600,
      .66,
      ['站直，重心移到一条腿上。', '两只手轻轻叉在腰上。', '抬起下巴，看向镜头。'],
      guideAsset: 'assets/formal_poses/stand01-guide.webp',
      guideBounds: Rect.fromLTRB(172, 35, 399, 705),
      guideSize: Size(552, 736),
    ),
    Pose(
      'formal-stand02',
      '站姿',
      '气场全开',
      'assets/formal_poses/stand02.webp',
      463 / 1600,
      .66,
      ['重心压在一条腿上，胯轻轻往外推。', '一只手稳稳叉腰，手肘打开。', '另一条腿随意交叉到后面，脚尖点地。'],
      guideAsset: 'assets/formal_poses/stand02-guide.webp',
      guideBounds: Rect.fromLTRB(195, 18, 406, 724),
      guideSize: Size(561, 748),
    ),
    Pose(
      'formal-stand03',
      '站姿',
      '抱臂自信',
      'assets/formal_poses/stand03.webp',
      399 / 1600,
      .66,
      ['双臂松松地交叉在胸前。', '肩膀下沉，别耸着。', '一条腿轻轻交叉到另一条腿上。'],
      guideAsset: 'assets/formal_poses/stand03-guide.webp',
      guideBounds: Rect.fromLTRB(230, 35, 412, 773),
      guideSize: Size(603, 804),
    ),
    Pose(
      'formal-sit01',
      '坐姿',
      '台阶小坐',
      'assets/formal_poses/sit01.webp',
      668 / 1600,
      .66,
      ['坐在台阶或矮墙边上', '一侧膝盖抬起', '手臂搭在膝盖上'],
      guideAsset: 'assets/formal_poses/sit01-guide.webp',
      guideBounds: Rect.fromLTRB(116, 22, 351, 581),
      guideSize: Size(447, 610),
    ),
    Pose(
      'formal-sit02',
      '坐姿',
      '坐矮墙',
      'assets/formal_poses/sit02.webp',
      925 / 1600,
      .66,
      ['坐在矮墙上，双腿垂下', '双手扶在身旁的边沿', '向下看向一侧'],
      guideAsset: 'assets/formal_poses/sit02-guide.webp',
      guideBounds: Rect.fromLTRB(14, 29, 410, 538),
      guideSize: Size(424, 578),
    ),
    Pose(
      'formal-sit03',
      '坐姿',
      '侧坐',
      'assets/formal_poses/sit03.webp',
      1400 / 1479,
      .66,
      ['双腿并拢侧向一边坐', '一只手臂伸直撑地', '头歪向镜头'],
      guideAsset: 'assets/formal_poses/sit03-guide.webp',
      guideBounds: Rect.fromLTRB(0, 149, 549, 674),
      guideSize: Size(558, 761),
    ),
    Pose(
      'formal-sit04',
      '坐姿',
      '后仰撑坐',
      'assets/formal_poses/sit04.webp',
      1400 / 1371,
      .66,
      ['双手撑在身后', '双腿伸直', '仰脸晒晒太阳'],
      guideAsset: 'assets/formal_poses/sit04-guide.webp',
      guideBounds: Rect.fromLTRB(8, 75, 409, 495),
      guideSize: Size(409, 558),
    ),
    Pose(
      'formal-selfie01',
      '自拍',
      '柔美斜倾',
      'assets/formal_poses/selfie01.webp',
      818 / 1069,
      .66,
      ['伸直手臂举着手机，略高于眼睛。', '空着的手臂放松，沿身体自然垂下。', '下巴微收，直视镜头。'],
      guideAsset: 'assets/formal_poses/selfie01-guide.webp',
      guideBounds: Rect.fromLTRB(0, 66, 467, 744),
      guideSize: Size(548, 744),
    ),
    Pose(
      'formal-selfie04',
      '自拍',
      '比耶偷看',
      'assets/formal_poses/selfie04.webp',
      831 / 1002,
      .66,
      ['正对镜头站好，手机略高于眼睛举起。', '另一只手比出V字，横在脸旁。', '下巴微收，从手指中间看向镜头。'],
      guideAsset: 'assets/formal_poses/selfie04-guide.webp',
      guideBounds: Rect.fromLTRB(23, 36, 445, 634),
      guideSize: Size(467, 634),
    ),
    Pose(
      'formal-selfie02',
      '自拍',
      '手抚颈侧',
      'assets/formal_poses/selfie02.webp',
      672 / 1022,
      .66,
      ['抬起一只手，手指沿下颌和脖子轻轻放着。', '手腕放软，手指放松，微微分开。', '头往这只手那边转一点点。'],
      guideAsset: 'assets/formal_poses/selfie02-guide.webp',
      guideBounds: Rect.fromLTRB(29, 37, 431, 645),
      guideSize: Size(475, 645),
    ),
    Pose(
      'formal-selfie03',
      '自拍',
      '对镜自拍',
      'assets/formal_poses/selfie03.webp',
      672 / 1080,
      .66,
      ['把手机举到肩膀高度，屏幕朝向镜子。', '空着的手抬到嘴唇边。', '头微微歪一点，对着镜子笑。'],
      guideAsset: 'assets/formal_poses/selfie03-guide.webp',
      guideBounds: Rect.fromLTRB(78, 69, 466, 722),
      guideSize: Size(532, 722),
    ),
    Pose(
      'formal-travel01',
      '旅行',
      '张开双臂',
      'assets/formal_poses/travel01.webp',
      819 / 933,
      .66,
      ['背对镜头站立', '向风景张开双臂', '下巴抬向天空'],
      guideAsset: 'assets/formal_poses/travel01-guide.webp',
      guideBounds: Rect.fromLTRB(9, 38, 432, 540),
      guideSize: Size(440, 587),
    ),
    Pose(
      'formal-travel02',
      '旅行',
      '跟我走',
      'assets/formal_poses/travel02.webp',
      445 / 1016,
      .66,
      ['背对镜头往前走', '一只手向后伸向镜头', '回头瞥一眼'],
      guideAsset: 'assets/formal_poses/travel02-guide.webp',
      guideBounds: Rect.fromLTRB(125, 24, 363, 581),
      guideSize: Size(463, 617),
    ),
    Pose(
      'formal-travel03',
      '旅行',
      '按住帽子',
      'assets/formal_poses/travel03.webp',
      365 / 990,
      .66,
      ['一只手按住帽子', '迎着风慢慢走', '看向远处微笑'],
      guideAsset: 'assets/formal_poses/travel03-guide.webp',
      guideBounds: Rect.fromLTRB(129, 11, 316, 532),
      guideSize: Size(409, 546),
    ),
    Pose(
      'formal-travel04',
      '旅行',
      '阳台倚栏',
      'assets/formal_poses/travel04.webp',
      534 / 983,
      .66,
      ['背靠栏杆', '双手搭在身体两侧的栏杆上', '抬起下巴，面向镜头'],
      guideAsset: 'assets/formal_poses/travel04-guide.webp',
      guideBounds: Rect.fromLTRB(0, 26, 427, 524),
      guideSize: Size(427, 569),
    ),
    Pose(
      'formal-travel05',
      '旅行',
      '摄影师',
      'assets/formal_poses/travel05.webp',
      243 / 999,
      .66,
      ['把相机举到眼前', '手肘收紧', '一只脚向前迈'],
      guideAsset: 'assets/formal_poses/travel05-guide.webp',
      guideBounds: Rect.fromLTRB(217, 21, 380, 704),
      guideSize: Size(568, 758),
    ),
    Pose(
      'formal-friends05',
      '朋友',
      '闺蜜自拍',
      'assets/formal_poses/friends05.webp',
      763 / 825,
      .66,
      ['一人把手机举高', '头靠在一起', '另一人比个耶'],
      guideAsset: 'assets/formal_poses/friends05-guide.webp',
      guideBounds: Rect.fromLTRB(9, 32, 344, 446),
      guideSize: Size(347, 471),
      people: 2,
    ),
    Pose(
      'formal-friends01',
      '朋友',
      '额头相抵',
      'assets/formal_poses/friends01.webp',
      289 / 979,
      .66,
      ['面对面站近', '额头轻轻抵在一起', '闭上眼睛，深呼吸'],
      guideAsset: 'assets/formal_poses/friends01-guide.webp',
      guideBounds: Rect.fromLTRB(131, 17, 286, 530),
      guideSize: Size(409, 556),
      people: 2,
    ),
    Pose(
      'formal-friends02',
      '朋友',
      '背后抱',
      'assets/formal_poses/friends02.webp',
      331 / 983,
      .66,
      ['一人从背后抱住另一人', '下巴搁在对方肩上', '两人都低头微笑'],
      guideAsset: 'assets/formal_poses/friends02-guide.webp',
      guideBounds: Rect.fromLTRB(133, 25, 317, 570),
      guideSize: Size(451, 613),
      people: 2,
    ),
    Pose(
      'formal-friends03',
      '朋友',
      '牵手走',
      'assets/formal_poses/friends03.webp',
      518 / 938,
      .66,
      ['朝镜头走来', '在中间牵着手', '看着对方，不看镜头'],
      guideAsset: 'assets/formal_poses/friends03-guide.webp',
      guideBounds: Rect.fromLTRB(25, 2, 265, 395),
      guideSize: Size(308, 418),
      people: 2,
    ),
    Pose(
      'formal-friends04',
      '朋友',
      '带你走',
      'assets/formal_poses/friends04.webp',
      648 / 920,
      .66,
      ['一人牵着另一人的手往前走', '手臂在两人之间向后伸', '两人自然微笑'],
      guideAsset: 'assets/formal_poses/friends04-guide.webp',
      guideBounds: Rect.fromLTRB(41, 26, 315, 412),
      guideSize: Size(345, 460),
      people: 2,
    ),
  ];

  static List<Pose> get selectable => [
    ...formal,
    ...values.where((pose) => pose.category == '自定义'),
  ];

  static final values = <Pose>[
    ...formal,
    crouch,
    stand,
    lookBack,
    shade,
    walk,
    fold,
    wave,
    crossLegs,
    sideSit,
    kneel,
    stretch,
    lean,
    anns01,
    anns02,
    anns03,
    anns04,
    anns05,
    anns06,
    anns07,
    anns08,
    anns09,
    anns10,
    anns11,
    anns12,
  ];
  static Future<void> load() async {
    final legacy = jsonDecode(
      await rootBundle.loadString('assets/studies/reference_rigs.json'),
    ) as Map<String, dynamic>;
    for (final e in legacy.entries) {
      rigs[e.key] = decodeRig(e.value);
    }
    final data = jsonDecode(
      await rootBundle.loadString('assets/studies/landmarks.json'),
    ) as Map<String, dynamic>;
    final studies = data.entries.map((e) {
      final p = e.value;
      final people = <Rig>[];
      for (final person in p['joints']) {
        // The illustrated templates label sides as seen by the photographer.
        people.add(
          decodeRig(person).map(
            (k, v) => MapEntry(
              k.startsWith('l')
                  ? 'r${k.substring(1)}'
                  : k.startsWith('r')
                  ? 'l${k.substring(1)}'
                  : k,
              v,
            ),
          ),
        );
      }
      if (people.length == 1) {
        rigs[e.key] = people.single;
      } else {
        duoRigs[e.key] = people;
      }
      return Pose(
        e.key,
        p['category'],
        p['title'],
        'assets/studies/${e.key}.png',
        (p['aspect'] as num).toDouble(),
        .58,
        List<String>.from(p['steps']),
        people: p['people'],
      );
    }).toList();
    values.removeWhere((p) => data.containsKey(p.id));
    values.addAll(studies);
  }

  static Pose? find(String id) {
    if (id == cameraBalance.id) return cameraBalance;
    for (final p in values) {
      if (p.id == id) return p;
    }
    return null;
  }
}

class PoseImage extends StatelessWidget {
  const PoseImage(
    this.pose, {
    super.key,
    this.height,
    this.width,
    this.thumbnail = false,
  });
  final Pose pose;
  final double? height, width;
  final bool thumbnail;
  @override
  Widget build(BuildContext context) => pose.svg != null
      ? SvgPicture.string(
          pose.svg!,
          height: height,
          width: width,
          fit: BoxFit.contain,
        )
      : pose.asset.endsWith('.svg')
      ? SvgPicture.asset(
          pose.asset,
          fit: BoxFit.contain,
          height: height,
          width: width,
        )
      : Image.asset(
          pose.asset,
          fit: BoxFit.contain,
          height: height,
          width: width,
          cacheWidth: thumbnail ? 180 : null,
        );
}
