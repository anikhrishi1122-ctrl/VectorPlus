// TABLE TEMPLATES FILE V2: ready-made tables, Bangla and English sets.
import 'package:flutter/material.dart';
import 'formula.dart';

/// A filled-in start for a new table. The first [head] rows are headings.
class TableStart {
  const TableStart(this.rows,
      {this.head = 1,
      this.total = false,
      this.stripes = true,
      this.equal = false,
      this.red = const []});
  final List<List<String>> rows;
  final int head;
  final bool total, stripes, equal; // total: the last row is a sum row
  final List<int> red; // columns written in red (weekends)
}

typedef TableChoice = ({IconData icon, String name, TableStart? start});

const _bnDigits = '০১২৩৪৫৬৭৮৯';
String _bn(int n) => '$n'.split('').map((d) => _bnDigits[int.parse(d)]).join();

// cells are parted by |
List<String> _r(String line) => line.split('|');

/// [count] rows with a serial number first and empty cells after it.
List<List<String>> _blank(int count, int cols, {bool bangla = false}) => [
      for (var i = 1; i <= count; i++)
        [bangla ? _bn(i) : '$i', ...List.filled(cols - 1, '')]
    ];

/// [each] gives a column a formula in every row (# is the row number);
/// [sum] lists the columns added up in the total row.
TableStart _sheet(String head, int rows,
    {bool bangla = false,
    String? total,
    Map<int, String> each = const {},
    List<int> sum = const []}) {
  final body = _blank(rows, _r(head).length, bangla: bangla);
  for (var i = 0; i < body.length; i++) {
    for (final e in each.entries) {
      body[i][e.key] = e.value.replaceAll('#', '${i + 2}');
    }
  }
  return TableStart([
    _r(head),
    ...body,
    if (total != null) _sums(_r(total), rows, sum),
  ], total: total != null);
}

/// Puts =SUM(..) of the rows 2 to [rows]+1 into the columns of a total row.
List<String> _sums(List<String> line, int rows, List<int> columns) {
  for (final c in columns) {
    line[c] = '=SUM(${cellName(1, c)}:${cellName(rows, c)})';
  }
  return line;
}

// somiti: 10 members, 500 taka each, every month
TableStart _monthly() => TableStart([
      _r('ক্রম|সদস্যের নাম|চাঁদা|জমার তারিখ|জমা|বাকি|স্বাক্ষর'),
      for (var i = 1; i <= 10; i++)
        [_bn(i), 'সদস্য ${_bn(i)}', '৫০০', '', '', '=C${i + 1}-E${i + 1}', ''],
      _sums(_r('|মোট|||||'), 10, [2, 4, 5]),
    ], total: true);

TableStart _halfYear(List<String> months) => TableStart([
      ['ক্রম', 'সদস্যের নাম', ...months, 'মোট'],
      for (var i = 1; i <= 10; i++)
        [_bn(i), 'সদস্য ${_bn(i)}', ...List.filled(6, ''), '=SUM(C${i + 1}:H${i + 1})'],
      _sums(['', 'মোট', ...List.filled(7, '')], 10, [2, 3, 4, 5, 6, 7, 8]),
    ], total: true);

TableStart _savings() => TableStart([
      _r('ক্রম|সদস্যের নাম|মাসিক|মাস|মোট জমা'),
      for (var i = 1; i <= 10; i++)
        [_bn(i), 'সদস্য ${_bn(i)}', '৫০০', '১২', '=C${i + 1}*D${i + 1}'],
      _sums(_r('|মোট|||'), 10, [2, 4]),
    ], total: true);

