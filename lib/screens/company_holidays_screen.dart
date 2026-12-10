import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';

class CompanyHolidaysScreen extends StatefulWidget {
  final UserModel user;

  const CompanyHolidaysScreen({super.key, required this.user});

  @override
  State<CompanyHolidaysScreen> createState() => _CompanyHolidaysScreenState();
}

class _CompanyHolidaysScreenState extends State<CompanyHolidaysScreen> {
  bool _isLoading = true;
  List<dynamic> _upcomingHolidays = [];
  List<dynamic> _allHolidays = [];
  String _selectedTab = 'Upcoming'; // 'Upcoming' or 'All'

  @override
  void initState() {
    super.initState();
    _loadHolidays();
  }

  Future<void> _loadHolidays() async {
    setState(() => _isLoading = true);
    try {
      final dashRes = await ApiService.getRequestDashboard();
      final List<dynamic> raw = (dashRes['holidays'] ?? []) as List<dynamic>;

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final upcoming = <dynamic>[];
      final all = <dynamic>[];

      for (var h in raw) {
        all.add(h);
        final dt = _parseHolidayDate(h);
        if (dt != null) {
          final hDate = DateTime(dt.year, dt.month, dt.day);
          if (!hDate.isBefore(today)) {
            upcoming.add(h);
          }
        } else {
          upcoming.add(h);
        }
      }

      upcoming.sort((a, b) {
        final da = _parseHolidayDate(a) ?? DateTime(2099);
        final db = _parseHolidayDate(b) ?? DateTime(2099);
        return da.compareTo(db);
      });

      all.sort((a, b) {
        final da = _parseHolidayDate(a) ?? DateTime(2099);
        final db = _parseHolidayDate(b) ?? DateTime(2099);
        return da.compareTo(db);
      });

      if (mounted) {
        setState(() {
          _upcomingHolidays = upcoming;
          _allHolidays = all;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading holidays: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  DateTime? _parseHolidayDate(dynamic h) {
    if (h == null) return null;
    final raw = h['raw_date'] ?? h['start_date'];
    if (raw != null) {
      try {
        return DateTime.parse(raw.toString());
      } catch (_) {}
    }
    final dateStr = h['date']?.toString().trim();
    if (dateStr == null || dateStr.isEmpty) return null;
    try {
      return DateTime.parse(dateStr);
    } catch (_) {}

    final parts = dateStr.split(RegExp(r'[\s\-/,]+'));
    if (parts.length >= 3) {
      const months = {
        'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
        'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12
      };
      final p0 = int.tryParse(parts[0]);
      final p1Low = parts[1].toLowerCase().substring(0, parts[1].length.clamp(0, 3));
      final p2 = int.tryParse(parts[2]);

      if (p0 != null && months.containsKey(p1Low) && p2 != null) {
        return DateTime(p2, months[p1Low]!, p0);
      }
      final p0Low = parts[0].toLowerCase().substring(0, parts[0].length.clamp(0, 3));
      final p1 = int.tryParse(parts[1]);
      if (months.containsKey(p0Low) && p1 != null && p2 != null) {
        return DateTime(p2, months[p0Low]!, p1);
      }
      if (p0 != null && p1 != null && p2 != null) {
        if (parts[0].length == 4) {
          return DateTime(p0, p1, p2);
        } else {
          return DateTime(p2, p1, p0);
        }
      }
    }
    return null;
  }

  int? _daysRemaining(dynamic h) {
    final dt = _parseHolidayDate(h);
    if (dt == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    return target.difference(today).inDays;
  }

  @override
  Widget build(BuildContext context) {
    final activeList = _selectedTab == 'Upcoming' ? _upcomingHolidays : _allHolidays;

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Company Holidays',
          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: _loadHolidays,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF38BDF8)))
          : RefreshIndicator(
              onRefresh: _loadHolidays,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Banner with Festive Icon
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1E3A8A), Color(0xFF0284C7)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.holiday_village, color: Colors.white, size: 28),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Annual Holidays Calendar',
                                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_upcomingHolidays.length} upcoming holidays scheduled for ${widget.user.companyName ?? "Tulsi Fabrics"}',
                                  style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Filter Tab Pills (Upcoming / All)
                    Row(
                      children: [
                        _buildTabPill('Upcoming', 'Upcoming (${_upcomingHolidays.length})'),
                        const SizedBox(width: 8),
                        _buildTabPill('All', 'All Holidays (${_allHolidays.length})'),
                      ],
                    ),
                    const SizedBox(height: 16),

                    if (activeList.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(32),
                        alignment: Alignment.center,
                        child: Column(
                          children: [
                            Icon(Icons.beach_access, size: 54, color: Colors.white.withOpacity(0.2)),
                            const SizedBox(height: 12),
                            Text(
                              _selectedTab == 'Upcoming'
                                  ? 'No upcoming holidays currently scheduled'
                                  : 'No holidays found',
                              style: const TextStyle(color: Colors.white54, fontSize: 13),
                            ),
                          ],
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: activeList.length,
                        separatorBuilder: (ctx, i) => const SizedBox(height: 10),
                        itemBuilder: (ctx, i) {
                          final h = activeList[i];
                          final name = h['name']?.toString() ?? 'Holiday';
                          final dateStr = h['date']?.toString() ?? '';
                          final dayStr = h['day']?.toString() ?? '';
                          final desc = h['description']?.toString() ?? 'Company Holiday';
                          final days = _daysRemaining(h);

                          String badgeText = '';
                          Color badgeColor = const Color(0xFF38BDF8);
                          if (days != null) {
                            if (days == 0) {
                              badgeText = 'Today!';
                              badgeColor = const Color(0xFF22C55E);
                            } else if (days == 1) {
                              badgeText = 'Tomorrow';
                              badgeColor = const Color(0xFFF59E0B);
                            } else if (days > 1) {
                              badgeText = 'In $days days';
                              badgeColor = const Color(0xFF38BDF8);
                            } else {
                              badgeText = 'Passed';
                              badgeColor = Colors.white38;
                            }
                          }

                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: (days != null && days >= 0 && days <= 7)
                                    ? const Color(0xFF38BDF8).withOpacity(0.4)
                                    : Colors.white10,
                              ),
                            ),
                            child: Row(
                              children: [
                                // Date Box
                                Container(
                                  width: 54,
                                  height: 54,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0F172A),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.event_available, color: Color(0xFF38BDF8), size: 18),
                                      const SizedBox(height: 2),
                                      Text(
                                        dateStr.split(' ').first,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),

                                // Title and Date Details
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Text(
                                            dateStr,
                                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                                          ),
                                          if (dayStr.isNotEmpty) ...[
                                            const Text(' • ', style: TextStyle(color: Colors.white38, fontSize: 12)),
                                            Text(
                                              dayStr,
                                              style: const TextStyle(color: Colors.white54, fontSize: 12),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (desc.isNotEmpty && desc != 'Company Holiday' && desc != name) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          desc,
                                          style: const TextStyle(color: Colors.white38, fontSize: 11),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),

                                // Countdown Badge
                                if (badgeText.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withOpacity(0.18),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: badgeColor.withOpacity(0.5)),
                                    ),
                                    child: Text(
                                      badgeText,
                                      style: TextStyle(
                                        color: badgeColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTabPill(String key, String label) {
    final isSelected = _selectedTab == key;
    return GestureDetector(
      onTap: () => setState(() => _selectedTab = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2563EB) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isSelected ? const Color(0xFF60A5FA) : Colors.white10),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : Colors.white70,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
