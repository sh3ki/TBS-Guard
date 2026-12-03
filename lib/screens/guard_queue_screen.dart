import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import 'scan_arrival_qr_screen.dart';
import 'scan_truck_plate_screen.dart';

class GuardQueueScreen extends StatefulWidget {
  const GuardQueueScreen({super.key});

  @override
  State<GuardQueueScreen> createState() => _GuardQueueScreenState();
}

class _ServingColors {
  final Color card;
  final Color border;
  final Color accentBackground;
  final Color accentText;

  const _ServingColors({
    required this.card,
    required this.border,
    required this.accentBackground,
    required this.accentText,
  });
}

class _GuardQueueScreenState extends State<GuardQueueScreen>
    with TickerProviderStateMixin {
  late final TabController _tabs;
  late final AnimationController _callingPulseController;
  late final AnimationController _floatingPulseController;
  Timer? _timer;
  Timer? _clockTimer;
  bool _loading = true;
  Map<String, List<Map<String, dynamic>>> _queue = {
    'waiting_in': [],
    'waiting_out': [],
    'serving': []
  };
  int _servingCapacity = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _callingPulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat(reverse: true);
    _floatingPulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
    _loadQueue();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _loadQueue());
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clockTimer?.cancel();
    _callingPulseController.dispose();
    _floatingPulseController.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadQueue() async {
    try {
      final response = await ApiService.get('/guard/queue/display');
      if (!mounted || !response.isSuccessCode || response.data['data'] is! Map)
        return;
      final data = Map<String, dynamic>.from(response.data['data'] as Map);
      setState(() {
        _queue = {
          'waiting_in': _entries(data['waiting_in']),
          'waiting_out': _entries(data['waiting_out']),
          'serving': _entries(data['serving']),
        };
        _servingCapacity = int.tryParse('${data['serving_capacity'] ?? 0}') ?? 0;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openScanScreen() async {
    try {
      final response = await ApiService.get('/guard/queue-capacity');
      if (!mounted) return;
      if (response.isSuccessCode && response.data['at_capacity'] == true) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: Colors.orange.shade700,
            icon: const Icon(Icons.block, color: Colors.white, size: 52),
            title: const Text('Serving Capacity Full',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700)),
            content: const Text(
                'Serving capacity is full. Please wait until a truck is completed.',
                style: TextStyle(color: Colors.white)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('CLOSE',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold))),
            ],
          ),
        );
        return;
      }
    } catch (_) {
      // Keep the scan action usable if the capacity check is unavailable.
    }
    if (!mounted) return;
    final served = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ScanTruckPlateScreen()),
    );
    if (served == true && mounted) await _loadQueue();
  }

  Future<void> _openQrScanScreen() async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ScanArrivalQrScreen()),
    );
    if (updated == true && mounted) {
      await _loadQueue();
      if (mounted) {
        final served = await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const ScanTruckPlateScreen()),
        );
        if (served == true && mounted) await _loadQueue();
      }
    }
  }

  List<Map<String, dynamic>> _entries(dynamic value) => value is List
      ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
      : <Map<String, dynamic>>[];

  String _sizeType(Map<String, dynamic> entry) {
    final size = '${entry['size_type_size'] ?? ''}'.trim();
    final type = '${entry['size_type_type'] ?? ''}'.trim();
    if (size.isEmpty || size == '0' || type.isEmpty || type == '0') return '-';
    return '$size$type';
  }

  int _servingElapsedSeconds(String? servingAt) {
    if (servingAt == null || servingAt.trim().isEmpty) return 0;
    final value = servingAt.trim().replaceFirst(' ', 'T');
    DateTime? started;
    try {
      if (RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(value)) {
        started = DateTime.parse(value).toUtc();
      } else {
        final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?').firstMatch(value);
        if (match != null) {
          final manilaWallTime = DateTime.utc(
            int.parse(match.group(1)!),
            int.parse(match.group(2)!),
            int.parse(match.group(3)!),
            int.parse(match.group(4)!),
            int.parse(match.group(5)!),
            int.parse(match.group(6) ?? '0'),
          );
          started = manilaWallTime.subtract(const Duration(hours: 8));
        }
      }
    } catch (_) {
      return 0;
    }
    if (started == null) return 0;
    return DateTime.now().toUtc().difference(started).inSeconds.clamp(0, 1 << 31).toInt();
  }

  String _servingRuntime(Map<String, dynamic> entry) {
    final elapsed = _servingElapsedSeconds(entry['serving_at']?.toString());
    final hours = elapsed ~/ 3600;
    final minutes = (elapsed % 3600) ~/ 60;
    final seconds = elapsed % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  _ServingColors _servingColors(Map<String, dynamic> entry) {
    final minutes = _servingElapsedSeconds(entry['serving_at']?.toString()) / 60;
    if (minutes >= 60) {
      return const _ServingColors(
        card: Color(0xFFF1D5DE),
        border: Color(0xFF9F3853),
        accentBackground: Color(0xFFDFA1B2),
        accentText: Color(0xFF8F2945),
      );
    }
    if (minutes >= 45) {
      return const _ServingColors(
        card: Color(0xFFFEE2E2),
        border: Color(0xFFEF4444),
        accentBackground: Color(0xFFFECACA),
        accentText: Color(0xFFB91C1C),
      );
    }
    if (minutes >= 30) {
      return const _ServingColors(
        card: Color(0xFFFFEDD5),
        border: Color(0xFFF97316),
        accentBackground: Color(0xFFFED7AA),
        accentText: Color(0xFFC2410C),
      );
    }
    if (minutes >= 20) {
      return const _ServingColors(
        card: Color(0xFFFEF9C3),
        border: Color(0xFFEAB308),
        accentBackground: Color(0xFFFEF08A),
        accentText: Color(0xFFA16207),
      );
    }
    return const _ServingColors(
      card: Color(0xFFECFDF5),
      border: Color(0xFFA7F3D0),
      accentBackground: Color(0xFFD1FAE5),
      accentText: Color(0xFF047857),
    );
  }

  int _activeElapsedSeconds(Map<String, dynamic> entry) {
    final status = (entry['status'] ?? '').toString();
    final timestamp = status == 'floating'
        ? entry['floating_at']
        : status == 'standby'
            ? entry['standby_at']
            : entry['calling_at'];
    return _servingElapsedSeconds(timestamp?.toString());
  }

  String _activeRuntime(Map<String, dynamic> entry) {
    final elapsed = _activeElapsedSeconds(entry);
    final hours = elapsed ~/ 3600;
    final minutes = (elapsed % 3600) ~/ 60;
    final seconds = elapsed % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Color _activeRuntimeColor(Map<String, dynamic> entry) {
    final minutes = _activeElapsedSeconds(entry) / 60;
    if (minutes >= 45) return const Color(0xFF8F2945);
    if (minutes >= 30) return const Color(0xFFB91C1C);
    if (minutes >= 20) return const Color(0xFFC2410C);
    if (minutes >= 10) return const Color(0xFFA16207);
    return const Color(0xFF047857);
  }

  bool _isFirstWaitingEntry(Map<String, dynamic> entry) {
    final direction = (entry['direction'] ?? '').toString();
    final queue = direction == 'OUT' ? _queue['waiting_out']! : _queue['waiting_in']!;
    final firstWaiting = queue.cast<Map<String, dynamic>?>().firstWhere(
      (item) => (item?['status'] ?? 'waiting').toString() == 'waiting',
      orElse: () => null,
    );
    return firstWaiting != null && firstWaiting['id'] == entry['id'];
  }

  bool _isFirstCallingEntry(Map<String, dynamic> entry) {
    final direction = (entry['direction'] ?? '').toString();
    final queue = direction == 'OUT' ? _queue['waiting_out']! : _queue['waiting_in']!;
    final firstCalling = queue.cast<Map<String, dynamic>?>().firstWhere(
      (item) => (item?['status'] ?? '').toString() == 'calling',
      orElse: () => null,
    );
    return firstCalling != null && firstCalling['id'] == entry['id'];
  }

  bool get _hasCallingEntry => _queue.values
      .expand((entries) => entries)
      .any((entry) {
        final status = (entry['status'] ?? '').toString();
        return status == 'arrived';
      });

  bool get _hasQrEntry => _queue.values
      .expand((entries) => entries)
      .any((entry) {
        final status = (entry['status'] ?? '').toString();
        return status == 'calling' || status == 'floating';
      });

  Future<void> _showStatusOptions(Map<String, dynamic> entry) async {
    final status = (entry['status'] ?? 'waiting').toString();
    final isFirstWaiting = _isFirstWaitingEntry(entry);
    final nextStatus = status == 'calling' ? 'floating' : status == 'waiting' && isFirstWaiting ? 'calling' : null;
    if (nextStatus == null) return;

    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'CHANGE QUEUE STATUS - ${(entry['plate_no'] ?? '-').toString()}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          ),
          if (status == 'waiting') ListTile(
            leading: const Icon(Icons.campaign, color: Color(0xFF2563EB)),
            title: const Text('CALLING', style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.w800)),
            onTap: () => Navigator.pop(sheetContext, 'calling'),
          ),
          if (status == 'calling') ListTile(
            leading: const Icon(Icons.update, color: Color(0xFFC2410C)),
            title: const Text('FLOATING', style: TextStyle(color: Color(0xFFC2410C), fontWeight: FontWeight.w800)),
            onTap: () => Navigator.pop(sheetContext, 'floating'),
          ),
        ]),
      ),
    );
    if (!mounted || selected == null) return;

    final label = selected.toUpperCase();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Confirm $label?'),
        content: Text('Change plate ${(entry['plate_no'] ?? '-')} to $label?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')),
          ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3E9AF4),
                  foregroundColor: Colors.white),
              child: Text(label)),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    try {
      final user = context.read<AuthProvider>().user;
      final response = await ApiService.post('/guard/queue/status', token: user?.token, body: {
        'id': entry['id'],
        'status': selected,
        'user_id': user?.id ?? 0,
      });
      if (!mounted) return;
      if (!response.isSuccessCode || response.data['success'] != true) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiService.extractMessage(response.data)), backgroundColor: Colors.red.shade700));
        return;
      }
      await _loadQueue();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to update queue status.'), backgroundColor: Colors.red));
    }
  }

  Future<void> _showEntryDetails(Map<String, dynamic> entry) async {
    final user = context.read<AuthProvider>().user;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white)),
    );

    try {
      final response = await ApiService.get('/guard/queue/entry/${entry['id']}', token: user?.token);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (!response.isSuccessCode || response.data['success'] != true) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiService.extractMessage(response.data)), backgroundColor: Colors.red.shade700));
        return;
      }

      final details = Map<String, dynamic>.from(response.data['data'] as Map);
      final status = (entry['status'] ?? 'waiting').toString();
      final isScanEligible = status == 'calling' || status == 'floating' || status == 'arrived';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Row(
            children: [
              Expanded(
                child: Text((entry['plate_no'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              IconButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                icon: const Icon(Icons.close, color: Colors.black),
                tooltip: 'Close',
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow('CLIENT', details['client']),
                _detailRow('SIZE/TYPE', details['size_type']),
                _detailRow('ISO CODE', details['iso_code']),
                _detailRow('HAULER', details['hauler']),
              ],
            ),
          ),
          actions: [
            if (isScanEligible)
              ElevatedButton.icon(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await (status == 'arrived' ? _openScanScreen() : _openQrScanScreen());
                },
                icon: status == 'arrived'
                    ? const Icon(Icons.document_scanner_outlined, color: Colors.white, size: 18)
                    : const Icon(Icons.qr_code_scanner, color: Colors.white, size: 18),
                label: Text(status == 'arrived' ? 'SCAN PLATE' : 'SCAN QR', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: status == 'arrived'
                      ? const Color(0xFF4CAF50)
                      : const Color(0xFF9333EA),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                ),
              ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to load pre-inventory details.'), backgroundColor: Colors.red));
      }
    }
  }

  Widget _detailRow(String label, dynamic value) {
    final text = value == null || value.toString().trim().isEmpty || value.toString() == '0' ? '-' : value.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF68737B))),
        const SizedBox(height: 3),
        Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF3E9AF4),
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('QUEUE',
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Center(
              child: ElevatedButton.icon(
                onPressed: _hasQrEntry ? _openQrScanScreen : null,
                icon: const Icon(Icons.qr_code_scanner, color: Colors.white, size: 18),
                label: const Text('QR', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _hasQrEntry ? const Color(0xFF9333EA) : const Color(0xFF9CA3AF),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(
              child: ElevatedButton.icon(
                onPressed: _hasCallingEntry ? _openScanScreen : null,
                icon: const Icon(Icons.document_scanner_outlined,
                    color: Colors.white, size: 18),
                label: const Text('PLATE',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4CAF50),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7)),
                ),
              ),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: false,
          tabAlignment: TabAlignment.fill,
          labelPadding: EdgeInsets.zero,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorPadding:
              const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          indicator: BoxDecoration(
              color: const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(18)),
          dividerColor: Colors.transparent,
          labelStyle:
              const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          unselectedLabelStyle:
              const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'ALL'),
            Tab(text: 'WAITING IN'),
            Tab(text: 'WAITING OUT'),
            Tab(text: 'SERVING')
          ],
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF3E9AF4)))
          : TabBarView(controller: _tabs, children: [
              _allQueues(),
              _singleQueue('WAITING', _queue['waiting_in']!, false, 'IN'),
              _singleQueue('WAITING', _queue['waiting_out']!, false, 'OUT'),
              _singleQueue('SERVING', _queue['serving']!, true, null),
            ]),
    );
  }

  Widget _allQueues() => ListView(padding: const EdgeInsets.all(12), children: [
        _queuePanel('WAITING', _queue['waiting_in']!, false, 'IN', parentScroll: true),
        const SizedBox(height: 12),
        _queuePanel('WAITING', _queue['waiting_out']!, false, 'OUT', parentScroll: true),
        const SizedBox(height: 12),
        _queuePanel('SERVING', _queue['serving']!, true, null, parentScroll: true),
      ]);

  Widget _singleQueue(String title, List<Map<String, dynamic>> entries,
          bool serving, String? direction) =>
      Padding(
        padding: const EdgeInsets.all(12),
        child: _queuePanel(title, entries, serving, direction),
      );

  Widget _queuePanel(String title, List<Map<String, dynamic>> entries,
      bool serving, String? direction, {bool parentScroll = false}) {
    return Container(
      height: parentScroll ? null : 330,
      constraints: BoxConstraints(
        minHeight: parentScroll ? 330 : 0,
      ),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFD8DDE3)),
          boxShadow: const [
            BoxShadow(
                color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 2))
          ]),
      child: Column(
          mainAxisSize:
              parentScroll ? MainAxisSize.min : MainAxisSize.max,
          children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
              color:
                  serving ? const Color(0xFF31393C) : const Color(0xFF3E9AF4),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(9))),
          child: Row(children: [
            Icon(serving ? Icons.sensors : Icons.format_list_bulleted,
                color: Colors.white, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800)),
                  if (!serving) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.local_shipping, color: Colors.white, size: 19),
                    const SizedBox(width: 5),
                    Text((direction ?? '').toString(),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800)),
                  ],
                ],
              ),
            ),
            Text(
                serving
                    ? '${entries.length.toString().padLeft(2, '0')}/${_servingCapacity.toString().padLeft(2, '0')}'
                    : entries.length.toString().padLeft(2, '0'),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900))
          ]),
        ),
        Flexible(
            fit: parentScroll ? FlexFit.loose : FlexFit.tight,
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            serving ? Icons.local_shipping_outlined : Icons.format_list_bulleted,
                            size: 38,
                            color: serving ? const Color(0xFF68737B) : const Color(0xFF3E9AF4),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            serving ? 'No trucks being served' : 'Queue is empty',
                            style: const TextStyle(
                                color: Color(0xFF68737B),
                                fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: parentScroll,
                    physics: parentScroll
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    padding: const EdgeInsets.all(10),
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final entry = entries[index];
                      final plate = (entry['plate_no'] ?? '-').toString();
                      final servingColors = serving ? _servingColors(entry) : null;
                      final status = (entry['status'] ?? 'waiting').toString();
                      final activeStatus = status == 'calling' || status == 'floating';
                      final isArrived = status == 'arrived';
                      final isStandby = status == 'standby';
                      final isFloating = status == 'floating';
                      final isFirstCalling = status == 'calling' && _isFirstCallingEntry(entry);
                      final isScanEligible = status == 'calling' || isFloating || isArrived;
                      final pulseController = status == 'calling' || isArrived
                          ? _callingPulseController
                          : status == 'floating' || status == 'standby'
                              ? _floatingPulseController
                              : null;
                      final card = GestureDetector(
                          onTap: () => _showEntryDetails(entry),
                          child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                              color: serving
                                  ? servingColors!.card
                                      : isArrived
                                          ? const Color(0xFFFAF5FF)
                                      : isStandby
                                          ? const Color(0xFFFEFCE8)
                                      : isFloating
                                      ? const Color(0xFFFFF7ED)
                                      : isFirstCalling
                                          ? const Color(0xFFEFF6FF)
                                      : activeStatus
                                          ? const Color(0xFFEFF6FF)
                                          : const Color(0xFFF8F9FA),
                              border: Border.all(
                                  color: serving
                                      ? servingColors!.border
                                      : isArrived
                                          ? const Color(0xFFD8B4FE)
                                      : isStandby
                                          ? const Color(0xFFFACC15)
                                      : isFloating
                                          ? const Color(0xFFFDBA74)
                                          : isFirstCalling
                                              ? const Color(0xFFBFDBFE)
                                          : activeStatus
                                              ? const Color(0xFFBFDBFE)
                                              : const Color(0xFFDFE3E8)),
                              borderRadius: BorderRadius.circular(9)),
                          child: Row(children: [
                            Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: serving
                                        ? servingColors!.accentBackground
                                    : isArrived
                                                ? const Color(0xFF8B5CF6)
                                            : isStandby
                                                ? const Color(0xFFFACC15)
                                            : isFloating
                                            ? const Color(0xFFF97316)
                                            : isFirstCalling
                                                ? const Color(0xFF3E9AF4)
                                            : activeStatus
                                                ? const Color(0xFF3E9AF4)
                                                : const Color(0xFFE5E8EC),
                                    borderRadius: BorderRadius.circular(8)),
                                child: serving
                                    ? Icon(Icons.local_shipping,
                                        color: servingColors!.accentText, size: 19)
                                    : status == 'arrived'
                                        ? const Icon(Icons.document_scanner_outlined, color: Colors.white, size: 20)
                                    : status == 'standby'
                                        ? const Icon(Icons.pause, color: Colors.white, size: 20)
                                    : status == 'calling'
                                        ? const Icon(Icons.campaign, color: Colors.white, size: 20)
                                        : status == 'floating'
                                            ? const Icon(Icons.update, color: Colors.white, size: 20)
                                            : Text('${entry['waiting_number'] ?? index + 1}'.padLeft(2, '0'),
                                        style: TextStyle(
                                            color: const Color(0xFF536170),
                                            fontWeight: FontWeight.w900))),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(plate,
                                      style: const TextStyle(
                                          color: Color(0xFF202A35),
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800),
                                      overflow: TextOverflow.ellipsis),
                                  serving
                                      ? Text(
                                          _servingRuntime(entry),
                                          style: TextStyle(
                                            color: servingColors!.accentText,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                isArrived
                                                    ? 'Arrived'
                                                    : isStandby
                                                    ? 'Stand By - ${_activeRuntime(entry)}'
                                                    : activeStatus
                                                        ? '${status == 'calling' ? 'Calling' : 'Floating'} - ${_activeRuntime(entry)}'
                                                        : 'Waiting',
                                                style: TextStyle(
                                                  color: isArrived
                                                      ? const Color(0xFF7E22CE)
                                                      : isStandby
                                                      ? _activeRuntimeColor(entry)
                                                      : isFirstCalling
                                                          ? const Color(0xFF1D4ED8)
                                                          : activeStatus
                                                              ? _activeRuntimeColor(entry)
                                                              : const Color(0xFF68737B),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (isStandby && entry['standby_code'] != null && entry['standby_code'].toString().isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFEF9C3),
                                                  borderRadius: BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  entry['standby_code'].toString(),
                                                  style: const TextStyle(color: Color(0xFFA16207), fontSize: 11, fontWeight: FontWeight.w900),
                                                ),
                                              ),
                                            ],
                                          ],
                                        )
                                ])),
                            if (!serving)
                              Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isScanEligible)
                                      ElevatedButton.icon(
                                        onPressed: () => _showEntryDetails(entry),
                                        icon: isArrived
                                            ? const Icon(Icons.document_scanner_outlined, color: Colors.white, size: 17)
                                            : const Icon(Icons.qr_code_scanner, color: Colors.white, size: 17),
                                        label: Text(isArrived ? 'PLATE' : 'QR', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: isArrived
                                              ? const Color(0xFF4CAF50)
                                              : const Color(0xFF9333EA),
                                          foregroundColor: Colors.white,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                        ),
                                      ),
                                    if (isScanEligible) const SizedBox(width: 12),
                                    Text(
                                      _sizeType(entry),
                                      style: TextStyle(
                                          color: isArrived
                                              ? const Color(0xFF7E22CE)
                                              : isStandby
                                              ? const Color(0xFFA16207)
                                              : isFloating
                                                  ? const Color(0xFFC2410C)
                                                  : isFirstCalling
                                                      ? const Color(0xFF1D4ED8)
                                                  : activeStatus
                                                      ? const Color(0xFF1D4ED8)
                                                      : const Color(0xFF536170),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w900),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isArrived
                                            ? const Color(0xFFF3E8FF)
                                            : isStandby
                                            ? const Color(0xFFFEF9C3)
                                            : isFloating
                                                ? const Color(0xFFFFEDD5)
                                                : isFirstCalling
                                            ? const Color(0xFFDBEAFE)
                                                    : activeStatus
                                                        ? const Color(0xFFDBEAFE)
                                                        : const Color(0xFFE5E8EC),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        (entry['direction'] ?? direction ?? '').toString(),
                                        style: TextStyle(
                                            color: isArrived
                                                ? const Color(0xFF7E22CE)
                                                : isStandby
                                                ? const Color(0xFFA16207)
                                                : isFloating
                                                    ? const Color(0xFFC2410C)
                                                    : isFirstCalling
                                                        ? const Color(0xFF1D4ED8)
                                                        : activeStatus
                                                            ? const Color(0xFF1D4ED8)
                                                            : const Color(0xFF536170),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900),
                                      ),
                                    ),
                                  ],
                              )
                            else
                              Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _sizeType(entry),
                                      style: TextStyle(
                                          color: servingColors!.accentText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w900),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                            color: servingColors.accentBackground,
                                            borderRadius: BorderRadius.circular(6)),
                                        child: Text(
                                            (entry['direction'] ?? '').toString(),
                                            style: TextStyle(
                                                color: servingColors.accentText,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w900)))
                                  ])
                          ])));
                      if (pulseController == null) return card;
                      return AnimatedBuilder(
                          animation: pulseController,
                          child: card,
                          builder: (_, child) => Transform.scale(
                              scale: 1 + pulseController.value * (status == 'calling' ? 0.025 : 0.012),
                              child: child));
                    }))
      ]),
    );
  }
}