List<TableChoice> tableChoices(bool bangla) {
  const plain = TableStart([
    ['Item', 'Price', 'Qty'],
    ['Rice', '80', '5'],
    ['Lentils', '120', '2'],
  ], stripes: false, equal: true);
  if (bangla) {
    return [
      (icon: Icons.grid_on, name: 'সাধারণ', start: plain),
      (icon: Icons.calendar_month, name: 'ক্যালেন্ডার', start: null),
      (icon: Icons.groups, name: 'সমিতি চাঁদা', start: _monthly()),
      (icon: Icons.looks_one_outlined, name: 'জানু–জুন', start: _halfYear(_r('জানু|ফেব্রু|মার্চ|এপ্রিল|মে|জুন'))),
      (icon: Icons.looks_two_outlined, name: 'জুলাই–ডিসে', start: _halfYear(_r('জুলাই|আগস্ট|সেপ্টে|অক্টো|নভে|ডিসে'))),
      (icon: Icons.payments_outlined, name: 'ঋণ কিস্তি', start: _sheet('ক্রম|সদস্যের নাম|ঋণ|কিস্তি|পরিশোধ|বাকি|তারিখ', 10, bangla: true, total: '|মোট|||||', each: {5: '=C#-E#'}, sum: [2, 4, 5])),
      (icon: Icons.account_balance_wallet_outlined, name: 'আয়-ব্যয়', start: _sheet('ক্রম|তারিখ|বিবরণ|আয়|ব্যয়|জের', 10, bangla: true, total: '||মোট|||', sum: [3, 4])),
      (icon: Icons.savings_outlined, name: 'সঞ্চয় হিসাব', start: _savings()),
      (icon: Icons.receipt_long, name: 'ক্যাশ মেমো', start: _sheet('ক্রম|পণ্যের বিবরণ|পরিমাণ|দর|টাকা', 8, bangla: true, total: '|সর্বমোট|||', each: {4: '=C#*D#'}, sum: [4])),
      (icon: Icons.menu_book, name: 'বাকির খাতা', start: _sheet('ক্রম|তারিখ|ক্রেতার নাম|মোবাইল|বাকি|জমা|পাওনা', 10, bangla: true, each: {6: '=E#-F#'})),
      (icon: Icons.shopping_basket_outlined, name: 'বাজার খরচ', start: const TableStart([
        ['পণ্য', 'পরিমাণ', 'দর', 'টাকা'],
        ['চাল', '', '', '=B2*C2'], ['ডাল', '', '', '=B3*C3'], ['তেল', '', '', '=B4*C4'],
        ['আটা', '', '', '=B5*C5'], ['চিনি', '', '', '=B6*C6'], ['লবণ', '', '', '=B7*C7'],
        ['মাছ', '', '', '=B8*C8'], ['মাংস', '', '', '=B9*C9'], ['সবজি', '', '', '=B10*C10'],
        ['মোট', '', '', '=SUM(D2:D10)'],
      ], total: true)),
      (icon: Icons.how_to_reg_outlined, name: 'হাজিরা', start: _sheet('রোল|নাম|শনি|রবি|সোম|মঙ্গল|বুধ|বৃহঃ', 15, bangla: true)),
      (icon: Icons.badge_outlined, name: 'বেতন শিট', start: _sheet('ক্রম|নাম|পদবি|মূল বেতন|ভাতা|কর্তন|মোট|স্বাক্ষর', 8, bangla: true, total: '|মোট||||||', each: {6: '=D#+E#-F#'}, sum: [3, 4, 5, 6])),
      (icon: Icons.schedule, name: 'ক্লাস রুটিন', start: TableStart([
        _r('বার|১ম|২য়|৩য়|৪র্থ|৫ম|৬ষ্ঠ'),
        for (final day in _r('শনি|রবি|সোম|মঙ্গল|বুধ|বৃহঃ')) [day, ...List.filled(6, '')],
      ])),
      (icon: Icons.school_outlined, name: 'ফলাফল', start: _sheet('রোল|নাম|বাংলা|ইংরেজি|গণিত|বিজ্ঞান|মোট|GPA', 10, bangla: true, each: {6: '=SUM(C#:F#)'})),
    ];
  }
  return [
    (icon: Icons.grid_on, name: 'Blank', start: plain),
    (icon: Icons.calendar_month, name: 'Calendar', start: null),
    (icon: Icons.receipt_long, name: 'Invoice', start: _sheet('No.|Description|Qty|Unit price|Amount', 8, total: '|Total|||', each: {4: '=C#*D#'}, sum: [4])),
    (icon: Icons.account_balance_wallet_outlined, name: 'Budget', start: const TableStart([
      ['Category', 'Planned', 'Actual', 'Difference'],
      ['Income', '', '', '=B2-C2'], ['Housing', '', '', '=B3-C3'], ['Food', '', '', '=B4-C4'],
      ['Transport', '', '', '=B5-C5'], ['Utilities', '', '', '=B6-C6'], ['Health', '', '', '=B7-C7'],
      ['Savings', '', '', '=B8-C8'], ['Other', '', '', '=B9-C9'], ['Total spent', '=SUM(B3:B9)', '=SUM(C3:C9)', '=SUM(D3:D9)'],
    ], total: true)),
    (icon: Icons.payments_outlined, name: 'Expenses', start: _sheet('No.|Date|Description|Category|Amount', 10, total: '||Total||', sum: [4])),
    (icon: Icons.checklist, name: 'To-do', start: _sheet('No.|Task|Priority|Due|Done', 10)),
    (icon: Icons.account_tree_outlined, name: 'Project', start: _sheet('No.|Task|Owner|Start|End|Status', 8)),
    (icon: Icons.timer_outlined, name: 'Timesheet', start: TableStart([
      _r('Day|Start|End|Break|Hours'),
      for (final day in _r('Mon|Tue|Wed|Thu|Fri|Sat|Sun')) [day, '', '', '', ''],
      _r('Total||||'),
    ], total: true)),
    (icon: Icons.inventory_2_outlined, name: 'Inventory', start: _sheet('No.|Item|SKU|In stock|Reorder at|Unit cost', 10)),
    (icon: Icons.how_to_reg_outlined, name: 'Attendance', start: _sheet('No.|Name|Mon|Tue|Wed|Thu|Fri', 15)),
    (icon: Icons.schedule, name: 'Week plan', start: TableStart([
      _r('Day|Morning|Afternoon|Evening'),
      for (final day in _r('Mon|Tue|Wed|Thu|Fri|Sat|Sun')) [day, '', '', ''],
    ])),
    (icon: Icons.school_outlined, name: 'Grades', start: _sheet('No.|Student|Test 1|Test 2|Exam|Total|Grade', 10, each: {5: '=SUM(C#:E#)'})),
    (icon: Icons.contacts_outlined, name: 'Contacts', start: _sheet('No.|Name|Phone|Email|City', 10)),
    (icon: Icons.repeat, name: 'Habits', start: _sheet('No.|Habit|Mon|Tue|Wed|Thu|Fri|Sat|Sun', 8)),
    (icon: Icons.sell_outlined, name: 'Price list', start: _sheet('No.|Product|Size|Price', 10)),
  ];
}

