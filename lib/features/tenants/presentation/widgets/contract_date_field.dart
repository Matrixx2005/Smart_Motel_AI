import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../domain/contract_expiry.dart';

class ContractDateField extends StatelessWidget {
  const ContractDateField({
    super.key,
    required this.label,
    required this.value,
    required this.firstDate,
    required this.onChanged,
    required this.validator,
    this.allowClear = false,
    this.enabled = true,
  });

  final String label;
  final DateTime? value;
  final DateTime firstDate;
  final ValueChanged<DateTime?> onChanged;
  final String? Function(DateTime?) validator;
  final bool allowClear;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return FormField<DateTime>(
      validator: (_) => validator(value),
      builder: (field) => InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          errorText: field.errorText,
          border: const OutlineInputBorder(),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: !enabled
                  ? null
                  : () async {
                      final first = contractCalendarDay(firstDate);
                      var initial = contractCalendarDay(
                        value ?? DateTime.now(),
                      );
                      if (initial.isBefore(first)) initial = first;
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: initial,
                        firstDate: first,
                        lastDate: DateTime(9999, 12, 31),
                      );
                      if (picked != null && context.mounted) onChanged(picked);
                    },
              icon: const Icon(AppIcons.calendarMonth),
              label: Text(
                value == null
                    ? 'Chọn ngày hết hạn'
                    : DateFormat('dd/MM/yyyy').format(value!),
              ),
            ),
            if (allowClear && value != null)
              TextButton(
                onPressed: enabled ? () => onChanged(null) : null,
                child: const Text('Bỏ ngày hết hạn'),
              ),
          ],
        ),
      ),
    );
  }
}
