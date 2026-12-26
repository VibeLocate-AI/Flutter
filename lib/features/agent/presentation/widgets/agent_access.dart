import 'package:flutter/material.dart';

import '../../../../core/auth/auth_role.dart';

class AgentAccess extends StatefulWidget {
  const AgentAccess({super.key, required this.child});

  final Widget child;

  @override
  State<AgentAccess> createState() => _AgentAccessState();
}

class _AgentAccessState extends State<AgentAccess> {
  late final Future<bool> _allowed = AuthRole.hasAgentSession();

  @override
  Widget build(BuildContext context) {
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return FutureBuilder<bool>(
      future: _allowed,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data == true) return widget.child;
        final navigator = Navigator.of(context);
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 36),
                  const SizedBox(height: 12),
                  Text(
                    arabic
                        ? 'هاي الصفحة لحسابات الوكلاء.'
                        : 'This page is for agent accounts.',
                    textAlign: TextAlign.center,
                  ),
                  if (navigator.canPop())
                    TextButton(
                      onPressed: () => navigator.maybePop(),
                      child: Text(arabic ? 'رجوع' : 'Back'),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
