import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';

/// A dashboard card may combine several readings and open a different title.
enum DashboardCard {
  electricity('电费余额', HomeServiceId.electricity),
  network('校园网', HomeServiceId.netFee),
  weighted('课程加权', HomeServiceId.grade),
  volunteer('志愿时长', HomeServiceId.volunteer),
  homework('作业', HomeServiceId.chaoxing),
  today('今日课程', HomeServiceId.schedule);

  const DashboardCard(this.label, this.destination);

  final String label;
  final HomeServiceId destination;
}
