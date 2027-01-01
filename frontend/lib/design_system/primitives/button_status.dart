part of 'primary_button.dart';

/// A slow answer should look different from an ignored tap. Use the same
/// two lines as a retry. Keep the action (including the full name) in view.
/// The timer affects only the words. It never delays input or an answer.
mixin _ButtonStatus on State<PrimaryButton> {
  Timer? _notice;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(PrimaryButton old) {
    super.didUpdateWidget(old);
    if (old.tap != widget.tap ||
        old.label != widget.label ||
        old.tries != widget.tries) {
      _watch();
    }
  }

  void _watch() {
    _notice?.cancel();
    _slow = false;
    if (!widget.tap.held || !(widget.roomForDetail || widget.againNames)) {
      return;
    }
    _notice = Timer(const Duration(seconds: 1), () {
      setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _notice?.cancel();
    super.dispose();
  }

  bool get _lost => widget.tap.again;
  Words get _tries => widget.tries ?? widget.label;
  Words get _title => _slow
      ? BannerCopy.confirming
      : _lost
      ? BannerCopy.tryAgain
      : widget.label;
  String? get _under => !_slow && !_lost
      ? widget.detail
      : widget.roomForDetail || widget.againNames
      ? _tries
      : null;

  String? get _value => _slow
      ? BannerCopy.confirming
      : widget.busy || widget.tap.held
      ? SpokenCopy.working
      : _PrimaryButtonState._staysDown(widget)
      ? SpokenCopy.pressed(_lost ? null : widget.detail)
      : _lost
      ? null
      : widget.detail;
}
