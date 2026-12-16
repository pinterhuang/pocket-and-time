import 'package:flutter/material.dart';

/// One physical on-screen control of a cartridge.
class PadButton {
  const PadButton(this.label, this.glyph, this.action);
  final String label;
  final String glyph;
  final String action; // logical action sent to GameCore.input
}

/// Static description of a cartridge: casing colours, texts and controls
/// (mirrors the per-game HTML shells of the original).
class GameSpec {
  const GameSpec({
    required this.key,
    required this.num,
    required this.nameEn,
    required this.nameZh,
    required this.model,
    required this.sub,
    required this.icon,
    required this.shellLight,
    required this.shellDark,
    required this.faceLight,
    required this.faceMid,
    required this.faceDark,
    this.leftPad = const [],
    this.rightPad = const [],
    this.dual = false,
    this.bezelTop = const Color(0xFF3B1418),
    this.bezelBottom = const Color(0xFF240B0D),
    this.bezelBorder = const Color(0xFF5C4926),
    this.banner = const Color(0xFFFFD43B),
  });

  final String key, num, nameEn, nameZh, model, sub;
  final IconData icon;
  final Color shellLight, shellDark, faceLight, faceMid, faceDark;
  final List<PadButton> leftPad, rightPad;
  final bool dual;
  final Color bezelTop, bezelBottom, bezelBorder, banner;
}

const _up = PadButton('UP', '▲', 'UP');
const _down = PadButton('DOWN', '▼', 'DOWN');
const _left = PadButton('LEFT', '◀', 'LEFT');
const _right = PadButton('RIGHT', '▶', 'RIGHT');

