/// 姿势数据：标题、素材、分类与分步引导。
enum PoseCategory {
  stand('站姿'),
  sit('坐姿'),
  crouch('蹲姿');

  const PoseCategory(this.label);
  final String label;
}

/// 收藏的姿势（内存态，后续可换成本地持久化）。
final Set<Pose> favorites = {};

enum Pose {
  crouch('蹲姿托腮', 'assets/crouch.png', PoseCategory.crouch, 498 / 756, .43, [
    '手肘搭在膝盖上，轻轻托腮',
    '重心放低，让双膝自然分开',
    '侧过脸，视线朝向镜头',
  ]),
  stand('侧身扶头', 'assets/stand.png', PoseCategory.stand, 418 / 1012, .60, [
    '单手扶住后脑，另一只手轻搭腰间',
    '身体稍微侧向镜头',
    '放松肩膀，把重心移到一条腿上',
  ]),
  lookBack(
    '回眸',
    'assets/poses/01-回眸.png',
    PoseCategory.stand,
    806 / 1952,
    .60,
    ['背向镜头，双脚前后错开', '从肩膀上方回头看镜头', '手臂自然垂下'],
  ),
  shade(
    '遮阳',
    'assets/poses/02-遮阳.png',
    PoseCategory.stand,
    810 / 1940,
    .60,
    ['一只手抬到眉毛上方', '手掌微弯，像在挡阳光', '另一只手放松垂下'],
  ),
  walk(
    '迈步',
    'assets/poses/03-迈步.png',
    PoseCategory.stand,
    806 / 1952,
    .60,
    ['朝镜头斜前方迈出一步', '让后脚跟自然抬起', '双臂随步伐轻摆'],
  ),
  fold(
    '交叉抱臂',
    'assets/poses/04-交叉抱臂.png',
    PoseCategory.stand,
    807 / 1949,
    .60,
    ['身体稍微转向一侧', '两臂在胸前轻轻交叠', '肩膀放松，双脚分开'],
  ),
  wave(
    '踮脚挥手',
    'assets/poses/05-踮脚挥手.png',
    PoseCategory.stand,
    806 / 1952,
    .60,
    ['侧身站好，后脚轻轻踮起', '一只手抬到肩旁挥手', '另一只手搭在腰间'],
  ),
  crossLegs(
    '盘腿坐',
    'assets/poses/06-盘腿坐.png',
    PoseCategory.sit,
    1130 / 1392,
    .45,
    ['面向镜头盘腿坐下', '双手轻放在两膝上', '挺直身体，放松肩膀'],
  ),
  sideSit(
    '侧坐撑地',
    'assets/poses/07-侧坐撑地.png',
    PoseCategory.sit,
    1594 / 987,
    .40,
    ['坐下，把双腿收向同一侧', '身后一只手轻轻撑地', '另一只手搭在腿上'],
  ),
  kneel(
    '单膝跪姿',
    'assets/poses/08-单膝跪姿.png',
    PoseCategory.crouch,
    1056 / 1490,
    .48,
    ['单膝跪地，另一只脚踩稳', '前臂搭在抬起的膝盖上', '上身略向镜头侧转'],
  ),
  stretch(
    '伸展',
    'assets/poses/09-伸展.png',
    PoseCategory.stand,
    806 / 1952,
    .65,
    ['双手举过头顶，轻轻相握', '上身向一侧舒展', '双脚踩稳，保持平衡'],
  ),
  lean(
    '背手前倾',
    'assets/poses/10-背手前倾.png',
    PoseCategory.stand,
    806 / 1952,
    .54,
    ['侧身站立，双手在背后相握', '从髋部轻轻向前倾', '抬起下巴，放松双肩'],
  ),
  anns01(
    '前伸点地',
    'assets/poses/anns-01.png',
    PoseCategory.stand,
    1080 / 1457,
    .60,
    ['将重心放在后脚', '另一只脚朝镜头前方伸出', '双手在胸前轻握杯子'],
  ),
  anns02(
    '交叉站立',
    'assets/poses/anns-02.png',
    PoseCategory.stand,
    1024 / 1536,
    .60,
    ['把一只脚交叉放在另一只脚前', '一手抬起扶住后脑', '另一只手自然落在身侧'],
  ),
  anns03(
    '斜站展臂',
    'assets/poses/anns-03.png',
    PoseCategory.stand,
    1086 / 1449,
    .60,
    ['身体稍微转侧，双脚前后站', '两肘微弯，双手向外展开', '轻轻低头看向前脚'],
  ),
  anns04(
    '街头跨步',
    'assets/poses/anns-04.png',
    PoseCategory.stand,
    1085 / 1449,
    .60,
    ['侧身向前迈一大步', '让两脚在画面里自然分开', '转头朝镜头看'],
  ),
  anns05(
    '靠墙轻倚',
    'assets/poses/anns-05.png',
    PoseCategory.stand,
    1024 / 1536,
    .60,
    ['靠近墙面，肩背轻倚', '双腿一前一后轻轻交错', '双手放松落到身侧'],
  ),
  anns06(
    '栏边抬手回望',
    'assets/poses/anns-06.png',
    PoseCategory.stand,
    1087 / 1447,
    .60,
    ['侧身站在栏边，双脚靠近', '抬起一只手放在额前', '轻轻回头，让视线落在镜头旁'],
  ),
  anns07(
    '坐姿单腿前伸',
    'assets/poses/anns-07.png',
    PoseCategory.sit,
    1086 / 1448,
    .48,
    ['坐在长椅边，侧身对着镜头', '一脚向前伸，另一腿弯曲', '一手撑在身侧，另一手靠近后颈'],
  ),
  anns08(
    '斜坐叠膝',
    'assets/poses/anns-08.png',
    PoseCategory.sit,
    1024 / 1536,
    .48,
    ['在座位边缘坐稳，身体略微转侧', '把一条腿轻轻叠在另一条腿上', '双手自然搭在膝盖上'],
  ),
  anns09(
    '交错垂腿',
    'assets/poses/anns-09.png',
    PoseCategory.sit,
    1094 / 1437,
    .48,
    ['坐在矮台边，双脚放松', '让两腿交错，一只脚斜向外伸', '上身略微转侧，视线看向旁边'],
  ),
  anns10(
    '台阶前倾',
    'assets/poses/anns-10.png',
    PoseCategory.sit,
    1024 / 1536,
    .48,
    ['坐在台阶边，双膝靠近', '从髋部往前倾，双臂放松', '轻轻歪头，看向镜头'],
  ),
  anns11(
    '屈膝捧杯',
    'assets/poses/anns-11.png',
    PoseCategory.sit,
    1024 / 1536,
    .48,
    ['在座面上屈膝坐好', '一手拿杯，另一只手轻触额前', '放松肩膀，脸朝镜头'],
  ),
  anns12(
    '台阶错层坐',
    'assets/poses/anns-12.png',
    PoseCategory.sit,
    1086 / 1448,
    .48,
    [
      '侧坐在台阶边缘，一只脚踩高一级',
      '另一条腿斜向前伸，脚踩低一级',
      '一手轻托脸侧，另一手在身旁撑稳',
    ],
  );

  const Pose(
    this.title,
    this.asset,
    this.category,
    this.aspectRatio,
    this.heightFraction,
    this.steps,
  );
  final String title, asset;
  final PoseCategory category;
  final double aspectRatio, heightFraction;
  final List<String> steps;
  String get tip => steps.first;
}
