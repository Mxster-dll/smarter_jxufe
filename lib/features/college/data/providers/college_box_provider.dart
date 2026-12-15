import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'college_box_provider.g.dart';

@Riverpod(keepAlive: true)
Future<Box<College>> collegeBox(CollegeBoxRef ref) =>
    AppKernel.instance.typedBox<College>(collegeBoxName);
