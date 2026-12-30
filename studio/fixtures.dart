import 'domain/entities/teacher.dart';
import 'features/ims/schedule/domain/schedule_entry.dart';
import 'features/ims/schedule/domain/class_time.dart';
import 'features/ims/public_query/domain/classroom_free.dart';
import 'features/ims/public_query/domain/free_time.dart';
import 'features/aa/domain/aa_models.dart';

const names = [
  '高等数学',
  '大学英语',
  '微观经济学',
  '程序设计',
  '会计学',
  '体育',
  '统计学',
  '金融学',
  '艺术鉴赏',
  '线性代数',
  '管理学',
  '数据结构',
  '读书会',
  '经济史',
];
final courses = [
  for (final (i, (day, start, end, parity)) in [
    (1, 1, 2, 0),
    (1, 3, 5, 0),
    (1, 8, 9, 0),
    (2, 3, 5, 0),
    (2, 6, 7, 0),
    (3, 1, 2, 0),
    (3, 6, 7, 0),
    (4, 1, 2, 0),
    (4, 8, 9, 0),
    (5, 3, 5, 0),
    (5, 6, 7, 0),
    (2, 10, 12, 0),
    (3, 3, 5, 2),
    (4, 3, 5, 1),
  ].indexed)
    ScheduleEntry(
      classCode: 'A',
      className: '本班',
      courseCode: 'demo$i',
      courseName: names[i],
      totalHours: 32,
      credits: 2,
      studyNature: '必修',
      teacher: Teacher(code: 'T$i', name: '教师${"甲乙丙丁"[i % 4]}'),
      selectionStatus: '已选',
      isCrossMajor: false,
      hasTextbook: false,
      classTimes: [
        ClassTime(
          startWeek: 1,
          endWeek: 24,
          weekParity: [
            WeekParity.every,
            WeekParity.odd,
            WeekParity.even,
          ][parity],
          dayOfWeek: DayOfWeek.values[day - 1],
          startPeriod: start,
          endPeriod: end,
          classroom: roomName(i),
        ),
      ],
    ),
];

String roomName(int i) => '一教${(i ~/ 5 + 1) * 100 + i % 5 + 1}';

final otherClasses = [
  for (final offset in [1, 2])
    [
      for (final c in courses.take(10))
        for (final t in c.classTimes)
          ScheduleSlot(
            weekday: (t.dayOfWeek.dayIndex + offset - 1) % 5 + 1,
            startPeriod: t.startPeriod,
            endPeriod: t.endPeriod,
            courseName: c.courseName,
            parity: t.weekParity,
          ),
    ],
];

List<ClassroomOccupancy> roomsFor(Map<String, List<ScheduleSlot>> assigned) => [
  for (int i = 0; i < 15; i++)
    ClassroomOccupancy(
      classroom: ClassroomInfo(
        code: 'R$i',
        name: roomName(i),
        capacity: 30 + (i % 4) * 20,
        kind: '多媒体',
      ),
      building: '一教',
      slots: [
        ...?assigned[roomName(i)],
        for (int day = 1; day <= 7; day++)
          for (final start in [1, 3, 6, 8, 10])
            if ((i * 3 + day * 2 + start) % 7 < 3)
              ScheduleSlot(
                weekday: day,
                startPeriod: start,
                endPeriod: start + 1,
                parity: (i + day) % 3 == 0 ? WeekParity.odd : WeekParity.every,
                courseName: '选修课',
              ),
      ],
    ),
];

const members = [
  AaMember(id: 'a', name: '同学甲'),
  AaMember(id: 'b', name: '同学乙'),
  AaMember(id: 'c', name: '同学丙'),
];
final date = DateTime(2026, 10, 21);
List<AaExpense> sampleBills() => [
  for (final (id, title, amount) in [('a', '聚餐', 128.0), ('b', '打车', 26.5)])
    AaExpense(
      id: id,
      title: title,
      amount: amount,
      payerId: id,
      participantIds: ['a', 'b', 'c'],
      date: date,
      createdAt: date,
    ),
];