const List<GameSpec> kGames = [
  GameSpec(
    key: 'cat', num: '1', nameEn: 'CAT & MOUSE', nameZh: '貓抓老鼠', model: 'MODEL CM-82', sub: 'WIDE SCREEN · 貓抓老鼠',
    icon: Icons.pets, shellLight: Color(0xFF591C21), shellDark: Color(0xFF3A1014),
    faceLight: Color(0xFFE9DCB4), faceMid: Color(0xFFD6C38D), faceDark: Color(0xFFA6915C),
    leftPad: [_up, _down], rightPad: [_left, _right],
    banner: Color(0xFFF3C64F),
  ),
  GameSpec(
    key: 'chef', num: '2', nameEn: 'OCTO-CHEF', nameZh: '章魚料理長', model: 'MODEL OC-81', sub: 'WIDE SCREEN · 章魚料理長',
    icon: Icons.soup_kitchen, shellLight: Color(0xFF234175), shellDark: Color(0xFF0A1529),
    faceLight: Color(0xFFEEF2F5), faceMid: Color(0xFFCFD6DC), faceDark: Color(0xFF9BA5AE),
    leftPad: [_left, _right], rightPad: [PadButton('FLIP', 'FLIP', 'ACTION'), PadButton('SERVE', 'SERVE', 'ACTION2')],
    bezelTop: Color(0xFF1B3258), bezelBottom: Color(0xFF0F1D36), bezelBorder: Color(0xFF495A73),
  ),
  GameSpec(
    key: 'fire', num: '3', nameEn: 'FIRE BRIGADE', nameZh: '救火小隊', model: 'MODEL FR-81', sub: 'WIDE SCREEN · 救火小隊',
    icon: Icons.local_fire_department, shellLight: Color(0xFFD92B33), shellDark: Color(0xFF750E13),
    faceLight: Color(0xFFF3E6C3), faceMid: Color(0xFFDEC996), faceDark: Color(0xFFB59D65),
    leftPad: [_left], rightPad: [_right],
    bezelTop: Color(0xFF5E1116), bezelBottom: Color(0xFF38080B), bezelBorder: Color(0xFF7D6738),
  ),
  GameSpec(
    key: 'diver', num: '4', nameEn: 'PEARL DIVER', nameZh: '深海潛水夫', model: 'MODEL PD-82', sub: 'MULTI SCREEN · 深海潛水夫',
    icon: Icons.scuba_diving, shellLight: Color(0xFF1F487E), shellDark: Color(0xFF081629),
    faceLight: Color(0xFFF4E7C5), faceMid: Color(0xFFDEC996), faceDark: Color(0xFFB39B62),
    rightPad: [PadButton('GRAB 撈珍珠', 'GRAB', 'ACTION')], dual: true,
    bezelTop: Color(0xFF102A4C), bezelBottom: Color(0xFF09182C), bezelBorder: Color(0xFF756031),
  ),
  GameSpec(
    key: 'astro', num: '5', nameEn: 'ASTRO SWEEPER', nameZh: '太空垃圾工', model: 'MODEL AS-83', sub: 'WIDE SCREEN · 太空垃圾工',
    icon: Icons.rocket_launch, shellLight: Color(0xFF1C222D), shellDark: Color(0xFF0E1218),
    faceLight: Color(0xFFEDF2F7), faceMid: Color(0xFFD4DCE6), faceDark: Color(0xFF9AA6B5),
    leftPad: [_left, _right], rightPad: [PadButton('MAGNET 磁吸', 'MAGNET', 'ACTION')],
    bezelTop: Color(0xFF1B2432), bezelBottom: Color(0xFF0E131B), bezelBorder: Color(0xFF526073),
    banner: Color(0xFF74C0FC),
  ),
  GameSpec(
    key: 'fortress', num: '6', nameEn: 'STAR FORTRESS', nameZh: '星際母艦戰', model: 'MODEL SF-84', sub: 'GALAXY SERIES · 星際母艦戰',
    icon: Icons.shield, shellLight: Color(0xFF2B3375), shellDark: Color(0xFF0E1029),
    faceLight: Color(0xFFEEF2F8), faceMid: Color(0xFFCDD5E3), faceDark: Color(0xFF94A2BA),
    leftPad: [_left, _right], rightPad: [PadButton('LASER', 'FIRE', 'ACTION'), PadButton('REFLECT', 'SHIELD', 'ACTION2')],
    bezelTop: Color(0xFF161A42), bezelBottom: Color(0xFF0B0D24), bezelBorder: Color(0xFF4D5A75),
  ),
  GameSpec(
    key: 'maze', num: '7', nameEn: 'PHANTOM MAZE', nameZh: '古堡幽靈迷宮', model: 'MODEL PM-85', sub: 'MULTI SCREEN · 古堡幽靈',
    icon: Icons.castle, shellLight: Color(0xFF472459), shellDark: Color(0xFF160A1C),
    faceLight: Color(0xFFF4E7C5), faceMid: Color(0xFFDEC996), faceDark: Color(0xFFB39B62),
    rightPad: [PadButton('TRAP 鐵閘封印', 'TRAP', 'ACTION')], dual: true,
    bezelTop: Color(0xFF271233), bezelBottom: Color(0xFF14081C), bezelBorder: Color(0xFF756031),
  ),
  GameSpec(
    key: 'boxing', num: '8', nameEn: 'MECHA BOXING', nameZh: '機器人拳王', model: 'MODEL MB-86', sub: 'ARENA SERIES · 機器人拳王',
    icon: Icons.sports_mma, shellLight: Color(0xFF474F59), shellDark: Color(0xFF16191C),
    faceLight: Color(0xFFF4E7C5), faceMid: Color(0xFFDEC996), faceDark: Color(0xFFB39B62),
    leftPad: [PadButton('DODGE L', '◀', 'LEFT'), PadButton('DODGE R', '▶', 'RIGHT'), PadButton('GUARD', '▼', 'DOWN')],
    rightPad: [PadButton('PUNCH', 'JAB', 'ACTION'), PadButton('4-BAR KO', 'UPPER', 'ACTION2')],
    bezelTop: Color(0xFF212529), bezelBottom: Color(0xFF101214), bezelBorder: Color(0xFF756031),
  ),
];

GameSpec specOf(String key) => kGames.firstWhere((g) => g.key == key);
