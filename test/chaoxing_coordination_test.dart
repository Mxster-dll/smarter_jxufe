import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_operation_queue.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_refresh_coordinator.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_session_coordinator.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart' as legacy;
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_dependencies.dart' as dependencies;
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_controller.dart' as controller;
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_detail_providers.dart' as details;
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_submit_provider.dart' as submits;
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

void main() {
  test('兼容导出与拆分文件使用同一个Provider对象，override仍生效', () {
    expect(identical(legacy.chaoxingRepositoryProvider, dependencies.chaoxingRepositoryProvider), isTrue);
    expect(identical(legacy.chaoxingControllerProvider, controller.chaoxingControllerProvider), isTrue);
    expect(identical(legacy.chaoxingWorkPaperProvider, details.chaoxingWorkPaperProvider), isTrue);
    expect(identical(legacy.chaoxingWorkSubmitProvider, submits.chaoxingWorkSubmitProvider), isTrue);
  });

  group('会话协调', () {
    test('并发建立会话只交换一张票据，返回同一会话', () async {
      final gate = Completer<void>();
      var tickets = 0;
      final coordinator = ChaoxingSessionCoordinator(
        auth: _Auth((_) async { await gate.future; return _alive(); }),
        fetchTicket: (_) async { tickets++; return const Right<Failure, String>('test-ticket'); },
      );
      final first = coordinator.getSession();
      final second = coordinator.getSession();
      gate.complete();
      final sessions = await Future.wait([first, second]);
      expect(tickets, 1);
      expect(identical(sessions.first, sessions.last), isTrue);
    });

    test('失败的会话建立不被缓存，之后可以重试', () async {
      var attempts = 0;
      final coordinator = _session((_) async {
        attempts++;
        if (attempts == 1) throw const FormatException('bridge failed');
        return _alive();
      });
      await expectLater(coordinator.getSession(), throwsFormatException);
      expect((await coordinator.getSession()).isAlive, isTrue);
      expect(attempts, 2);
    });

    test('清除会话后不共享未完成的换票，旧换票不得覆盖新会话', () async {
      final oldSession = _alive();
      final freshSession = _alive();
      final started = Completer<void>();
      final pending = Completer<ChaoxingSession>();
      var exchanges = 0;
      final coordinator = _session((_) async {
        if (++exchanges != 1) return freshSession;
        started.complete();
        return pending.future;
      });
      final old = coordinator.getSession();
      await started.future;
      coordinator.invalidate();
      final fresh = coordinator.getSession();
      try {
        expect(await fresh.timeout(const Duration(seconds: 1)), same(freshSession));
      } finally {
        pending.complete(oldSession);
        await old;
      }
      expect(await coordinator.getSession(), same(freshSession));
      expect(exchanges, 2);
    });

    test('会话过期恰好重试一次，第二次过期不再递归', () async {
      var tickets = 0;
      var calls = 0;
      final coordinator = _session((_) async { tickets++; return _alive(); });
      await expectLater(coordinator.run<void>((_) async {
        calls++;
        throw ChaoxingSessionExpiredException('expired');
      }), throwsA(isA<ChaoxingSessionExpiredException>()));
      expect(calls, 2);
      expect(tickets, 2);
    });

    test('runOnce 遇到会话过期不重放，下一次显式调用才重新换票', () async {
      var tickets = 0;
      var calls = 0;
      final coordinator = _session((_) async {
        tickets++;
        return _alive();
      });

      await expectLater(
        coordinator.runOnce<void>((_) async {
          calls++;
          throw ChaoxingSessionExpiredException('expired');
        }),
        throwsA(isA<ChaoxingSessionExpiredException>()),
      );
      expect(calls, 1);
      expect(tickets, 1);

      expect(await coordinator.runOnce((_) async {
        calls++;
        return 'done';
      }), 'done');
      expect(calls, 2);
      expect(tickets, 2);
    });

    test('runOnce 普通错误也只执行一次且不换票', () async {
      var tickets = 0;
      var calls = 0;
      final coordinator = _session((_) async {
        tickets++;
        return _alive();
      });

      await expectLater(
        coordinator.runOnce<void>((_) async {
          calls++;
          throw StateError('result unknown');
        }),
        throwsStateError,
      );
      expect(calls, 1);
      expect(tickets, 1);
    });

    test('runOnce 不清除并发期间已经更新的会话', () async {
      final gate = Completer<void>();
      var tickets = 0;
      final coordinator = _session((_) async {
        tickets++;
        return _alive();
      });
      final old = await coordinator.getSession();
      final writing = coordinator.runOnce<void>((session) async {
        expect(identical(session, old), isTrue);
        await gate.future;
        throw ChaoxingSessionExpiredException('expired');
      });

      final fresh = await coordinator.getSession(force: true);
      gate.complete();
      await expectLater(writing, throwsA(isA<ChaoxingSessionExpiredException>()));
      expect(identical(await coordinator.getSession(), fresh), isTrue);
      expect(tickets, 2);
    });

    test('风控和普通写入错误不会触发重换票或自动重试', () async {
      var tickets = 0;
      var calls = 0;
      final coordinator = _session((_) async { tickets++; return _alive(); });
      await expectLater(coordinator.run<void>((_) async {
        calls++;
        throw ChaoxingChallengedException('challenge');
      }), throwsA(isA<ChaoxingChallengedException>()));
      await expectLater(coordinator.run<void>((_) async {
        calls++;
        throw StateError('result unknown');
      }), throwsStateError);
      expect(calls, 2);
      expect(tickets, 1);
    });

    test('同时过期的多个读请求共用一次更新后的会话', () async {
      var tickets = 0;
      final coordinator = _session((_) async { tickets++; return _alive(); });
      final old = await coordinator.getSession();
      var calls = 0;
      Future<bool> read() => coordinator.run((s) async {
        calls++;
        if (identical(s, old)) throw ChaoxingSessionExpiredException('expired');
        return true;
      });
      expect(await Future.wait([read(), read(), read()]), everyElement(isTrue));
      expect(tickets, 2);
      expect(calls, 6);
    });
  });

  test('操作队列严格串行且一次失败不会阻止后续更新', () async {
    final queue = ChaoxingOperationQueue();
    final gate = Completer<void>();
    final order = <String>[];
    final refresh = queue.run(() async { order.add('refresh'); await gate.future; order.add('saved'); });
    final fail = queue.run<void>(() async { order.add('failed'); throw StateError('network'); });
    final handled = expectLater(fail, throwsStateError);
    final detail = queue.run(() async { order.add('detail'); return 7; });
    await Future<void>.delayed(Duration.zero);
    expect(order, ['refresh']);
    gate.complete();
    await refresh;
    await handled;
    expect(await detail, 7);
    expect(order, ['refresh', 'saved', 'failed', 'detail']);
  });

  group('扫描协调', () {
    test('可信空替换旧数据；作业与签到失败分别回填', () async {
      final courses = [_course('1'), _course('2'), _course('3')];
      final previous = ChaoxingSnapshot(courses: courses,
        works: courses.map(_work).toList(),
        signs: courses.map((c) => ChaoxingSign(activeId: 's${c.courseId}',
          courseId: c.courseId, classId: c.classId, courseName: c.name)).toList());
      final scan = ChaoxingRefreshCoordinator(
        readWorks: (c) async { if (c.courseId == '1') throw StateError('work unavailable'); return []; },
        readSigns: (c) async { if (c.courseId == '2') throw StateError('sign unavailable'); return []; },
        concurrency: 1, scanWindow: 2, currentTermCode: '261',
      );
      final result = await scan.scan(courses, previous: previous);
      expect(result.works.map((w) => w.courseId), ['1', '3']);
      expect(result.signs.map((s) => s.courseId), ['2', '3']);
      expect(result.failedCourseKeys, [courses[0].key]);
      expect(result.failedSignCourseKeys, [courses[1].key]);
      expect(result.confirmedSignCourseKeys, [courses[0].key]);
      expect(result.pendingCourseKeys, [courses[2].key]);
    });

    test('签到按教学班确认；失败和未尝试各自保留正确覆盖', () async {
      final selected = _course('1');
      const sibling = ChaoxingCourse(courseId: '1', classId: 'sibling',
        cpi: 'synthetic', name: '261学期 示例乙班');
      const archived = ChaoxingCourse(courseId: '2', classId: 'archived',
        cpi: 'synthetic', name: '252学期 示例往期班');
      const stillFailed = ChaoxingCourse(courseId: '3', classId: 'archived',
        cpi: 'synthetic', name: '252学期 示例未更新班');
      final courses = [selected, sibling, archived, stillFailed];
      final previous = ChaoxingSnapshot(courses: courses,
        confirmedSignCourseKeys: [sibling.key, archived.key],
        failedSignCourseKeys: [selected.key, stillFailed.key],
        signs: [for (final c in [selected, sibling]) ChaoxingSign(
          activeId: 'same-activity', courseId: c.courseId, classId: c.classId)],
      );
      final scan = ChaoxingRefreshCoordinator(
        readWorks: (_) async => [],
        readSigns: (course) async {
          if (course == sibling) throw StateError('sign unavailable');
          return [];
        },
        concurrency: 1, scanWindow: 0, currentTermCode: '261',
      );
      final result = await scan.scan(courses, previous: previous);
      expect(result.signs.map((sign) => sign.classId), [sibling.classId]);
      expect(result.confirmedSignCourseKeys, [selected.key, archived.key]);
      expect(result.failedSignCourseKeys, [sibling.key, stillFailed.key]);
      expect(result.skippedCourseKeys, [archived.key, stillFailed.key]);
    });

    test('风控后不再调度新课程，未扫课沿用旧作业', () async {
      final courses = [_course('1'), _course('2'), _course('3')];
      final calls = <String>[];
      final scan = ChaoxingRefreshCoordinator(
        readWorks: (c) async { calls.add(c.courseId); throw ChaoxingChallengedException('challenge'); },
        readSigns: (_) async => [], concurrency: 1, scanWindow: 20, currentTermCode: '261',
      );
      final result = await scan.scan(courses,
        previous: ChaoxingSnapshot(works: courses.map(_work).toList()));
      expect(calls, ['1']);
      expect(result.challenged, isTrue);
      expect(result.works.length, 3);
      expect(result.pendingCourseKeys, [courses[1].key, courses[2].key]);
    });

    test('本学期与往期分开，扫描窗口跨轮次前进', () async {
      final courses = [_course('1'), _course('2'), _course('3'),
        const ChaoxingCourse(courseId: '4', classId: 'class-4', cpi: 'cpi-4', name: '252学期 往期课')];
      final calls = <String>[];
      final scan = ChaoxingRefreshCoordinator(
        readWorks: (c) async { calls.add(c.courseId); return []; }, readSigns: (_) async => [],
        concurrency: 1, scanWindow: 2, currentTermCode: '261',
      );
      final first = await scan.scan(courses);
      await scan.scan(courses);
      expect(calls, ['1', '2', '3', '1']);
      expect(first.skippedCourseKeys, [courses.last.key]);
      expect(first.pendingCourseKeys, [courses[2].key]);
    });
  });
}

ChaoxingSessionCoordinator _session(Future<ChaoxingSession> Function(String) establish) =>
  ChaoxingSessionCoordinator(auth: _Auth(establish),
    fetchTicket: (_) async => const Right<Failure, String>('test-ticket'));

class _Auth extends ChaoxingAuthRemoteDataSource {
  _Auth(this.onEstablish) : super(ChaoxingHttpClient(Dio()));
  final Future<ChaoxingSession> Function(String) onEstablish;
  @override
  Future<ChaoxingSession> establishSession(String ticketUrl, {List<String>? trace}) => onEstablish(ticketUrl);
}

ChaoxingCourse _course(String id) => ChaoxingCourse(
  courseId: id, classId: 'class-$id', cpi: 'cpi-$id', name: '261学期 课程$id');
ChaoxingWork _work(ChaoxingCourse course) => ChaoxingWork(
  workId: 'work-${course.courseId}', title: '已有作业', courseId: course.courseId,
  courseName: course.name, status: ChaoxingWorkStatus.todo);
ChaoxingSession _alive() {
  final jar = SessionCookieJar();
  jar.absorb(Uri.parse('https://i.chaoxing.com/'), ['UID=test; Domain=.chaoxing.com']);
  return ChaoxingSession(jar: jar);
}
