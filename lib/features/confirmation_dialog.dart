import 'package:flutter/material.dart';

Future<bool?> showConfirmationDialog(
  BuildContext context, {
  required String title,
  String? message,
  Widget? scrollableBody,
  String? cancelLabel = '取消',
  String confirmLabel = '确定',
}) {
  const wine = Color(0xff5b1423);
  const labelStyle = TextStyle(
    fontSize: 17,
    height: 24 / 17,
    fontWeight: FontWeight.w500,
  );
  return showDialog<bool>(
    context: context,
    barrierDismissible: scrollableBody == null,
    useSafeArea: scrollableBody != null,
    barrierColor: const Color(0x99000000),
    builder: (c) => PopScope(
      canPop: scrollableBody == null,
      child: Dialog(
        insetPadding: const EdgeInsets.fromLTRB(23, 16, 23, 56),
        constraints: const BoxConstraints(maxWidth: 344),
        elevation: 0,
        backgroundColor: const Color(0xfffdf6ef),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  height: 1.4,
                  color: wine,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: wine,
                  ),
                ),
              ],
              if (scrollableBody != null) ...[
                const SizedBox(height: 16),
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(c).height * .32).clamp(
                        100.0,
                        248.0,
                      ),
                    ),
                    child: SingleChildScrollView(child: scrollableBody),
                  ),
                ),
              ],
              SizedBox(height: scrollableBody == null ? 30 : 18),
              Row(
                children: [
                  if (cancelLabel != null) ...[
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: wine,
                          backgroundColor: const Color(0xfffef6f0),
                          shape: const StadiumBorder(),
                          side: const BorderSide(color: wine),
                          textStyle: labelStyle,
                        ),
                        onPressed: () => Navigator.pop(c, false),
                        child: Text(cancelLabel),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: Colors.white,
                        backgroundColor: wine,
                        shape: const StadiumBorder(),
                        textStyle: labelStyle,
                      ),
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(confirmLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
