import 'package:flutter/material.dart';

class ReviewConnectionFields extends StatelessWidget {
  const ReviewConnectionFields({
    super.key,
    required this.url,
    required this.token,
    required this.enabled,
  });
  final TextEditingController url;
  final TextEditingController token;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Service de relecture en ligne'),
    subtitle: const Text('Configuration du service de votre organisation'),
    children: [
      TextField(
        controller: url,
        enabled: enabled,
        decoration: const InputDecoration(
          labelText: 'Adresse HTTPS du service',
        ),
      ),
      TextField(
        controller: token,
        enabled: enabled,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: 'Jeton d’accès au service',
        ),
      ),
      const Text(
        'Le jeton reste dans cette session. Les textes sont envoyés au service lorsque vous lancez la relecture.',
      ),
    ],
  );
}
