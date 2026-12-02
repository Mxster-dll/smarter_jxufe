import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';

import '../domain/material_award_bridge.dart';

class ManualAwardRecordException extends AppException {
  const ManualAwardRecordException(super.message);
}

class ManualAwardLedger<T extends Object> {
  const ManualAwardLedger(this.rows, this.account, this.idOf, this.validate);

  final AccountScopedJsonList<T> rows;
  final String account;
  final String Function(T) idOf;
  final String? Function(T) validate;

  Future<List<T>> save(T row, {required bool replace}) async {
    final id = idOf(row);
    _validateId(id);
    final problem = validate(row);
    if (problem != null) throw ManualAwardRecordException(problem);
    final result = await rows.update(account, (values) {
      final index = values.indexWhere((value) => idOf(value) == id);
      if (replace) {
        if (index < 0) return null;
        return [...values]..[index] = row;
      }
      if (index >= 0) return null;
      return [...values, row];
    });
    if (!result.changed) {
      throw ManualAwardRecordException(
        replace ? '本账号没有指定的手填记录。' : '该手填记录 ID 已存在。',
      );
    }
    return result.values;
  }

  Future<({List<T> values, bool changed})> remove(String id) {
    _validateId(id);
    return rows.update(account, (values) {
      final kept = values.where((value) => idOf(value) != id).toList();
      return kept.length == values.length ? null : kept;
    });
  }

  void _validateId(String id) {
    if (id.trim().isEmpty || materialIdOfAwardId(id) != null) {
      throw const ManualAwardRecordException('只可修改有效 ID 对应的手填记录。');
    }
  }
}
