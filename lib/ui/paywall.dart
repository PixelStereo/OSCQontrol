// The offer: the free app holds a few widgets; one purchase, no subscription, takes the limit away (a serial number on a computer).
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../state/store.dart';
import 'theme.dart';

bool _open = false;

Future<void> showPaywall(BuildContext context, AppState app) async {
  final pro = app.pro;
  if (pro == null || pro.owned || _open) return;
  _open = true;
  try {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _Paywall(app: app),
    );
  } finally {
    _open = false;
  }
}

class _Paywall extends StatelessWidget {
  const _Paywall({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final pro = app.pro!;
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) {
        if (pro.owned) {
          // bought or restored: the sheet has done its job
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).maybePop();
          });
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Unlock every widget', style: K.label(size: 22)),
                const SizedBox(height: 10),
                Text(
                  'The free app holds ${Store.freeWidgets} widgets. One purchase removes the limit: as many widgets, pages and views as you like. No subscription, no account.',
                  style: K.label(
                    size: 14,
                    color: K.dim,
                    weight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'A layout that holds more is not lost: its other widgets wait, locked, until you unlock.',
                  style: K.caption(size: 12.5),
                ),
                if (pro.error != null) ...[
                  const SizedBox(height: 12),
                  Text(pro.error!, style: K.label(size: 13, color: K.bad)),
                ],
                const SizedBox(height: 20),
                if (pro.bySerial)
                  _SerialField(app: app)
                else ...[
                  SizedBox(
                    width: double.infinity,
                    child: KButton(
                      icon: Icons.lock_open_rounded,
                      label: pro.price == null
                          ? 'Unlock'
                          : 'Unlock · ${pro.price}',
                      size: 48,
                      on: true,
                      onTap: pro.busy ? null : pro.buy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: KButton(
                      label: pro.busy
                          ? 'Waiting for the store…'
                          : 'Restore purchases',
                      size: 42,
                      onTap: pro.busy ? null : pro.restore,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SerialField extends StatefulWidget {
  const _SerialField({required this.app});

  final AppState app;

  @override
  State<_SerialField> createState() => _SerialFieldState();
}

class _SerialFieldState extends State<_SerialField> {
  final _serial = TextEditingController();

  @override
  void dispose() {
    _serial.dispose();
    super.dispose();
  }

  void _activate() => widget.app.pro!.activate(_serial.text);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: _serial,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        minLines: 1,
        maxLines: 4,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _activate(),
        decoration: const InputDecoration(
          labelText: 'Serial number',
          hintText: 'OSCQ1.…',
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: KButton(
          icon: Icons.lock_open_rounded,
          label: 'Activate',
          size: 48,
          on: true,
          onTap: _activate,
        ),
      ),
    ],
  );
}
