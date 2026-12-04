import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_store.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';

const _target = ChaoxingCourse(courseId: 'course-a', classId: 'class-a',
  cpi: 'synthetic', name: '261学期 示例课程甲');
const _otherClass = ChaoxingCourse(courseId: 'course-a', classId: 'class-b',
  cpi: 'synthetic', name: '261学期 示例课程乙班');
const _otherCourse = ChaoxingCourse(courseId: 'course-b', classId: 'class-a',
  cpi: 'synthetic', name: '261学期 示例课程乙');
const _oldCourse = ChaoxingCourse(courseId: 'course-old', classId: 'class-old',
  cpi: 'synthetic', name: '252学期 示例往期课程');

ChaoxingSign _sign(ChaoxingCourse course, String activity) => ChaoxingSign(
  courseId: course.courseId, classId: course.classId, activeId: activity,
  courseName: course.name, typeName: '二维码签到');

void main() {
  test('本课批量更新只请求目标课班；同courseId其它班、其它课、旧学期未知均不补全', () async {
    final target = _sign(_target, 'target');
    final otherClass = _sign(_otherClass, 'target');
    final otherCourse = _sign(_otherCourse, 'other');
    final old = _sign(_oldCourse, 'old');
    final incoming = _sign(_target, 'new');
    const legacy = ChaoxingSign(courseId: 'course-a', activeId: 'legacy');
    final signSource = _Signs([target.copyWith(
      status: ChaoxingSignStatus.signed, statusLoaded: true), incoming, legacy,
      _sign(_otherClass, 'leaked-class'), _sign(_otherCourse, 'leaked-course')]);
    final store = _Store();
    final repository = _repository(signSource, store);
    final previous = ChaoxingSnapshot(
      courses: const [_target, _otherClass, _otherCourse, _oldCourse],
      signs: [target, otherClass, otherCourse, old],
      failedSignCourseKeys: [_target.key, _otherClass.key, _otherCourse.key],
    );
    // Even legacy callers accidentally setting allCourses cannot widen an
    // explicit course request.
    final next = await repository.refreshSignsFull(previous,
      course: _target, allCourses: true);
    expect(signSource.listCalls, [_target.key]);
    expect(signSource.detailCalls, isEmpty, reason: '统计清单一次返回状态，批量更新不发逐活动请求');
    expect(signSource.detailCalls.every((s) => s.courseId == _target.courseId &&
      (s.classId.isEmpty || s.classId == _target.classId)), isTrue);
    expect(next.signs.where((s) => s.classId == _otherClass.classId).single,
      same(otherClass), reason: '同courseId同activeId的其它班缓存不能被替换');
    expect(next.signs.contains(otherCourse), isTrue);
    expect(next.signs.contains(old), isTrue);
    expect(next.signs.any((s) => s.activeId.startsWith('leaked-')), isFalse);
    expect(next.failedSignCourseKeys, [_otherClass.key, _otherCourse.key]);
    expect(next.signs.firstWhere((s) => s.activeId == 'target' && s.classId == _target.classId).status,
      ChaoxingSignStatus.signed, reason: '个人状态由本课批量响应直接保存');
    expect(store.saved, same(next));
  });

  test('旧的当前学期批量入口也不补全merged中往期课程未知状态', () async {
    final active = _sign(_target, 'target');
    final old = _sign(_oldCourse, 'old');
    final signSource = _Signs([active]);
    final repository = _repository(signSource, _Store());
    final next = await repository.refreshSignsFull(ChaoxingSnapshot(
      courses: const [_target, _oldCourse], signs: [active, old]));
    expect(signSource.listCalls, [_target.key]);
    expect(signSource.detailCalls, isEmpty);
    expect(next.signs.contains(old), isTrue);
  });

  test('本课批量接口失败保留旧记录且不逐条补查，保留其它课班覆盖标记', () async {
    final cached = _sign(_target, 'cached');
    final other = _sign(_otherClass, 'other');
    final source = _Signs([])..failList = true;
    final next = await _repository(source, _Store()).refreshSignsFull(
      ChaoxingSnapshot(courses: const [_target, _otherClass], signs: [cached, other],
        failedSignCourseKeys: [_target.key, _otherClass.key]),
      course: _target);
    expect(source.listCalls, [_target.key]);
    expect(source.detailCalls, isEmpty, reason: '统计接口失败也不悄悄降级为逐条请求');
    expect(next.signs.contains(other), isTrue);
    expect(next.failedSignCourseKeys.toSet(), {_target.key, _otherClass.key});
    expect(next.failedSignCourseKeys.length, 2, reason: '失败标记不能重复或跨班清除');
  });

  test('本课风控即停止后续状态请求，保留其它课程数据', () async {
    final target = _sign(_target, 'target');
    final other = _sign(_otherCourse, 'other');
    final source = _Signs([])..challenge = true;
    final next = await _repository(source, _Store()).refreshSignsFull(
      ChaoxingSnapshot(courses: const [_target, _otherCourse], signs: [target, other]),
      course: _target);
    expect(source.listCalls, [_target.key]);
    expect(source.detailCalls, isEmpty);
    expect(next.signs, [target, other]);
    expect(next.throttled, isTrue);
    expect(next.failedSignCourseKeys, [_target.key]);
  });

  test('批量更新区分本次成功、失败与未尝试，风控后不再请求', () async {
    final store = _Store();
    final old = _sign(_oldCourse, 'old');
    final source = _Signs([_sign(_target, 'new')])
      ..challengeCourseKey = _otherCourse.key;
    final repository = _repository(source, store);
    final snapshot = ChaoxingSnapshot(
      courses: const [_target, _otherCourse, _oldCourse],
      signs: [old],
      failedSignCourseKeys: [_oldCourse.key],
    );
    final progress = <(int, int)>[];
    final result = await repository.refreshSignStatistics(snapshot,
      allCourses: true, onProgress: (p) => progress.add((p.done, p.total)));
    expect(result.updatedCourseKeys, [_target.key]);
    expect(result.failedCourseKeys, [_otherCourse.key]);
    expect(result.pendingCourseKeys, [_oldCourse.key]);
    expect(result.throttled, isTrue);
    expect(result.snapshot.signs.map((sign) => sign.activeId), ['old', 'new']);
    expect(store.saved, same(result.snapshot));
    expect(progress.last, (2, 3));

    final cooling = await repository.refreshSignStatistics(result.snapshot, allCourses: true);
    expect(cooling.throttled, isTrue);
    expect(cooling.pendingCourseKeys, [_target.key, _otherCourse.key, _oldCourse.key]);
    expect(cooling.updatedCourseKeys, isEmpty);
    expect(cooling.failedCourseKeys, isEmpty);
    expect(source.listCalls, [_target.key, _otherCourse.key]);
    expect(source.detailCalls, isEmpty);
    expect(store.saved, same(result.snapshot));
  });
}

