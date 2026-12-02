/// 默认提前量：30 分钟。
const int classReminderDefaultLeadMinutes = 30;

/// GUI 和 CLI 共用的提前量预设（分钟）。
const List<int> classReminderLeadOptions = <int>[5, 10, 15, 20, 30, 45, 60];

/// 旧存档的提前量下限 / 上限；不用于校验新输入。
const int classReminderMinLeadMinutes = 1;
const int classReminderMaxLeadMinutes = 120;

int clampClassReminderLead(int minutes) =>
    minutes.clamp(classReminderMinLeadMinutes, classReminderMaxLeadMinutes);
