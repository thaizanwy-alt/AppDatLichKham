import 'dart:async';
import 'package:flutter/material.dart';
import '../../../widgets/patient_surface.dart';

class BannerSlider extends StatefulWidget {
  final bool active;
  final ValueChanged<int> onSelected;
  final ImageProvider Function(String)? imageProvider;
  const BannerSlider({
    super.key,
    this.active = true,
    required this.onSelected,
    this.imageProvider,
  });
  @override
  State<BannerSlider> createState() => _BannerSliderState();
}

class _BannerSliderState extends State<BannerSlider>
    with WidgetsBindingObserver {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  Timer? _timer;
  bool _foreground = true;
  bool _userScrolling = false;
  ModalRoute<dynamic>? _route;
  static const _banners = [
    {
      'image':
          'https://images.unsplash.com/photo-1638202993928-7267aad84c31?q=80&w=800&auto=format&fit=crop',
      'title': 'Đặt lịch khám',
      'subtitle': 'Chọn bác sĩ và giờ còn trống',
    },
    {
      'image':
          'https://images.unsplash.com/photo-1579684385127-1ef15d508118?q=80&w=800&auto=format&fit=crop',
      'title': 'Bác sĩ phòng khám',
      'subtitle': 'Xem thông tin công khai của từng bác sĩ',
    },
    {
      'image':
          'https://images.unsplash.com/photo-1519494026892-80bbd2d6fd0d?q=80&w=800&auto=format&fit=crop',
      'title': 'Kết quả của bạn',
      'subtitle': 'Xem kết quả đã được bác sĩ hoàn tất',
    },
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(BannerSlider old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _foreground = s == AppLifecycleState.resumed;
    if (!_foreground) _userScrolling = false;
    _syncTimer();
  }

  // Đồng bộ bộ hẹn giờ tự chuyển khi tab hoặc ứng dụng đổi trạng thái.
  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!mounted || !widget.active || !_foreground || _userScrolling) return;
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted ||
          !widget.active ||
          !_foreground ||
          !(_route?.isCurrent ?? true) ||
          !_pageController.hasClients)
        return;
      _pageController.animateToPage(
        (_currentPage + 1) % _banners.length,
        duration: const Duration(milliseconds: 800),
        curve: Curves.fastOutSlowIn,
      );
    });
  }

  bool _onScroll(ScrollNotification notification) {
    if (!mounted || notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolling = true;
      _syncTimer();
    }
    if (notification is ScrollEndNotification && _userScrolling) {
      _userScrolling = false;
      _syncTimer();
    }
    return false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        height: (MediaQuery.textScalerOf(context).scale(14) / 14 > 1.25
            ? 190 *
                  (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                    1.0,
                    4.0,
                  )
            : 122 + (MediaQuery.sizeOf(context).width < 380 ? 18 : 0)),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: PageView.builder(
            key: const ValueKey('home-carousel'),
            controller: _pageController,
            itemCount: _banners.length,
            onPageChanged: (page) {
              if (mounted) setState(() => _currentPage = page);
            },
            itemBuilder: (context, index) {
              final b = _banners[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Material(
                      color: const Color(0xFF103A46),
                      child: InkWell(
                        key: ValueKey('banner-$index'),
                        onTap: () => widget.onSelected(index),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image(
                              image:
                                  widget.imageProvider?.call(b['image']!) ??
                                  const AssetImage(clinicDemoImage),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const ColoredBox(color: Color(0xFF103A46)),
                            ),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    Color(0xE8102C43),
                                    Color(0x88102C43),
                                    Color(0x38102C43),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    const [
                                      'ĐẶT LỊCH TRỰC TUYẾN',
                                      'BÁC SĨ PHÒNG KHÁM',
                                      'KẾT QUẢ KHÁM',
                                    ][index],
                                    style: const TextStyle(
                                      color: patientMint,
                                      fontSize: 10,
                                    ),
                                  ),
                                  Text(
                                    index == 0
                                        ? 'Chọn giờ khám thuận tiện'
                                        : b['title']!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    b['subtitle']!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          _banners.length,
          (index) => Semantics(
            label: 'Banner ${index + 1}/${_banners.length}',
            selected: index == _currentPage,
            child: AnimatedContainer(
              key: ValueKey('banner-dot-$index'),
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              height: 6,
              width: index == _currentPage ? 24 : 6,
              decoration: BoxDecoration(
                color: index == _currentPage
                    ? Colors.teal
                    : Colors.teal.withValues(alpha: .2),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
