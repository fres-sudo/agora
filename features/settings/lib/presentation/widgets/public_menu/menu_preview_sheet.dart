import 'dart:async';

import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:flutter/material.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_flutter/webview_flutter.dart';

class MenuPreviewSheet extends StatefulWidget {
  const MenuPreviewSheet({
    required this.preview,
    required this.onCreateNewPreview,
    super.key,
  });

  final MenuPreview preview;
  final VoidCallback onCreateNewPreview;

  @override
  State<MenuPreviewSheet> createState() => _MenuPreviewSheetState();
}

class _MenuPreviewSheetState extends State<MenuPreviewSheet> {
  late final WebViewController _controller;
  Timer? _expiryTimer;
  bool _loading = true;
  bool _failed = false;
  late bool _expired;

  @override
  void initState() {
    super.initState();
    _expired = widget.preview.isExpiredAt(DateTime.now());
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => _updateLoading(true),
          onPageFinished: (_) => _updateLoading(false),
          onWebResourceError: (error) {
            if (mounted && (error.isForMainFrame ?? false)) {
              setState(() {
                _loading = false;
                _failed = true;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.preview.url));
    _expiryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final expired = widget.preview.isExpiredAt(DateTime.now());
      if (mounted && expired != _expired) setState(() => _expired = expired);
      if (expired) _expiryTimer?.cancel();
    });
  }

  void _updateLoading(bool loading) {
    if (!mounted) return;
    setState(() {
      _loading = loading;
      if (loading) _failed = false;
    });
  }

  void _retry() {
    _updateLoading(true);
    _controller.loadRequest(Uri.parse(widget.preview.url));
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .9,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.all(context.tokens.spacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppText.headingSm('Menu preview'),
                          AppText.bodySm(
                            'Temporary mobile preview · expires at ${TimeOfDay.fromDateTime(widget.preview.expiresAt.toLocal()).format(context)}',
                            color: context.colors.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                    AppIconButton.secondary(
                      tooltip: 'Close',
                      icon: const Icon(AgoraIcons.x_mark),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (_loading && !_expired)
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: _expired
                    ? _ExpiredPreview(onRetry: widget.onCreateNewPreview)
                    : Stack(
                        children: [
                          WebViewWidget(controller: _controller),
                          if (_failed)
                            ColoredBox(
                              color: context.colors.background,
                              child: _PreviewError(onRetry: _retry),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ExpiredPreview extends StatelessWidget {
  const _ExpiredPreview({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(context.tokens.spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AgoraIcons.clock, size: 42),
          SizedBox(height: context.tokens.spacing.md),
          const AppText.titleMd('This preview has expired'),
          SizedBox(height: context.tokens.spacing.xs),
          const AppText.body(
            'Create a new preview from the current local catalog. It has not been published.',
            textAlign: TextAlign.center,
          ),
          SizedBox(height: context.tokens.spacing.lg),
          AppButton.primary(label: 'Create new preview', onPressed: onRetry),
        ],
      ),
    ),
  );
}

class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(context.tokens.spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppText.titleMd('The preview could not be loaded'),
          SizedBox(height: context.tokens.spacing.xs),
          const AppText.body(
            'Check your connection and retry before the preview expires.',
            textAlign: TextAlign.center,
          ),
          SizedBox(height: context.tokens.spacing.lg),
          AppButton.outline(label: 'Retry preview', onPressed: onRetry),
        ],
      ),
    ),
  );
}
