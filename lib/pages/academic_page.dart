import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/campus_models.dart';
import '../services/xcu_news_service.dart';
import '../services/zhengfang_service.dart';
import '../state/app_store.dart';
import '../widgets/custom_schedule_sheets.dart';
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

  // 学院资讯状态（许昌学院官网 + 所在二级学院官网）
  XcuNewsChannel _newsChannel = XcuNewsChannel.college;
  String _newsKeyword = '';
  bool _newsAutoLoaded = false;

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
    _tabCtrl = TabController(length: 6, vsync: this);
    _tabCtrl.addListener(() {
      if (_tabCtrl.index == 4 && !_newsAutoLoaded && !_tabCtrl.indexIsChanging) {
        _newsAutoLoaded = true;
        _refreshPortalNews(silent: true);
      }
    });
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

  void _showCourseDetail(CourseItem c, AppStore store) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: c.isCustom
                        ? Theme.of(ctx).colorScheme.primaryContainer
                        : Colors.grey.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    c.isCustom ? '自定义' : '教务导入',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.isCustom
                          ? Theme.of(ctx).colorScheme.onPrimaryContainer
                          : Colors.black54,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _infoRow(Icons.person_outline, '教师', c.teacher),
            _infoRow(Icons.place_outlined, '地点', c.location),
            _infoRow(
              Icons.schedule_outlined,
              '时间',
              '周${_weekdayChar(c.weekday)} 第${c.startSection}-${c.endSection}节',
            ),
            _infoRow(
              Icons.date_range_outlined,
              '周次',
              c.weeksRaw.isNotEmpty
                  ? c.weeksRaw
                  : CourseItem.formatWeeksLabel(c.weeks),
            ),
            if (c.note.isNotEmpty)
              _infoRow(Icons.notes_outlined, '备注', c.note),
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: const Text('删除课程？'),
                        content: Text('确定从当前课表中移除「${c.name}」吗？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dCtx).pop(false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(dCtx).pop(true),
                            child: const Text('删除'),
                          ),
                        ],
                      ),
                    );
                    if (yes == true) {
                      await store.deleteCourse(c.id);
                      _toast('已删除「${c.name}」');
                    }
                  },
                  icon: const Icon(Icons.delete_outline,
                      size: 16, color: Colors.red),
                  label:
                      const Text('删除', style: TextStyle(color: Colors.red)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      showCourseEditorSheet(
                        context: context,
                        store: store,
                        currentViewWeek: _viewWeek,
                        existing: c,
                      );
                    },
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('编辑课程'),
                  ),
                ),
              ],
            ),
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
    final active = store.activeSchedule;
    final maxW = active.totalWeeks;
    final clampedWeek = _viewWeek.clamp(1, maxW);
    final daysLimit = active.showWeekend ? 7 : 5;
    final weekCourses = store.courses
        .where((c) => c.weekday <= daysLimit && c.isInWeek(clampedWeek))
        .toList();
    final ghostCourses = active.showNonCurrentWeek
        ? store.courses
            .where((c) => c.weekday <= daysLimit && !c.isInWeek(clampedWeek))
            .toList()
        : const <CourseItem>[];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
          child: Row(
            children: [
              // 多课表切换与自定义管理入口
              InkWell(
                onTap: () => showScheduleManagerSheet(
                  context: context,
                  store: store,
                ),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 118),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withOpacity(0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          active.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: clampedWeek > 1
                    ? () => setState(() => _viewWeek = clampedWeek - 1)
                    : null,
                icon: const Icon(Icons.chevron_left, size: 20),
                visualDensity: VisualDensity.compact,
              ),
              InkWell(
                onTap: () => setState(() => _viewWeek = store.currentWeek),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    '第 $clampedWeek 周',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: clampedWeek < maxW
                    ? () => setState(() => _viewWeek = clampedWeek + 1)
                    : null,
                icon: const Icon(Icons.chevron_right, size: 20),
                visualDensity: VisualDensity.compact,
              ),
              const Spacer(),
              IconButton.filledTonal(
                tooltip: '添加自定义课程',
                visualDensity: VisualDensity.compact,
                onPressed: () => showCourseEditorSheet(
                  context: context,
                  store: store,
                  currentViewWeek: clampedWeek,
                ),
                icon: const Icon(Icons.add, size: 19),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: '从正方教务同步（保留自定义课）',
                visualDensity: VisualDensity.compact,
                onPressed: _loading ? null : _refreshSchedule,
                icon: const Icon(Icons.sync, size: 18),
              ),
            ],
          ),
        ),
        if (store.courses.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.touch_app_outlined,
                        size: 20, color: Colors.black54),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '点击下方任意格子直接排课，也可一键导入教务课表',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ),
                    TextButton(
                      onPressed: _openLoginDialog,
                      child: const Text('教务导入'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 16),
            child: _buildTimetableGrid(
              store: store,
              active: active,
              courses: weekCourses,
              ghostCourses: ghostCourses,
              viewWeek: clampedWeek,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTimetableGrid({
    required AppStore store,
    required ScheduleTable active,
    required List<CourseItem> courses,
    required List<CourseItem> ghostCourses,
    required int viewWeek,
  }) {
    const rowHeight = 52.0;
    final totalSections = active.maxSections;
    final daysCount = active.showWeekend ? 7 : 5;
    const leftColWidth = 28.0;
    final todayWd = DateTime.now().weekday;

    Widget buildBlock(CourseItem c, double colWidth, {bool isGhost = false}) {
      if (c.startSection > totalSections) return const SizedBox.shrink();
      final endSec = c.endSection.clamp(c.startSection, totalSections);
      final bgColor = isGhost
          ? Colors.grey.withOpacity(0.12)
          : (c.colorValue != null
              ? Color(c.colorValue!)
              : _courseColors[c.name.hashCode.abs() % _courseColors.length]);

      return Positioned(
        left: (c.weekday - 1) * colWidth + 1.5,
        top: (c.startSection - 1) * rowHeight + 1.5,
        width: colWidth - 3,
        height: (endSec - c.startSection + 1) * rowHeight - 3,
        child: InkWell(
          onTap: () => _showCourseDetail(c, store),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(6),
              border: c.isCustom && !isGhost
                  ? Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withOpacity(0.35),
                      width: 1,
                    )
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isGhost ? '[非本周] ${c.name}' : c.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: isGhost ? Colors.black38 : Colors.black87,
                    height: 1.15,
                  ),
                ),
                if (c.location.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '@${c.location}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      color: isGhost ? Colors.black26 : Colors.black54,
                      height: 1.1,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: leftColWidth),
            for (var wd = 1; wd <= daysCount; wd++)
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
                    final colWidth = constraints.maxWidth / daysCount;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) {
                        final dx = details.localPosition.dx;
                        final dy = details.localPosition.dy;
                        final tappedWd =
                            ((dx ~/ colWidth) + 1).clamp(1, daysCount);
                        final tappedSec =
                            ((dy ~/ rowHeight) + 1).clamp(1, totalSections);
                        showCourseEditorSheet(
                          context: context,
                          store: store,
                          currentViewWeek: viewWeek,
                          initialWeekday: tappedWd,
                          initialSection: tappedSec,
                        );
                      },
                      child: Stack(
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
                          for (final g in ghostCourses)
                            buildBlock(g, colWidth, isGhost: true),
                          for (final c in courses) buildBlock(c, colWidth),
                        ],
                      ),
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

  Future<void> _refreshPortalNews({bool silent = false}) async {
    final store = context.read<AppStore>();
    setState(() => _loading = true);
    try {
      if (_newsChannel == XcuNewsChannel.college) {
        final col = XcuNewsService.findById(store.selectedCollegeId);
        final items = await store.xcuNews.fetchCollegeNews(col);
        await store.saveCollegeArticles(items);
        if (!silent) _toast('已更新 ${col.name} ${items.length} 条资讯');
      } else {
        final items = await store.xcuNews.fetchSchoolChannel(_newsChannel);
        await store.saveSchoolArticles(items);
        if (!silent) _toast('已更新许昌学院官网 ${items.length} 条资讯');
      }
    } catch (e) {
      if (!silent) {
        _toast(e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickCollegeDialog(AppStore store) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (ctx, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Text(
                    '选择所在学院（许昌学院）',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  if (store.studentProfile.college.isNotEmpty)
                    Text(
                      '学籍：${store.studentProfile.college}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: XcuNewsService.colleges.length,
                itemBuilder: (_, i) {
                  final c = XcuNewsService.colleges[i];
                  final selected = c.id == store.selectedCollegeId;
                  return ListTile(
                    dense: true,
                    title: Text(
                      c.name,
                      style: TextStyle(
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                    subtitle: Text(c.url, style: const TextStyle(fontSize: 11)),
                    trailing: selected
                        ? Icon(Icons.check_circle,
                            color: Theme.of(ctx).colorScheme.primary)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(c.id),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && picked != store.selectedCollegeId) {
      await store.setSelectedCollege(picked);
      setState(() => _newsChannel = XcuNewsChannel.college);
      await _refreshPortalNews();
    }
  }

  Widget _buildCollegeNewsTab(AppStore store) {
    final currentCollege = XcuNewsService.findById(store.selectedCollegeId);
    final rawList = _newsChannel == XcuNewsChannel.college
        ? store.collegeArticles
        : store.schoolArticles;
    final kw = _newsKeyword.trim().toLowerCase();
    final list = kw.isEmpty
        ? rawList
        : rawList
            .where((a) =>
                a.title.toLowerCase().contains(kw) ||
                a.source.toLowerCase().contains(kw))
            .toList();

    String currentPortalUrl() {
      switch (_newsChannel) {
        case XcuNewsChannel.college:
          return currentCollege.url;
        case XcuNewsChannel.schoolNotice:
          return XcuNewsService.schoolNoticeUrl;
        case XcuNewsChannel.schoolNews:
          return XcuNewsService.schoolNewsUrl;
        case XcuNewsChannel.schoolAcademic:
          return XcuNewsService.schoolAcademicUrl;
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 所在学院绑定提示条
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.account_balance_outlined, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentCollege.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              store.studentProfile.college.isNotEmpty
                                  ? '已关联正方学籍院系 · 直连学院官网'
                                  : '可手动切换所在学院，或登录教务自动识别',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _pickCollegeDialog(store),
                        child: const Text('切换学院'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 栏目切换胶囊
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('本院通知'),
                      selected: _newsChannel == XcuNewsChannel.college,
                      onSelected: (_) {
                        setState(() => _newsChannel = XcuNewsChannel.college);
                        _refreshPortalNews(silent: true);
                      },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('学校通知通告'),
                      selected: _newsChannel == XcuNewsChannel.schoolNotice,
                      onSelected: (_) {
                        setState(
                            () => _newsChannel = XcuNewsChannel.schoolNotice);
                        _refreshPortalNews(silent: true);
                      },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('校园要闻'),
                      selected: _newsChannel == XcuNewsChannel.schoolNews,
                      onSelected: (_) {
                        setState(
                            () => _newsChannel = XcuNewsChannel.schoolNews);
                        _refreshPortalNews(silent: true);
                      },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('学术预告'),
                      selected: _newsChannel == XcuNewsChannel.schoolAcademic,
                      onSelected: (_) {
                        setState(
                            () => _newsChannel = XcuNewsChannel.schoolAcademic);
                        _refreshPortalNews(silent: true);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索校网/院网通知标题',
                        prefixIcon: Icon(Icons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _newsKeyword = v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: '刷新资讯',
                    onPressed: _loading ? null : () => _refreshPortalNews(),
                    icon: const Icon(Icons.refresh, size: 18),
                  ),
                  IconButton.outlined(
                    tooltip: '应用内打开官网',
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WebViewPortalPage(
                            title: _newsChannel == XcuNewsChannel.college
                                ? currentCollege.name
                                : '许昌学院官网',
                            initialUrl: currentPortalUrl(),
                            mobileUa: false,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.open_in_browser, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('点击右上角刷新按钮加载官网最新通知'),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _loading ? null : () => _refreshPortalNews(),
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('立即获取资讯'),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final a = list[i];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        title: Text(
                          a.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer
                                      .withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  a.category.isNotEmpty ? a.category : a.source,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                a.date.isEmpty ? a.source : a.date,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => WebViewPortalPage(
                                title: a.source,
                                initialUrl: a.url,
                                mobileUa: false,
                              ),
                            ),
                          );
                        },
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
            Tab(text: '学院资讯'),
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
                _buildCollegeNewsTab(store),
                _buildProfileNewsTab(store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
