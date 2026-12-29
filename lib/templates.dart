// VERSION 39
// Ready designs for the first screen.
import 'package:flutter/material.dart';
import 'editor.dart';
import 'logo.dart';

const thumbGroup = 'থাম্বনেইল';
const logoGroup = 'লোগো';
const otherGroup = 'অন্যান্য';

/// A box with this layer name is a place for the person's own photo.
const photoSlot = 'ছবির জায়গা';

const backgrounds = [
  (0xFF0F2027, 0xFF2C5364), (0xFF141E30, 0xFF243B55),
  (0xFF000000, 0xFF434343), (0xFFFFFFFF, 0xFFE6E9F0),
  (0xFFFF512F, 0xFFDD2476), (0xFFF7971E, 0xFFFFD200),
  (0xFF11998E, 0xFF38EF7D), (0xFF2193B0, 0xFF6DD5ED),
  (0xFF4A00E0, 0xFF8E2DE2), (0xFFB31217, 0xFFE52D27),
  (0xFF134E5E, 0xFF71B280), (0xFFFFECD2, 0xFFFCB69F),
  // dark
  (0xFF232526, 0xFF414345), (0xFF0F0C29, 0xFF302B63),
  (0xFF200122, 0xFF6F0000), (0xFF000428, 0xFF004E92),
  (0xFF093028, 0xFF237A57),
  // bright
  (0xFFFC466B, 0xFF3F5EFB), (0xFF00C6FF, 0xFF0072FF),
  (0xFFF953C6, 0xFFB91D73), (0xFF56AB2F, 0xFFA8E063),
  (0xFFFF9966, 0xFFFF5E62),
  // soft
  (0xFFFBC2EB, 0xFFA6C1EE), (0xFFD4FC79, 0xFF96E6A1),
  (0xFFE0C3FC, 0xFF8EC5FC),
  // one colour
  (0xFFFFFFFF, 0xFFFFFFFF), (0xFF000000, 0xFF000000),
  (0xFFD32F2F, 0xFFD32F2F), (0xFF006A4E, 0xFF006A4E),
  (0xFF0D47A1, 0xFF0D47A1),
];

const readySizes = [
  ('YouTube থাম্বনেইল', 1280.0, 720.0),
  ('Logo 1:1', 2000.0, 2000.0),
  ('Logo 2:1', 2000.0, 1000.0),
  ('YouTube কভার', 2560.0, 1440.0),
  ('Facebook কভার', 1640.0, 624.0),
  ('Facebook পোস্ট', 1080.0, 1080.0),
  ('Instagram পোস্ট', 1080.0, 1350.0),
  ('Story', 1080.0, 1920.0),
  // print sizes, 300 pixels to an inch
  ('A4', 2480.0, 3508.0),
  ('A5 Flyer', 1748.0, 2480.0),
  ('A3 Poster', 3508.0, 4961.0),
  ('Visiting 89×51mm', 1051.0, 602.0),
  ('Credit card', 1011.0, 638.0),
  // banners drawn at 1:10
  ('Banner 6×3ft 1:10', 2160.0, 1080.0),
  ('Banner 8×4ft 1:10', 2880.0, 1440.0),
];

Shape slot(double l, double t, double r, double b, [double radius = 0]) =>
    box(l, t, r, b, 0xFF9AA0A6).copy(name: photoSlot, radius: radius);

Shape box(double l, double t, double r, double b, int color,
        [String type = 'rect']) =>
    Shape(type, [Offset(l, t), Offset(r, b)], Color(color), width: 0);

Shape words(String text, double x, double y, double size, int color) =>
    Shape('text', [Offset(x, y)], Color(color), text: text, size: size);

/// A line of Bangla in the middle of a 1080 wide page.
Shape mid(String text, double y, double size, int color,
    [String font = 'HindSiliguri']) {
  final s = words(text, 0, y, size, color).copy(font: font, bold: true);
  return s.shift(Offset((1080 - s.textPainter.width) / 2, 0));
}

/// Text that is made smaller when it is wider than [room].
Shape fit(String text, double x, double y, double room, double size, int color,
    {String font = 'HindSiliguri',
    bool center = false,
    double edge = 0,
    int edgeColor = 0xFF000000}) {
  var s = words(text, x, y, size, color).copy(
      font: font, bold: true, outline: edge, stroke: Color(edgeColor));
  var w = s.textPainter.width;
  if (w > room) {
    s = s.copy(size: size * room / w * 0.98);
    w = s.textPainter.width;
  }
  return center ? s.shift(Offset((room - w) / 2, 0)) : s;
}

