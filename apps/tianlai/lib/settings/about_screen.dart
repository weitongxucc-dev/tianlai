import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';

class AboutTianlaiScreen extends StatelessWidget {
  const AboutTianlaiScreen({super.key});

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: tianlaiDetailBar(context, '关于天籁'),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('天籁之声', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 18),
          const Text('本应用使用小米 MiSans 字体。'),
          const SizedBox(height: 8),
          const Text(
            'MiSans VF 4.009\nCopyright © 2020-2025 Beijing Xiaomi Mobile Software Co.,Ltd. All Rights Reserved.',
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('字体与第三方许可'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const _FontLicenses()),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FontLicenses extends StatelessWidget {
  const _FontLicenses();

  @override
  Widget build(BuildContext context) => TianlaiSpaceScaffold(
    space: TianlaiVisualSpace.tool,
    appBar: tianlaiDetailBar(context, '字体与第三方许可'),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (final (name, file) in const [
            ('MiSans 字体知识产权许可协议', 'MiSans-license'),
            ('Noto Sans SC', 'notosanssc-OFL'),
            ('Noto Serif SC', 'notoserifsc-OFL'),
            ('JetBrains Mono', 'jetbrainsmono-OFL'),
          ])
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(name),
              children: [
                FutureBuilder<String>(
                  future: rootBundle.loadString('assets/fonts/$file.txt'),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return const Text('未能加载许可文本，请重新打开。');
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    return SelectableText(snapshot.requireData);
                  },
                ),
              ],
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('其他第三方许可'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showLicensePage(context: context, applicationName: '天籁之声'),
          ),
        ],
      ),
    ),
  );
}