ChaoxingRepository _repository(_Signs source, _Store store) {
  final http = ChaoxingHttpClient(Dio());
  return ChaoxingRepository(
    auth: _Auth(http),
    mooc: ChaoxingMoocRemoteDataSource(http),
    notice: ChaoxingNoticeRemoteDataSource(http),
    sign: source,
    fetchTicket: (_) async => const Right<Failure, String>('synthetic-ticket'),
    store: store,
    currentTermCode: '261',
  );
}

class _Auth extends ChaoxingAuthRemoteDataSource {
  _Auth(super.http);
  @override
  Future<ChaoxingSession> establishSession(String ticketUrl, {List<String>? trace}) async {
    final jar = SessionCookieJar()
      ..absorb(Uri.parse('https://i.chaoxing.com'),
        ['UID=synthetic; Domain=.chaoxing.com']);
    return ChaoxingSession(jar: jar);
  }
}

class _Signs extends ChaoxingSignRemoteDataSource {
  _Signs(this.items) : super(ChaoxingHttpClient(Dio()));
  final List<ChaoxingSign> items;
  final List<String> listCalls = [];
  final List<ChaoxingSign> detailCalls = [];
  bool failList = false;
  bool challenge = false;
  String? challengeCourseKey;

  @override
  Future<List<ChaoxingSign>> signsOf(ChaoxingSession session, ChaoxingCourse course) async {
    listCalls.add(course.key);
    if (challenge || course.key == challengeCourseKey) {
      throw ChaoxingChallengedException('synthetic challenge');
    }
    if (failList) throw StateError('synthetic list failure');
    return items;
  }

  @override
  Future<ChaoxingSign> detailOf(ChaoxingSession session, ChaoxingSign sign) async {
    detailCalls.add(sign);
    return sign.copyWith(statusLoaded: true, status: ChaoxingSignStatus.signed);
  }
}

class _Store implements ChaoxingStore {
  ChaoxingSnapshot? saved;
  @override
  bool get hasSnapshot => saved != null;
  @override
  Future<void> save(ChaoxingSnapshot snapshot) async { saved = snapshot; }
  @override
  Future<ChaoxingSnapshot?> load() async => saved;
  @override
  Future<void> clear() async { saved = null; }
}
