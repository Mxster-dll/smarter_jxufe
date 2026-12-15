import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:smarter_jxufe/core/constants/hive_box_names.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

part 'curriculum_box_provider.g.dart';

@Riverpod(keepAlive: true)
Future<Box<Curriculum>> curriculumBox(CurriculumBoxRef ref) =>
    AppKernel.instance.typedBox<Curriculum>(curriculumBoxName);
