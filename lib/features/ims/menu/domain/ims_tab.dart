import 'package:flutter/material.dart';

import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';

enum ImsTab {
  curriculum(ImsMenuEntry.curriculum, Icons.school, Colors.blue),
  schedule(ImsMenuEntry.schedule, Icons.calendar_today, Colors.green),
  grade(ImsMenuEntry.grade, Icons.grade, Colors.orange),
  graduationRequirements(ImsMenuEntry.graduationRequirements, Icons.verified, Colors.teal),
  studentInfo(ImsMenuEntry.studentInfo, Icons.person, Colors.purple);

  final ImsMenuEntry entry;
  String get title => entry.title;
  String get subtitle => entry.subtitle;
  final IconData icon;
  final Color color;

  const ImsTab(this.entry, this.icon, this.color);

  static ImsTab forEntry(ImsMenuEntry entry) => switch (entry) {
    ImsMenuEntry.curriculum => curriculum,
    ImsMenuEntry.schedule => schedule,
    ImsMenuEntry.grade => grade,
    ImsMenuEntry.graduationRequirements => graduationRequirements,
    ImsMenuEntry.studentInfo => studentInfo,
  };
}
