part of 'join_screen.dart';

// 01 on the painted village board: what [JoinView] holds and does, handed to
// [FirstBoard]. Part of join_screen.dart.

extension _JoinOnBoard on _JoinViewState {
  Widget _onBoard() {
    final link = widget.code;
    final busy = widget.busy;
    final banner = widget.banner;
    final idle = busy == null && !widget.seated;
    final step = link != null
        ? FirstStep.link
        : _codeOpen
        ? FirstStep.code
        : FirstStep.ways;
    final code = link ?? (_codeOpen && _coded ? _code.text : null);
    // A code that was refused is not asked again as it stands: it is changed.
    final refused =
        banner != null && link == null && widget.onBannerAction == null;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final join = code == null || widget.seated || refused
        ? null
        : _join(
            plaque: JoinPlaque.join,
            code: code,
            size: ButtonSize.large,
            busy: busy,
          );
    return FirstBoard(
      step: step,
      name: _name,
      nameFocus: _nameFocus,
      nameNudge: _nameNudge,
      nameLength: JoinView.nameLength,
      nameFormatter: _NameFormatter(),
      onNameEntered: () => _nameEntered(link),
      autofocusName: widget.name.isEmpty,
      code: _code,
      codeFocus: _codeFocus,
      codeLength: JoinView.codeLength,
      codeFormatter: _CodeFormatter(),
      onCodeEntered: () {
        if (_coded && _named && idle) widget.onJoin(_typedName, _code.text);
      },
      autofocusCode: _named && !_scannedIn,
      lastWon: widget.lastWon,
      online: widget.online,
      notice: banner == null
          ? null
          : BoardSaid(
              message: banner,
              action: widget.bannerAction,
              onAction: widget.onBannerAction,
            ),
      onScan: widget.scanner == null || !idle
          ? null
          : _named
          ? widget.onScanOpen
          : _needName,
      onType: !idle
          ? null
          : _named
          ? () => _open(true)
          : _needName,
      join: keyboard ? join : null,
      notes: const NotesLine(),
      foot: BoldFoot(
        settings: Sounds.available ? const TableSoundSwitch() : null,
        words: const [JoinCopy.startTable, JoinCopy.join],
        main: join != null && !keyboard
            ? join
            : code != null || widget.seated
            ? const SizedBox.shrink()
            : _start(plaque: JoinPlaque.start, busy: busy),
      ),
    );
  }
}
