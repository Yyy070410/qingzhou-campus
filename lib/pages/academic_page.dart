import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/campus_models.dart';
import '../services/zhengfang_service.dart';
import '../state/app_store.dart';
import '../widgets/webview_login_page.dart';

class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key});

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  int _viewWeek = 1;
  bool _loading = false;
  bool _gradesAllTerms = false;

  // 空闲教室筛选状态
  FreeClassroomOptions? _roomOpts;
  String _selectedCampus = '';
  String _selectedBuilding = '';
  int _roomWeek = 1;
  int _roomWeekday = DateTime.now().weekday.clamp(1, 7);
  int _roomStartSec = 1;
  int _roomEndSec = 2;
  List<FreeClassroomItem> _freeRooms = [];
  bool _roomQueried = false;

  static const _courseColors = [
    Color(0xFFE3F2FD),
    Color(0xFFE8F5E9),
    Color(0xFFFFF3E0),
    Color(0xFFF3E5F5),
    Color(0xFFE0F7FA),
    Color(0xFFFCE4EC),
    Color(0xFFEDE7F6),
    Color(0xFFFFFDE7),
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<AppStore>();
      setState(() {
        _viewWeek = store.currentWeek;
        _roomWeek = store.currentWeek;
      });
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openLoginDialog() async {
    final store = context.read<AppStore>();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final yzmCtrl = TextEditingController();
    Uint8List? captchaBytes;
    var needCaptcha = false;
    var busy = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          Future<void> doPrepare() async {
            setDlgState(() {
              busy = true;
              errorMsg = null;
            });
            try {
              final p = await store.zhengfang.prepare(store.jwxtUrl);
              setDlgState(() {
                needCaptcha = p.needCaptcha;
                captchaBytes = p.captchaBytes;
              });
            } catch (e) {
              setDlgState(() => errorMsg = '连接教务失败: $e');
            } finally {
              setDlgState(() => busy = false);
            }
          }

          Future<void> doLogin() async {
            if (userCtrl.text.trim().isEmpty || passCtrl.text.isEmpty) {
              setDlgState(() => errorMsg = '请输入学号与密码');
              return;
            }
            setDlgState(() {
              busy = true;
              errorMsg = null;
            });
            try {
              final res = await store.zhengfang.login(
                rawUrl: store.jwxtUrl,
                username: userCtrl.text.trim(),
                password: passCtrl.text,
                yzm: yzmCtrl.text.trim(),
              );
              if (res.ok) {
                await store.persistZhengfangSession();
                if (res.semesters != null) {
                  store.applySemesters(res.semesters!);
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
                _toast('正方教务登录成功，正在拉取课表...');
                await _refreshSchedule();
              } else {
                setDlgState(() {
                  errorMsg = res.message;
                  needCaptcha = res.needCaptcha;
                  captchaBytes = res.captchaBytes;
                });
              }
            } catch (e) {
              setDlgState(() => errorMsg = e.toString().replaceFirst('Exception: ', ''));
            } finally {
              setDlgState(() => busy = false);
            }
          }

          Future<void> doWebViewLogin() async {
            Navigator.of(ctx).pop();
            final uri = Uri.parse(store.jwxtUrl);
            final cookie = await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => WebViewPortalPage(
                  title: '正方教务网页登录',
                  initialUrl: '${store.jwxtUrl}xtgl/login_slogin.html',
                  cookieDomains: [uri.host],
                  collectCookies: true,
                  mobileUa: false,
                  hintBanner: '在下方完成教务登录并进入首页后，点击右上角「我已登录」自动同步凭证。',
                ),
              ),
            );
            if (cookie == null || cookie.isEmpty) return;
            setState(() => _loading = true);
            try {
              final res = await store.zhengfang.loginWithCookie(store.jwxtUrl, cookie);
              if (res.ok) {
                await store.persistZhengfangSession();
                if (res.semesters != null) store.applySemesters(res.semesters!);
                _toast('网页登录凭证已同步');
                await _refreshSchedule();
              } else {
                _toast(res.message);
              }
            } catch (e) {
              _toast('同步失败: $e');
            } finally {
              if (mounted) setState(() => _loading = false);
            }
          }

          return AlertDialog(
            title: const Text('登录正方教务系统'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    store.jwxtUrl,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                      labelText: '学号',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '教务密码',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (needCaptcha) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: yzmCtrl,
                            decoration: const InputDecoration(
                              labelText: '验证码',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: busy ? null : doPrepare,
                          child: captchaBytes != null && captchaBytes!.isNotEmpty
                              ? Image.memory(captchaBytes!, height: 42)
                              : const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Text('点击刷新'),
                                ),
                        ),
                      ],
                    ),
                  ],
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy ? null : doWebViewLogin,
                      icon: const Icon(Icons.public, size: 16),
                      label: const Text('学校需要统一认证？改用应用内网页登录'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: busy ? null : doLogin,
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('登录'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _ensureSemesters(AppStore store) async {
    if (!store.zhengfang.loggedIn) {
      await _openLoginDialog();
      return store.zhengfang.loggedIn;
    }
    if (store.xnmOptions.isEmpty) {
      final s = await store.zhengfang.fetchSemesters();
      if (!s.verified) {
        await store.logoutZhengfang();
        _toast('教务会话已过期，请重新登录');
        await _openLoginDialog();
        return store.zhengfang.loggedIn;
      }
      store.applySemesters(s);
    }
    return true;
  }

  Future<void> _refreshSchedule() async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (!await _ensureSemesters(store)) return;
      final res = await store.zhengfang.fetchSchedule(
        store.selectedXnm,
        store.selectedXqm,
      );
      await store.saveSchedule(res);
      await store.persistZhengfangSession();
      _toast('已同步 ${res.courses.length} 门课程');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshGrades() async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (!await _ensureSemesters(store)) return;
      final res = await store.zhengfang.fetchGrades(
        xnm: _gradesAllTerms ? '' : store.selectedXnm,
        xqm: _gradesAllTerms ? '' : store.selectedXqm,
      );
      await store.saveGrades(res);
      _toast('已加载 ${res.grades.length} 条成绩');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshExams() async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (!await _ensureSemesters(store)) return;
      final list = await store.zhengfang.fetchExams(
        xnm: store.selectedXnm,
        xqm: store.selectedXqm,
      );
      await store.saveExams(list);
      _toast('已加载 ${list.length} 条考试安排');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadRoomOptionsAndQuery() async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (!await _ensureSemesters(store)) return;
      if (_roomOpts == null) {
        final opts = await store.zhengfang.fetchFreeClassroomOptions();
        setState(() {
          _roomOpts = opts;
          _selectedCampus = opts.selectedCampus;
          _selectedBuilding = opts.selectedBuilding;
        });
      }
      final rooms = await store.zhengfang.fetchFreeClassrooms(
        xnm: store.selectedXnm,
        xqm: store.selectedXqm,
        xqhId: _selectedCampus,
        lh: _selectedBuilding,
        week: _roomWeek,
        weekday: _roomWeekday,
        startSec: _roomStartSec,
        endSec: _roomEndSec,
      );
      setState(() {
        _freeRooms = rooms;
        _roomQueried = true;
      });
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshProfileAndNews() async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (!await _ensureSemesters(store)) return;
      final res = await store.zhengfang.fetchProfileAndNews();
      await store.saveProfileAndNews(res.profile, res.news);
      _toast('学籍与教务公告已更新');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showCourseDetail(CourseItem c) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              c.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _infoRow(Icons.person_outline, '教师', c.teacher),
            _infoRow(Icons.place_outlined, '地点', c.location),
            _infoRow(
              Icons.schedule_outlined,
              '时间',
              '周${_weekdayChar(c.weekday)} 第${c.startSection}-${c.endSection}节 ${c.jcRaw}',
            ),
            _infoRow(Icons.date_range_outlined, '周次', c.weeksRaw),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.black54),
          const SizedBox(width: 8),
          Text('$label：', style: const TextStyle(color: Colors.black54)),
          Expanded(child: Text(value.isEmpty ? '—' : value)),
        ],
      ),
    );
  }

  String _weekdayChar(int wd) {
    const chars = ['一', '二', '三', '四', '五', '六', '日'];
    return chars[(wd - 1).clamp(0, 6)];
  }

  Widget _buildScheduleTab(AppStore store) {
    final weekCourses =
        store.courses.where((c) => c.isInWeek(_viewWeek)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              IconButton(
                onPressed: _viewWeek > 1
                    ? () => setState(() => _viewWeek--)
                    : null,
                icon: const Icon(Icons.chevron_left),
                visualDensity: VisualDensity.compact,
              ),
              Text(
                '第 $_viewWeek 周',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              IconButton(
                onPressed: _viewWeek < 20
                    ? () => setState(() => _viewWeek++)
                    : null,
                icon: const Icon(Icons.chevron_right),
                visualDensity: VisualDensity.compact,
              ),
              if (store.semesterLabel.isNotEmpty)
                Expanded(
                  child: Text(
                    store.semesterLabel,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                )
              else
                const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _refreshSchedule,
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('同步课表'),
              ),
            ],
          ),
        ),
        if (store.courses.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.calendar_month_outlined,
                      size: 48, color: Colors.black26),
                  const SizedBox(height: 8),
                  const Text('暂无本地课表，登录后一键导入'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _openLoginDialog,
                    child: const Text('登录正方教务'),
                  ),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 16),
              child: _buildTimetableGrid(weekCourses),
            ),
          ),
      ],
    );
  }

  Widget _buildTimetableGrid(List<CourseItem> courses) {
    const rowHeight = 52.0;
    const totalSections = 12;
    const leftColWidth = 28.0;
    final todayWd = DateTime.now().weekday;

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: leftColWidth),
            for (var wd = 1; wd <= 7; wd++)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: wd == todayWd
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '周${_weekdayChar(wd)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          wd == todayWd ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: rowHeight * totalSections,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: leftColWidth,
                child: Column(
                  children: [
                    for (var s = 1; s <= totalSections; s++)
                      SizedBox(
                        height: rowHeight,
                        child: Center(
                          child: Text(
                            '$s',
                            style: const TextStyle(
                                fontSize: 11, color: Colors.black45),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final colWidth = constraints.maxWidth / 7;
                    return Stack(
                      children: [
                        for (var s = 0; s < totalSections; s++)
                          Positioned(
                            top: s * rowHeight,
                            left: 0,
                            right: 0,
                            child: Divider(
                              height: 1,
                              color: Colors.grey.withOpacity(0.18),
                            ),
                          ),
                        for (final c in courses)
                          Positioned(
                            left: (c.weekday - 1) * colWidth + 1.5,
                            top: (c.startSection - 1) * rowHeight + 1.5,
                            width: colWidth - 3,
                            height:
                                (c.endSection - c.startSection + 1) * rowHeight -
                                    3,
                            child: InkWell(
                              onTap: () => _showCourseDetail(c),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: _courseColors[
                                      c.name.hashCode.abs() %
                                          _courseColors.length],
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.name,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black87,
                                        height: 1.15,
                                      ),
                                    ),
                                    if (c.location.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        '@${c.location}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          color: Colors.black54,
                                          height: 1.1,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGradesTab(AppStore store) {
    final sum = store.gradeSummary;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              FilterChip(
                label: const Text('全部学期'),
                selected: _gradesAllTerms,
                onSelected: (v) => setState(() => _gradesAllTerms = v),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _refreshGrades,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('查询成绩'),
              ),
            ],
          ),
        ),
        if (sum.count > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _metric('加权 GPA', sum.avgGpa),
                    _metric('总学分', '${sum.totalCredit}'),
                    _metric('课程数', '${sum.count}'),
                    _metric('未通过', '${sum.failedCount}',
                        danger: sum.failedCount > 0),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: store.grades.isEmpty
              ? const Center(child: Text('点击右上角「查询成绩」拉取教务成绩与 GPA'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: store.grades.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final g = store.grades[i];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        title: Text(
                          g.courseName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${g.term} · ${g.credit}学分 · 绩点 ${g.gpa.isEmpty ? "—" : g.gpa}',
                        ),
                        trailing: Text(
                          g.score,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: g.isFailed ? Colors.red : Colors.teal,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _metric(String label, String val, {bool danger = false}) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: danger ? Colors.red : null,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)),
      ],
    );
  }

  Widget _buildExamsTab(AppStore store) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              const Text('本学期考试与倒计时',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _refreshExams,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('刷新考试'),
              ),
            ],
          ),
        ),
        Expanded(
          child: store.exams.isEmpty
              ? const Center(child: Text('暂无考试安排，点击「刷新考试」获取'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: store.exams.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final ex = store.exams[i];
                    String badge = '';
                    Color badgeColor = Colors.blueGrey;
                    if (ex.daysLeft != null) {
                      if (ex.daysLeft! < 0) {
                        badge = '已结束';
                        badgeColor = Colors.grey;
                      } else if (ex.daysLeft == 0) {
                        badge = '今天开考';
                        badgeColor = Colors.red;
                      } else {
                        badge = '剩 ${ex.daysLeft} 天';
                        badgeColor = ex.daysLeft! <= 7 ? Colors.deepOrange : Colors.blue;
                      }
                    }
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        title: Text(ex.courseName,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '时间：${ex.time}\n考场：${ex.campus} ${ex.room}（座位 ${ex.seat.isEmpty ? "—" : ex.seat}）',
                        ),
                        isThreeLine: true,
                        trailing: badge.isEmpty
                            ? null
                            : Chip(
                                label: Text(badge,
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 11)),
                                backgroundColor: badgeColor,
                                visualDensity: VisualDensity.compact,
                              ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFreeRoomsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _roomWeek,
                          decoration: const InputDecoration(
                            labelText: '周次',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var w = 1; w <= 20; w++)
                              DropdownMenuItem(value: w, child: Text('第$w周'))
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _roomWeek = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _roomWeekday,
                          decoration: const InputDecoration(
                            labelText: '星期',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var d = 1; d <= 7; d++)
                              DropdownMenuItem(
                                  value: d, child: Text('周${_weekdayChar(d)}'))
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _roomWeekday = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _roomStartSec,
                          decoration: const InputDecoration(
                            labelText: '开始节',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var s = 1; s <= 12; s++)
                              DropdownMenuItem(value: s, child: Text('第$s节'))
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _roomStartSec = v;
                                if (_roomEndSec < v) _roomEndSec = v;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _roomEndSec,
                          decoration: const InputDecoration(
                            labelText: '结束节',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (var s = _roomStartSec; s <= 12; s++)
                              DropdownMenuItem(value: s, child: Text('第$s节'))
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _roomEndSec = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_roomOpts != null && _roomOpts!.buildings.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _roomOpts!.buildings
                              .any((b) => b.value == _selectedBuilding)
                          ? _selectedBuilding
                          : _roomOpts!.buildings.first.value,
                      decoration: const InputDecoration(
                        labelText: '教学楼',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: _roomOpts!.buildings
                          .map((b) => DropdownMenuItem(
                              value: b.value, child: Text(b.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedBuilding = v);
                      },
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _loading ? null : _loadRoomOptionsAndQuery,
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('查询空闲教室'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: !_roomQueried
              ? const Center(child: Text('选择时间段后查询当前空闲自习教室'))
              : _freeRooms.isEmpty
                  ? const Center(child: Text('该时段暂无空闲教室'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: _freeRooms.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final r = _freeRooms[i];
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            dense: true,
                            title: Text(r.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                                '${r.campus} ${r.building} · ${r.type.isEmpty ? "教室" : r.type}'),
                            trailing: r.seats.isEmpty
                                ? null
                                : Text('${r.seats}座',
                                    style: const TextStyle(
                                        color: Colors.black54)),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildProfileNewsTab(AppStore store) {
    final p = store.studentProfile;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            const Text('个人学籍与教务公告',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: _loading ? null : _refreshProfileAndNews,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('刷新'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: p.isEmpty
                ? const Text('点击右上角「刷新」加载学籍信息')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p.name}  ${p.studentId}',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text('学院：${p.college.isEmpty ? "—" : p.college}'),
                      Text('专业：${p.major.isEmpty ? "—" : p.major}'),
                      Text('班级：${p.className.isEmpty ? "—" : p.className}  年级：${p.grade.isEmpty ? "—" : p.grade}'),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('教务处公告', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        if (store.academicNews.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('暂无公告数据'),
            ),
          )
        else
          for (final n in store.academicNews)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text(n.title),
                subtitle: Text(n.date),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AppStore>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('正方教务'),
        actions: [
          TextButton.icon(
            onPressed: _openLoginDialog,
            icon: Icon(
              store.zhengfang.loggedIn
                  ? Icons.verified_user
                  : Icons.login,
              size: 18,
            ),
            label: Text(store.zhengfang.loggedIn ? '切换账号' : '登录教务'),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: '周课表'),
            Tab(text: '成绩/GPA'),
            Tab(text: '考试'),
            Tab(text: '空教室'),
            Tab(text: '学籍公告'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildScheduleTab(store),
                _buildGradesTab(store),
                _buildExamsTab(store),
                _buildFreeRoomsTab(),
                _buildProfileNewsTab(store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
