import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import 'attendance_calendar_dialog.dart';
import 'day_attendance_history_dialog.dart';
import 'edit_profile_screen.dart';

class EmployeeDetailScreen extends StatefulWidget {
  final Map<String, dynamic> employee;
  final DateTime? initialMonth;
  final bool isSelfView;
  final bool canAddAttendance;
  final bool canEditAttendance;

  const EmployeeDetailScreen({
    super.key,
    required this.employee,
    this.initialMonth,
    this.isSelfView = false,
    this.canAddAttendance = false,
    this.canEditAttendance = false,
  });

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  int _activeTab = 0;
  DateTime _currentMonth = DateTime.now();
  bool _isLoading = true;
  String? _filterStatus; // null means show all, or 'present', 'absent', 'half', etc.

  Map<String, dynamic>? _attendanceData;
  List<dynamic> _monthDays = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialMonth != null) {
      _currentMonth = DateTime(widget.initialMonth!.year, widget.initialMonth!.month, 1);
    }
    _loadAttendanceData();
  }

  Future<void> _loadAttendanceData() async {
    setState(() => _isLoading = true);
    try {
      final empId = widget.employee['id'] ?? widget.employee['user_id'];
      final res = await ApiService.getAttendanceHistory(
        userId: empId != null ? int.tryParse(empId.toString()) : null,
        month: _currentMonth.month,
        year: _currentMonth.year,
      );

      setState(() {
        _attendanceData = res;
        _monthDays = res['days'] ?? [];
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month + offset, 1);
    });
    _loadAttendanceData();
  }

  void _makePhoneCall(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) return;
    final Uri url = Uri.parse('tel:$cleanPhone');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("Phone call error: $e");
    }
  }

  void _sendSms(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) return;
    final Uri url = Uri.parse('sms:$cleanPhone');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("SMS error: $e");
    }
  }

  void _sendEmail(String email) async {
    if (email.isEmpty) return;
    final Uri url = Uri.parse('mailto:$email');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("Email error: $e");
    }
  }

  void _openWhatsApp(String phone) async {
    String cleanPhone = phone.replaceAll(RegExp(r'[^\d]'), '');
    if (cleanPhone.length == 10) {
      cleanPhone = '91$cleanPhone';
    }
    if (cleanPhone.isEmpty) return;
    final Uri url = Uri.parse('https://wa.me/$cleanPhone');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("WhatsApp error: $e");
    }
  }

  void _showMsg(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _openMonthlyReport() async {
    final empId = widget.employee['id'] ?? widget.employee['user_id'] ?? 1;
    final urlStr = '${ApiService.baseUrl}/attendance/monthly-report?user_id=$empId&month=${_currentMonth.month}&year=${_currentMonth.year}';
    final Uri url = Uri.parse(urlStr);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      _showMsg('Opening Monthly Report: $urlStr');
    }
  }

  @override
  Widget build(BuildContext context) {
    final emp = widget.employee;
    final String name = emp['name'] ?? emp['user_name'] ?? _attendanceData?['employee']?['name'] ?? 'Staff Member';
    final String phone = emp['phone'] ?? _attendanceData?['employee']?['phone'] ?? '+916000788828';
    final String email = emp['email'] ?? _attendanceData?['employee']?['email'] ?? 'staff@company.com';
    final String designation = emp['designation'] ?? _attendanceData?['employee']?['designation'] ?? 'Employee';
    final String photoUrl = emp['photo'] ?? _attendanceData?['employee']?['photo'] ?? '';

    final String monthName = _getMonthName(_currentMonth.month);
    final String monthYearStr = '$monthName ${_currentMonth.year}';

    final dynamic payableDays = _attendanceData?['payable_days'] ?? _attendanceData?['payable'] ?? 0;
    final int presentCount = _attendanceData?['present'] ?? 0;
    final int absentCount = _attendanceData?['absent'] ?? 0;
    final int halfCount = _attendanceData?['half'] ?? 0;
    final int leaveCount = _attendanceData?['leave'] ?? 0;
    final int holidayCount = _attendanceData?['holiday'] ?? 0;
    final int weekOffCount = _attendanceData?['week_off'] ?? 0;
    final int wopCount = _attendanceData?['wop'] ?? 0;
    final int hopCount = _attendanceData?['hop'] ?? 0;
    final int lateCount = _attendanceData?['late'] ?? 0;
    final int earlyCount = _attendanceData?['early'] ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9), // Clean light body background matching SS 5
      appBar: AppBar(
        backgroundColor: const Color(0xFF2E5885),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Staff Attendance Profile', style: TextStyle(color: Colors.white, fontSize: 16)),
        actions: [
          if (!widget.isSelfView)
            IconButton(
              icon: const Icon(Icons.edit, color: Colors.white),
              tooltip: 'Edit Profile',
              onPressed: () async {
                final updated = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EditProfileScreen(
                      employee: widget.employee,
                      onUpdated: _loadAttendanceData,
                      isSelf: false,
                      canManageEmployees: true,
                    ),
                  ),
                );
                if (updated == true) _loadAttendanceData();
              },
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Top Profile Card matching SS 5
            Container(
              color: const Color(0xFF2E5885),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Stack(
                        children: [
                          CircleAvatar(
                            radius: 32,
                            backgroundColor: Colors.blueGrey,
                            backgroundImage: photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                            child: photoUrl.isEmpty
                                ? Text(
                                    name.isNotEmpty ? name[0].toUpperCase() : 'E',
                                    style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.bold),
                                  )
                                : null,
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text('Monthly', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.black)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                            const SizedBox(height: 2),
                            Text(phone, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            Text(designation, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Action Buttons Row (Call, Message, Email, WhatsApp) matching SS 2
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildActionButton(Icons.phone, 'Call', () => _makePhoneCall(phone)),
                      _buildActionButton(Icons.chat_bubble_outline, 'Message', () => _sendSms(phone)),
                      _buildActionButton(Icons.email_outlined, 'Email', () => _sendEmail(email)),
                      _buildActionButton(Icons.chat, 'WhatsApp', () => _openWhatsApp(phone)),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Horizontal Navigation Tabs (Attendance tab displayed; others hidden per request)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildTabItem(0, 'Attendance'),
                        if (false) ...[
                          _buildTabItem(1, 'Salary'),
                          _buildTabItem(2, 'Incentive'),
                          _buildTabItem(3, 'Expense'),
                          _buildTabItem(4, 'Loan / Advance'),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Main Body Content
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          // Month Switcher Header matching SS 5
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2E5885),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Attendance For', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white)),
                                Row(
                                  children: [
                                    InkWell(
                                      onTap: () => _changeMonth(-1),
                                      child: const Icon(Icons.chevron_left, size: 22, color: Colors.white),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () {
                                        final empId = widget.employee['id'] ?? widget.employee['user_id'] ?? 1;
                                        AttendanceCalendarDialog.show(
                                          context,
                                          userId: empId,
                                          userName: name,
                                          month: _currentMonth.month,
                                          year: _currentMonth.year,
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.calendar_today, size: 13, color: Color(0xFF0F172A)),
                                            const SizedBox(width: 5),
                                            Text(monthYearStr, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F172A))),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () => _changeMonth(1),
                                      child: const Icon(Icons.chevron_right, size: 22, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // KPI Summary Badges matching Web Staff Profile & SS 5
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _buildStatCard('Payable Days', '$payableDays days', const Color(0xFF10B981), 'payable'),
                                _buildStatCard('Present', '$presentCount days', const Color(0xFF22C55E), 'present'),
                                _buildStatCard('Absent', '$absentCount times', const Color(0xFFEF4444), 'absent'),
                                _buildStatCard('Half Day', '$halfCount times', const Color(0xFF0EA5E9), 'half'),
                                _buildStatCard('Holiday', '$holidayCount times', const Color(0xFF0D9488), 'holiday'),
                                _buildStatCard('Week Off', '$weekOffCount times', const Color(0xFF38BDF8), 'week_off'),
                                _buildStatCard('WO-P', '$wopCount times', const Color(0xFF2563EB), 'wop'),
                                _buildStatCard('H-P', '$hopCount times', const Color(0xFFDB2777), 'hop'),
                                _buildStatCard('Late', '$lateCount times', const Color(0xFFD97706), 'late'),
                                _buildStatCard('Early', '$earlyCount times', const Color(0xFF06B6D4), 'early'),
                                _buildStatCard('Casual Leave', '$leaveCount times', const Color(0xFFF59E0B), 'leave'),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Calendar Grid View matching SS 5 clean white theme
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                              boxShadow: [
                                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                              ],
                            ),
                            child: Column(
                              children: [
                                // Days Header (Sun Mon Tue Wed Thu Fri Sat)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  children: ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
                                      .map((d) => SizedBox(
                                            width: 36,
                                            child: Text(d, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF1E293B))),
                                          ))
                                      .toList(),
                                ),
                                const SizedBox(height: 10),

                                // Dynamic Calendar Matrix for selected Month
                                _buildCalendarGrid(name),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Download Report Buttons hidden per user request
                          if (false) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F172A),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: const Icon(Icons.download, color: Colors.white, size: 18),
                                    label: const Text('Monthly Report', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                                    onPressed: _openMonthlyReport,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F172A),
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: const Icon(Icons.download, color: Colors.white, size: 18),
                                    label: const Text('Odometer Report', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                                    onPressed: () => _showMsg('Odometer log downloaded'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalendarGrid(String employeeName) {
    final firstDayOfMonth = DateTime(_currentMonth.year, _currentMonth.month, 1);
    final daysInMonth = DateTime(_currentMonth.year, _currentMonth.month + 1, 0).day;
    final startWeekday = firstDayOfMonth.weekday % 7; // Sunday = 0

    final totalGridCells = ((daysInMonth + startWeekday) / 7).ceil() * 7;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: totalGridCells,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemBuilder: (ctx, idx) {
        final dayNum = idx - startWeekday + 1;
        if (dayNum < 1 || dayNum > daysInMonth) {
          return const SizedBox.shrink();
        }

        final dateStr = '${_currentMonth.year}-${_currentMonth.month.toString().padLeft(2, '0')}-${dayNum.toString().padLeft(2, '0')}';
        
        final dayData = _monthDays.firstWhere(
          (d) => d['date'] == dateStr,
          orElse: () => {'date': dateStr, 'status': 'not_marked', 'has_in_no_out': false, 'ins_list': [], 'outs_list': []},
        );

        final String status = dayData['status'] ?? 'not_marked';
        final bool hasInNoOut = dayData['has_in_no_out'] == true;

        // Combine all punches for history popup and sort latest on top
        final List<dynamic> allPunches = [];
        if (dayData['ins_list'] != null) allPunches.addAll(dayData['ins_list']);
        if (dayData['outs_list'] != null) allPunches.addAll(dayData['outs_list']);
        allPunches.sort((a, b) {
          DateTime? dtA = a['at'] != null ? DateTime.tryParse(a['at'].toString()) : null;
          DateTime? dtB = b['at'] != null ? DateTime.tryParse(b['at'].toString()) : null;
          if (dtA != null && dtB != null) return dtB.compareTo(dtA);
          return 0;
        });

        // Check active filter
        if (_filterStatus != null) {
          if (_filterStatus == 'payable' && !['present', 'late', 'wop', 'hop', 'holiday', 'week_off'].contains(status)) return const SizedBox.shrink();
          if (_filterStatus == 'present' && !['present', 'late', 'wop', 'hop'].contains(status)) return const SizedBox.shrink();
          if (_filterStatus == 'absent' && status != 'absent') return const SizedBox.shrink();
          if (_filterStatus == 'half' && !hasInNoOut && status != 'half_day') return const SizedBox.shrink();
          if (_filterStatus == 'holiday' && status != 'holiday' && status != 'hop') return const SizedBox.shrink();
          if (_filterStatus == 'week_off' && status != 'week_off' && status != 'wop') return const SizedBox.shrink();
          if (_filterStatus == 'wop' && status != 'wop') return const SizedBox.shrink();
          if (_filterStatus == 'hop' && status != 'hop') return const SizedBox.shrink();
          if (_filterStatus == 'late' && status != 'late') return const SizedBox.shrink();
          if (_filterStatus == 'leave' && status != 'leave') return const SizedBox.shrink();
        }

        // Color coding & Gradient for 50% Green 50% Red tile (Screenshot 2)
        BoxDecoration boxDeco;
        Color textCol = Colors.white;

        if (hasInNoOut) {
          // 50% Green (Punch IN) & 50% Pink (Open Punch IN / No OUT) split matching Screenshot 1!
          boxDeco = BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF15803D), Color(0xFFF43F5E)],
              stops: [0.5, 0.5],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.white, width: 1.5),
          );
          textCol = Colors.white;
        } else if (['present', 'late', 'wop'].contains(status)) {
          boxDeco = BoxDecoration(
            color: const Color(0xFF14532D),
            borderRadius: BorderRadius.circular(6),
          );
          textCol = const Color(0xFF4ADE80);
        } else if (status == 'absent') {
          boxDeco = BoxDecoration(
            color: const Color(0xFF7F1D1D),
            borderRadius: BorderRadius.circular(6),
          );
          textCol = const Color(0xFFFCA5A5);
        } else if (['holiday', 'week_off'].contains(status)) {
          boxDeco = BoxDecoration(
            color: const Color(0xFF0369A1),
            borderRadius: BorderRadius.circular(6),
          );
          textCol = const Color(0xFFE0F2FE);
        } else {
          boxDeco = BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          );
          textCol = const Color(0xFF334155);
        }

        final formattedDateStr = '$dayNum ${_getMonthName(_currentMonth.month)} ${_currentMonth.year}';

        return GestureDetector(
          onTap: () {
            // Tapping calendar date opens Day Attendance History modal matching SS 4!
            DayAttendanceHistoryDialog.show(
              context,
              employeeName: employeeName,
              userId: widget.employee['id'] is int ? widget.employee['id'] : int.tryParse(widget.employee['id']?.toString() ?? ''),
              formattedDate: formattedDateStr,
              dateStr: dateStr,
              shiftName: widget.employee['shift_name']?.toString(),
              punches: allPunches,
              canAdd: widget.canAddAttendance,
              canEdit: widget.canEditAttendance,
              onRefreshNeeded: () => _loadAttendanceData(),
            );
          },
          child: Container(
            decoration: boxDeco,
            child: Center(
              child: Text(
                '$dayNum',
                style: TextStyle(fontWeight: FontWeight.bold, color: textCol, fontSize: 13),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildTabItem(int index, String label) {
    final isActive = _activeTab == index;
    return GestureDetector(
      onTap: () => setState(() => _activeTab = index),
      child: Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive ? const Color(0xFF2E5885) : Colors.white70,
            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String count, Color accentCol, String filterKey) {
    final isSelected = _filterStatus == filterKey;
    final Color cardBg = Color.alphaBlend(
      accentCol.withOpacity(isSelected ? 0.22 : 0.13),
      Colors.white,
    );
    return GestureDetector(
      onTap: () {
        setState(() {
          _filterStatus = isSelected ? null : filterKey;
        });
      },
      child: Container(
        width: 110,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(6),
          border: Border(
            left: BorderSide(color: accentCol, width: 4),
            top: BorderSide(color: isSelected ? accentCol : accentCol.withOpacity(0.18)),
            right: BorderSide(color: isSelected ? accentCol : accentCol.withOpacity(0.18)),
            bottom: BorderSide(color: isSelected ? accentCol : accentCol.withOpacity(0.18)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 3),
            Text(
              count,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A), fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  String _getMonthName(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[month - 1];
  }
}
