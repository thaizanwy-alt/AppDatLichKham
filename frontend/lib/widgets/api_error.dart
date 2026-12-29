import 'package:flutter/material.dart';
import '../services/api_client.dart';

String apiErrorText(Object error) => error is ApiFailure
    ? error.message
    : 'Không thể xử lý yêu cầu. Vui lòng thử lại.';
Future<bool> uiApiAction(
  BuildContext context,
  Future<bool> Function() action,
) async {
  try {
    return await action();
  } catch (error) {
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(apiErrorText(error))));
    return false;
  }
}

class ApiErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback retry;
  const ApiErrorPanel({super.key, required this.message, required this.retry});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          TextButton(onPressed: retry, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}
