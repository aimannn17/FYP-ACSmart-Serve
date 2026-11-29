import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Opens the ToyyibPay payment page INSIDE the app.
///
/// When ToyyibPay finishes (Success or Failed) it sends the customer to the
/// bill's return URL. This page spots that, closes itself, and the customer
/// is back on the app's payment result screen. They never see ToyyibPay's
/// login page.
///
/// Returns true when the page was shown.
Future<bool> openPaymentInApp(BuildContext context, String url) async {
  await Navigator.push<void>(
    context,
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => PaymentWebView(url: url)),
  );
  return true;
}

/// True when [url] is where ToyyibPay sends the customer after paying.
bool isToyyibReturn(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return false;
  final q = u.queryParameters;
  // ToyyibPay adds ?status_id=..&billcode=..&order_id=.. to the return URL.
  if (q.containsKey('status_id') && (q.containsKey('billcode') || q.containsKey('order_id'))) return true;
  // Fallback: ToyyibPay's home or login page means the payment is finished.
  return u.host.endsWith('toyyibpay.com') &&
      (u.path.isEmpty || u.path == '/' || u.path.startsWith('/access/login'));
}

class PaymentWebView extends StatefulWidget {
  const PaymentWebView({super.key, required this.url});
  final String url;

  @override
  State<PaymentWebView> createState() => _PaymentWebViewState();
}

class _PaymentWebViewState extends State<PaymentWebView> {
  late final WebViewController _controller;
  bool _done = false;
  int _progress = 0;

  void _finish() {
    if (_done || !mounted) return;
    _done = true;
    Navigator.pop(context);
  }

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (isToyyibReturn(request.url)) {
              _finish();
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (isToyyibReturn(url)) _finish();
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null && isToyyibReturn(url)) _finish();
          },
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ToyyibPay'),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _finish),
        bottom: _progress < 100
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress / 100),
              )
            : null,
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}