class Template {
  const Template(this.name, this.w, this.h, this.build,
      [this.group = otherGroup]);
  final String name, group;
  final double w, h;
  final List<Shape> Function() build;
}

Template _thumb(String name, List<Shape> Function() build) =>
    Template(name, 1280, 720, build, thumbGroup);

Template _logo(String name, List<Shape> Function() build) =>
    Template(name, 1080, 1080, build, logoGroup);

final templates = <Template>[
  _thumb(
      'মোটিভেশন',
      () => [
            box(0, 0, 1280, 720, 0xFF141E30).copy(color2: const Color(0xFF243B55)),
            fit('হাল ছেড়ো না', 80, 190, 1120, 180, 0xFFFFD166,
                font: 'Galada', center: true),
            box(440, 505, 840, 517, 0xFFFFFFFF),
            fit('সফলতা আসবেই', 80, 550, 1120, 80, 0xFFFFFFFF, center: true),
          ]),
  _thumb(
      'খেলার খবর',
      () => [
            box(0, 0, 1280, 720, 0xFF06281F),
            box(0, 500, 1280, 720, 0xFF11998E),
            fit('টান টান ম্যাচ', 60, 90, 1160, 90, 0xFFFFFFFF, center: true),
            fit('শেষ ওভারে জয়!', 60, 230, 1160, 150, 0xFFFFD200,
                center: true, edge: 8),
            fit('হাইলাইটস দেখুন', 60, 560, 1160, 70, 0xFFFFFFFF,
                center: true),
          ]),
  _thumb(
      'মেগা সেল',
      () => [
            box(0, 0, 1280, 720, 0xFFFFD200),
            box(780, 110, 1260, 590, 0xFFB31217, 'oval'),
            fit('৭০%', 830, 190, 380, 160, 0xFFFFFFFF, center: true),
            fit('পর্যন্ত ছাড়', 830, 410, 380, 60, 0xFFFFD200, center: true),
            fit('মেগা সেল', 60, 160, 690, 170, 0xFFB31217),
            fit('সীমিত সময়ের অফার', 65, 450, 690, 70, 0xFF1E1E22),
          ]),
  _thumb(
      'চাকরির খবর',
      () => [
            box(0, 0, 1280, 720, 0xFFF4F7FB),
            box(0, 0, 1280, 170, 0xFF2456D6),
            fit('নিয়োগ বিজ্ঞপ্তি', 60, 20, 1160, 80, 0xFFFFFFFF, center: true),
            fit('নতুন চাকরি', 60, 240, 1160, 170, 0xFF0F172A, center: true),
            box(340, 530, 940, 650, 0xFFD7263D),
            fit('আবেদন চলছে', 360, 545, 560, 60, 0xFFFFFFFF, center: true),
          ]),
  _thumb(
      'ছবি + শিরোনাম',
      () => [
            box(0, 0, 1280, 720, 0xFF101828),
            slot(640, 0, 1280, 720),
            fit('আপনার', 50, 110, 550, 130, 0xFFFFFFFF),
            fit('শিরোনাম লিখুন', 50, 300, 550, 120, 0xFFFFD166),
            box(50, 540, 460, 650, 0xFFD7263D),
            fit('আজই দেখুন', 70, 550, 370, 55, 0xFFFFFFFF, center: true),
          ]),
  _thumb(
      'রিঅ্যাকশন',
      () => [
            box(0, 0, 1280, 720, 0xFFFFC83D),
            slot(60, 90, 600, 630, 270),
            fit('অবিশ্বাস্য!', 640, 130, 590, 150, 0xFFB3122E,
                font: 'Galada', center: true),
            fit('নিজেই দেখুন', 640, 420, 590, 90, 0xFF1E1E22, center: true),
          ]),
  Template(
      'অফার + ছবি',
      1080,
      1350,
      () => [
            box(0, 0, 1080, 1350, 0xFFB3122E),
            mid('বিশেষ অফার', 60, 130, 0xFFFFD166),
            slot(140, 320, 940, 1040, 40),
            mid('৫০% ছাড়', 1080, 150, 0xFFFFFFFF),
          ],
      thumbGroup),
  Template(
      'Facebook কভার',
      1640,
      624,
      () => [
            box(0, 0, 1640, 624, 0xFF0B5D4B),
            slot(1060, 62, 1560, 562, 250),
            fit('আপনার প্রতিষ্ঠান', 90, 150, 900, 120, 0xFFFFFFFF),
            fit('সেবা ও ঠিকানা লিখুন', 95, 370, 900, 60, 0xFFFFD166),
          ],
      thumbGroup),
  Template(
      'Story + ছবি',
      1080,
      1920,
      () => [
            box(0, 0, 1080, 1920, 0xFF15101F),
            slot(80, 300, 1000, 1420, 48),
            mid('আজকের গল্প', 80, 120, 0xFFFFFFFF, 'Galada'),
            mid('আপনার কথা লিখুন', 1560, 80, 0xFFFFD166),
          ],
      thumbGroup),
  _thumb(
      'ব্রেকিং নিউজ',
      () => [
            box(0, 0, 1280, 720, 0xFF101828),
            box(0, 0, 1280, 150, 0xFFD7263D),
            fit('ব্রেকিং নিউজ', 40, 10, 1200, 80, 0xFFFFFFFF, center: true),
            fit('আজকের বড় খবর', 60, 220, 1160, 150, 0xFFFFD166,
                center: true, edge: 8),
            box(60, 530, 1220, 660, 0xFFFFFFFF),
            fit('বিস্তারিত দেখুন ভিডিওতে', 80, 550, 1120, 60, 0xFF101828,
                center: true),
          ]),
  _thumb(
      'রান্না',
      () => [
            box(0, 0, 1280, 720, 0xFFFFC83D),
            box(760, 90, 1300, 630, 0xFFFFFFFF, 'oval'),
            box(820, 150, 1240, 570, 0xFFE8590C, 'oval'),
            fit('মজাদার', 70, 90, 660, 150, 0xFFB3122E, font: 'Galada'),
            fit('চিকেন বিরিয়ানি', 70, 300, 660, 110, 0xFF1E1E22),
            box(70, 520, 620, 640, 0xFFB3122E),
            fit('সহজ রেসিপি', 90, 535, 510, 60, 0xFFFFFFFF, center: true),
          ]),
  _thumb(
      'পড়াশোনা',
      () => [
            box(0, 0, 1280, 720, 0xFF0B5D4B),
            box(60, 60, 1220, 660, 0x22FFFFFF),
            fit('পরীক্ষার প্রস্তুতি', 100, 110, 1080, 90, 0xFFFFD166,
                center: true),
            fit('মাত্র ৭ দিনে', 100, 270, 1080, 165, 0xFFFFFFFF,
                center: true, edge: 8),
            fit('পুরো সাজেশন', 100, 530, 1080, 70, 0xFFB8F2D0, center: true),
          ]),
  _thumb(
      'ভ্রমণ ভ্লগ',
      () => [
            box(0, 0, 1280, 720, 0xFF38B6FF),
            box(940, 60, 1140, 260, 0xFFFFE066, 'oval'),
            box(-200, 480, 800, 1100, 0xFF2D6A4F, 'oval'),
            box(500, 520, 1500, 1100, 0xFF1B4332, 'oval'),
            fit('ঘুরে এলাম', 70, 80, 800, 100, 0xFF0F172A),
            fit('সাজেক ভ্যালি', 70, 240, 1140, 170, 0xFFFFFFFF,
                font: 'Galada', edge: 10, edgeColor: 0xFF0F172A),
          ]),
  _thumb(
      'টেক রিভিউ',
      () => [
            box(0, 0, 1280, 720, 0xFF0F172A),
            box(820, 80, 1180, 640, 0xFF22D3EE),
            box(845, 110, 1155, 610, 0xFF1E293B),
            fit('নতুন ফোন', 70, 110, 700, 140, 0xFF22D3EE),
            fit('কেনার আগে দেখুন', 70, 320, 700, 90, 0xFFFFFFFF),
            box(70, 500, 520, 620, 0xFFD7263D),
            fit('সম্পূর্ণ রিভিউ', 90, 515, 410, 55, 0xFFFFFFFF, center: true),
          ]),
  _thumb(
      'ইসলামিক',
      () => [
            box(0, 0, 1280, 720, 0xFF06281F),
            box(550, 40, 730, 220, 0xFFF2C14E, 'oval'),
            box(595, 25, 755, 185, 0xFF06281F, 'oval'),
            fit('জুমার দিনের', 80, 230, 1120, 90, 0xFFFFFFFF, center: true),
            fit('বিশেষ আমল', 80, 360, 1120, 180, 0xFFF2C14E,
                font: 'Galada', center: true),
          ]),
  _logo('গোল ব্যাজ', () => badge('Circle', const Offset(540, 540), 900, 1)),
  _logo('শিল্ড', () => badge('Shield', const Offset(540, 540), 900, 1)),
  _logo('সিল', () => badge('Seal', const Offset(540, 540), 900, 1)),
  _logo('রিবন', () => badge('Ribbon', const Offset(540, 540), 820, 1)),
  _logo(
      'দোকান',
      () => [
            box(0, 0, 1080, 1080, 0xFFFFF8E7),
            box(270, 130, 810, 670, 0xFF0B5D4B, 'oval'),
            fit('স', 270, 210, 540, 270, 0xFFFFD166,
                font: 'Galada', center: true),
            fit('স্বপ্ন স্টোর', 90, 680, 900, 140, 0xFF0B5D4B, center: true),
            fit('বিশ্বাসের ঠিকানা', 90, 900, 900, 60, 0xFF53357A,
                center: true),
          ]),
  _logo(
      'খাবার ঘর',
      () => [
            box(0, 0, 1080, 1080, 0xFFB3122E),
            box(120, 120, 960, 960, 0xFFFFF4E0, 'oval'),
            box(160, 160, 920, 920, 0xFFB3122E, 'oval'),
            box(190, 190, 890, 890, 0xFFFFF4E0, 'oval'),
            fit('রসনা', 240, 290, 600, 200, 0xFFB3122E,
                font: 'Galada', center: true),
            fit('খাবার ঘর', 240, 620, 600, 90, 0xFF1E1E22, center: true),
          ]),
  _logo(
      'টেক',
      () => [
            box(0, 0, 1080, 1080, 0xFF0F172A),
            box(340, 160, 740, 560, 0xFF2563EB).copy(radius: 90),
            fit('T', 340, 180, 400, 280, 0xFFFFFFFF,
                font: 'Poppins', center: true),
            fit('TechBari', 90, 640, 900, 160, 0xFFF8FAFC,
                font: 'Poppins', center: true),
            fit('আইটি সার্ভিস', 90, 860, 900, 70, 0xFF22D3EE, center: true),
          ]),
  Template(
      'ঈদ',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFF0B5D4B),
            box(390, 110, 690, 410, 0xFFFFD166, 'oval'),
            box(470, 80, 750, 360, 0xFF0B5D4B, 'oval'),
            mid('ঈদ মোবারক', 500, 160, 0xFFFFD166, 'Galada'),
            mid('আপনার নাম', 780, 60, 0xFFFFFFFF),
          ]),
  Template(
      'বৈশাখ',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFFFFF4E0),
            box(240, 130, 840, 730, 0xFFD7263D, 'oval'),
            mid('শুভ নববর্ষ', 340, 110, 0xFFFFFFFF, 'Galada'),
            mid('পহেলা বৈশাখ', 830, 90, 0xFFD7263D),
          ]),
  Template(
      'পূজা',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFFB3122E),
            box(140, 140, 940, 940, 0x33FFD166, 'oval'),
            mid('শুভ শারদীয়া', 420, 130, 0xFFFFD166, 'Galada'),
            mid('আপনার নাম', 690, 60, 0xFFFFFFFF),
          ]),
  Template(
      'অফার',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFFFFC83D),
            mid('বিশেষ অফার', 160, 130, 0xFF1E1E22),
            mid('৫০% ছাড়', 420, 200, 0xFFD7263D),
            mid('দোকানের নাম ও ঠিকানা', 850, 60, 0xFF1E1E22),
          ]),
  Template(
      'Poster',
      1080,
      1350,
      () => [
            box(0, 0, 1080, 1350, 0xFFFF7A3D),
            box(700, -200, 1300, 400, 0x33FFFFFF, 'oval'),
            words('BIG SALE', 90, 500, 170, 0xFFFFFFFF),
            words('Your text here', 95, 720, 70, 0xFF1E1E22),
          ]),
  Template(
      'Business card',
      1050,
      600,
      () => [
            box(0, 0, 1050, 600, 0xFF1E1E22),
            box(0, 0, 40, 600, 0xFFFF7A3D),
            words('Your Name', 110, 180, 90, 0xFFFFFFFF),
            words('Designer', 115, 300, 50, 0xFFFF7A3D),
            words('phone / email', 115, 430, 40, 0xFFBBBBBB),
          ]),
  Template(
      'Thumbnail',
      1280,
      720,
      () => [
            box(0, 0, 1280, 720, 0xFF2456D6),
            box(780, 110, 1280, 610, 0xFFFFC83D, 'oval'),
            words('YOUR TITLE', 70, 250, 120, 0xFFFFFFFF),
            words('Watch now', 75, 420, 60, 0xFFFFC83D),
          ],
      thumbGroup),
  Template(
      'Profile',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFF6C3FD1),
            box(140, 140, 940, 940, 0xFFFFFFFF, 'oval'),
            words('NAME', 370, 475, 120, 0xFF6C3FD1),
          ]),
];
