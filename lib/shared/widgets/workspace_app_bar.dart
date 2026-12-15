import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// Page title and real actions remain usable on narrow screens.
class WorkspaceAppBar extends StatelessWidget implements PreferredSizeWidget {
  const WorkspaceAppBar(
      {super.key,
      required this.title,
      this.actions,
      this.bottom,
      this.automaticallyImplyLeading = false});
  final Widget title;
  final bool automaticallyImplyLeading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  static const _descriptions = {
    'Tổng quan': 'Những điều bạn cần nắm trong hôm nay.',
    'Quản lý phòng': 'Theo dõi tình trạng, giá thuê và tiện nghi từng phòng.',
    'Người thuê & hợp đồng': 'Thông tin người ở, thời hạn và lịch sử hợp đồng.',
    'Điện nước & Hóa đơn': 'Ghi chỉ số, lập hóa đơn và theo dõi thanh toán.',
    'Dịch vụ': 'Cấu hình các khoản dịch vụ cho từng hợp đồng.',
    'Chi phí': 'Ghi lại và kiểm soát các khoản chi của nhà trọ.',
    'Sổ quỹ': 'Dòng tiền thu chi, rõ ràng theo từng kỳ.',
    'Báo cáo': 'Hiểu tình hình cho thuê qua số liệu thực tế.',
    'Bảo trì': 'Theo dõi công việc sửa chữa và chi phí liên quan.',
    'Yêu cầu người thuê': 'Tiếp nhận, phản hồi và theo dõi việc xử lý.',
    'Nhân viên': 'Quản lý thành viên và quyền truy cập nhà trọ.',
    'Nhà trọ': 'Quản lý và chuyển đổi giữa các nhà trọ của bạn.',
  };
  @override
  Size get preferredSize =>
      Size.fromHeight(88 + (bottom?.preferredSize.height ?? 0));
  @override
  Widget build(BuildContext context) => AppBar(
        automaticallyImplyLeading: automaticallyImplyLeading,
        toolbarHeight: 88,
        titleSpacing: MediaQuery.sizeOf(context).width < 600 ? 16 : 28,
        bottom: bottom,
        title: LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 620;
          final hasActions = actions?.isNotEmpty ?? false;
          final description =
              title is Text ? _descriptions[(title as Text).data] : null;
          final heading = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                DefaultTextStyle(
                    style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: compact ? 21 : 27,
                        fontWeight: FontWeight.w700,
                        color: context.colors.textPrimary,
                        letterSpacing: -.7),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: title),
                if (description != null && !(compact && hasActions)) ...[
                  const SizedBox(height: 5),
                  Text(description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: context.colors.textSecondary)),
                ],
              ]);
          if (compact && hasActions) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  heading,
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: actions!)),
                ]);
          }
          return Row(children: [
            Expanded(child: heading),
            if (hasActions) ...actions!
          ]);
        }),
      );
}
