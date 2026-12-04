enum LeaveFlowNodeKind { start, task, revision, gateway, end }

enum LeaveFlowNode {
  start(LeaveFlowNodeKind.start, '开始'),
  apply(LeaveFlowNodeKind.task, '学生申请请假'),
  classTeacher(LeaveFlowNodeKind.task, '班主任审核'),
  revise(LeaveFlowNodeKind.revision, '申请人修改'),
  youthLeague(LeaveFlowNodeKind.task, '学院分团委审核'),
  facultyRoute(LeaveFlowNodeKind.gateway, null),
  deputySecretary(LeaveFlowNodeKind.task, '学院副书记审核'),
  partySecretary(LeaveFlowNodeKind.task, '学院党委书记审核'),
  directRoute(LeaveFlowNodeKind.gateway, null),
  studentAffairsRoute(LeaveFlowNodeKind.gateway, null),
  studentAffairs(LeaveFlowNodeKind.task, '学工部（处）审核'),
  end(LeaveFlowNodeKind.end, '结束');

  const LeaveFlowNode(this.kind, this.label);

  final LeaveFlowNodeKind kind;
  final String? label;
}

const _gatewayLabel = '条件分流';

enum LeaveFlowEdge {
  startApplication(LeaveFlowNode.start, LeaveFlowNode.apply),
  sendToClassTeacher(LeaveFlowNode.apply, LeaveFlowNode.classTeacher),
  sendToYouthLeague(LeaveFlowNode.classTeacher, LeaveFlowNode.youthLeague),
  afterYouthLeague(LeaveFlowNode.youthLeague, LeaveFlowNode.facultyRoute),
  takeDirectRoute(LeaveFlowNode.facultyRoute, LeaveFlowNode.directRoute),
  finishDirect(LeaveFlowNode.directRoute, LeaveFlowNode.end),
  sendToDeputySecretary(
    LeaveFlowNode.facultyRoute, LeaveFlowNode.deputySecretary, _gatewayLabel,
  ),
  finishAfterDeputySecretary(LeaveFlowNode.deputySecretary, LeaveFlowNode.end),
  sendToPartySecretary(
    LeaveFlowNode.facultyRoute, LeaveFlowNode.partySecretary, _gatewayLabel,
  ),
  afterPartySecretary(LeaveFlowNode.partySecretary, LeaveFlowNode.studentAffairsRoute),
  finishAfterFaculty(LeaveFlowNode.studentAffairsRoute, LeaveFlowNode.end),
  sendToStudentAffairs(LeaveFlowNode.studentAffairsRoute, LeaveFlowNode.studentAffairs),
  finishAfterStudentAffairs(LeaveFlowNode.studentAffairs, LeaveFlowNode.end),
  returnForRevision(LeaveFlowNode.classTeacher, LeaveFlowNode.revise, '退回修改'),
  resubmit(LeaveFlowNode.revise, LeaveFlowNode.classTeacher);

  const LeaveFlowEdge(this.from, this.to, [this.label]);

  final LeaveFlowNode from;
  final LeaveFlowNode to;
  final String? label;
}

/// 随应用发布的说明图，不是校方实时流程或本人申请的审批预测。
class LeaveFlowchart {
  const LeaveFlowchart();

  String get title => '请假流程图';
  String get gatewayLabel => _gatewayLabel;
  List<LeaveFlowNode> get nodes => LeaveFlowNode.values;
  List<LeaveFlowEdge> get edges => LeaveFlowEdge.values;
}
