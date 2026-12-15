import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// Stable failures exposed by the network-service domain to GUI and CLI.
class NetworkServiceException extends AppException {
  /// Whether the user needs to configure the platform GUID first.
  final bool needGuid;
  final bool accountMismatch;

  const NetworkServiceException(
    super.message, {
    this.needGuid = false,
    this.accountMismatch = false,
  });
}

enum NetworkPackageWriteFailure { choiceUnavailable, rejected, outcomeUnknown }

class NetworkPackageWriteException extends AppException {
  const NetworkPackageWriteException(this.failure, super.message);

  final NetworkPackageWriteFailure failure;
}

enum NetworkStatusWriteFailure { alreadyEffective, rejected, outcomeUnknown }

enum NetworkStatusAction { stop, reopen }

enum NetworkDeviceWriteFailure { targetUnavailable, outcomeUnknown }

enum NetworkPasswordWriteFailure { invalidInput, rejected, outcomeUnknown }

enum NetworkProfileWriteFailure { rejected, outcomeUnknown }

class NetworkProfileWriteException extends AppException {
  const NetworkProfileWriteException(this.failure, super.message);

  final NetworkProfileWriteFailure failure;
}

class NetworkPasswordWriteException extends AppException {
  const NetworkPasswordWriteException(this.failure, super.message);

  final NetworkPasswordWriteFailure failure;
}

class NetworkDeviceWriteException extends AppException {
  const NetworkDeviceWriteException(this.failure, super.message);

  final NetworkDeviceWriteFailure failure;
}

class NetworkStatusWriteException extends AppException {
  const NetworkStatusWriteException(this.failure, super.message);

  final NetworkStatusWriteFailure failure;
}
