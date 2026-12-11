import 'language_settings.dart';

extension HomeStrings on AppLanguage {
  String get discover =>
      translate('发现姿势', 'Discover poses', '探索姿勢', 'ポーズを探す', '포즈 둘러보기');
  String get featured =>
      translate('本期热门姿势', 'Featured pose', '本期熱門姿勢', '注目のポーズ', '이번 인기 포즈');
  String get stairs =>
      translate('楼梯优雅坐', 'Elegant stair pose', '樓梯優雅坐', '階段で上品に', '우아한 계단 포즈');
  String get tryPose =>
      translate('试试这个姿势', 'Try this pose', '試試這個姿勢', 'このポーズを試す', '이 포즈 시도하기');
  String get posesTab => translate('姿势', 'Poses', '姿勢', 'ポーズ', '포즈');
  String get profileTab => translate('我的', 'Profile', '我的', 'マイページ', '내 정보');
  String get openCamera =>
      translate('打开相机', 'Open camera', '開啟相機', 'カメラを開く', '카메라 열기');

  String homeLabel(String key) => switch (key) {
    '全部' => translate('全部', 'All', '全部', 'すべて', '전체'),
    '站姿' => translate('站姿', 'Standing', '站姿', '立ち姿', '서 있는 포즈'),
    '坐姿' => translate('坐姿', 'Seated', '坐姿', '座り姿', '앉은 포즈'),
    '自拍' => translate('自拍', 'Selfies', '自拍', '自撮り', '셀카'),
    '旅行' => translate('旅行', 'Travel', '旅行', '旅行', '여행'),
    '朋友' => translate('朋友', 'Friends', '朋友', '友達', '친구'),
    '经典站姿' => translate(
      '经典站姿',
      'Classic stance',
      '經典站姿',
      '定番の立ち姿',
      '기본 스탠딩 포즈',
    ),
    '气场全开' => translate('气场全开', 'Power stance', '氣場全開', '堂々とした立ち姿', '당당한 자세'),
    '抱臂自信' => translate(
      '抱臂自信',
      'Confident arm cross',
      '抱臂自信',
      '自信の腕組み',
      '자신 있게 팔짱 끼기',
    ),
    '台阶小坐' => translate(
      '台阶小坐',
      'Sitting on the steps',
      '台階小坐',
      '階段に腰掛けて',
      '계단에 걸터앉기',
    ),
    '坐矮墙' => translate(
      '坐矮墙',
      'Sitting on a low wall',
      '坐矮牆',
      '低い塀に座って',
      '낮은 담에 앉기',
    ),
    '侧坐' => translate('侧坐', 'Sideways seat', '側坐', '横向きに座って', '옆으로 앉기'),
    '后仰撑坐' => translate(
      '后仰撑坐',
      'Leaning back',
      '後仰撐坐',
      '手をついて後ろへ',
      '손을 짚고 기대앉기',
    ),
    '柔美斜倾' => translate('柔美斜倾', 'Gentle lean', '柔美斜傾', 'ふんわり傾いて', '부드럽게 기울이기'),
    '比耶偷看' => translate(
      '比耶偷看',
      'Peekaboo peace sign',
      '比耶偷看',
      'ピースでちらり',
      '브이 사이로 살짝 보기',
    ),
    '手抚颈侧' => translate(
      '手抚颈侧',
      'Hand on neck',
      '手撫頸側',
      '首元に手を添えて',
      '목에 손 살짝 대기',
    ),
    '对镜自拍' => translate('对镜自拍', 'Mirror selfie', '對鏡自拍', '鏡越しの自撮り', '거울 셀카'),
    '张开双臂' => translate('张开双臂', 'Arms wide open', '張開雙臂', '両腕を広げて', '양팔 벌리기'),
    '跟我走' => translate('跟我走', 'Follow me', '跟我走', '私についてきて', '나를 따라와'),
    '按住帽子' => translate('按住帽子', 'Holding your hat', '按住帽子', '帽子を押さえて', '모자 잡기'),
    '阳台倚栏' => translate('阳台倚栏', 'Balcony lean', '陽台倚欄', '手すりにもたれて', '난간에 기대기'),
    '摄影师' => translate('摄影师', 'The photographer', '攝影師', 'カメラマン気分', '사진가처럼'),
    '闺蜜自拍' => translate(
      '闺蜜自拍',
      'Best-friend selfie',
      '閨蜜自拍',
      '親友と自撮り',
      '단짝과 셀카',
    ),
    '额头相抵' => translate(
      '额头相抵',
      'Foreheads together',
      '額頭相抵',
      'おでこを合わせて',
      '이마 맞대기',
    ),
    '背后抱' => translate('背后抱', 'Hug from behind', '背後抱', '後ろからハグ', '뒤에서 안기'),
    '牵手走' => translate(
      '牵手走',
      'Walking hand in hand',
      '牽手走',
      '手をつないで歩く',
      '손잡고 걷기',
    ),
    '带你走' => translate('带你走', 'Taking the lead', '帶你走', '手を引いて', '손을 이끌며'),
    _ => key,
  };
}