List<String> monthNames(bool bangla) => _r(bangla
    ? 'জানুয়ারি|ফেব্রুয়ারি|মার্চ|এপ্রিল|মে|জুন|জুলাই|আগস্ট|সেপ্টেম্বর|অক্টোবর|নভেম্বর|ডিসেম্বর'
    : 'January|February|March|April|May|June|July|August|September|October|November|December');

/// One month, Sunday first. Weekends are red: Fri-Sat in Bangla, Sat-Sun else.
TableStart calendarTable(int year, int month, bool bangla) {
  final lead = DateTime(year, month, 1).weekday % 7;
  final days = DateTime(year, month + 1, 0).day;
  final cells = [
    ...List.filled(lead, ''),
    for (var d = 1; d <= days; d++) bangla ? _bn(d) : '$d',
  ];
  while (cells.length % 7 != 0) {
    cells.add('');
  }
  return TableStart([
    ['', '', '', monthNames(bangla)[month - 1], bangla ? _bn(year) : '$year', '', ''],
    _r(bangla ? 'রবি|সোম|মঙ্গল|বুধ|বৃহঃ|শুক্র|শনি' : 'Sun|Mon|Tue|Wed|Thu|Fri|Sat'),
    for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7),
  ], head: 2, stripes: false, equal: true, red: bangla ? const [5, 6] : const [6, 0]);
}
