import 'package:flutter/material.dart';

import '../../widgets/widgets_exports.dart';
import '../home/home_view_model.dart';
import '../store_kit/store_kit.dart';

/// Otzaria as one program in the programs home; its own pages open from here.
class OtzariaProgramCard extends StatelessWidget {
  const OtzariaProgramCard({
    super.key,
    required this.model,
    required this.onOpen,
  });

  final HomeViewModel model;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.strings.customApps;
    final m = model;
    final version = m.installedVersion ?? m.driveAppVersion;
    final onDrive = m.guidance.hereItems.isNotEmpty;
    final online = m.onlineAppVersion != null ||
        m.onlineLibraryVersion != null ||
        m.onlineCompanionNames != null ||
        m.onlinePluginChanges > 0;
    final working = m.downloadBehind ||
        m.downloadResultWaiting ||
        switch (m.task) {
          HomeTask.downloading ||
          HomeTask.installingApp ||
          HomeTask.updatingLibrary ||
          HomeTask.syncingPlugins ||
          HomeTask.updatingPlugins ||
          HomeTask.exportingStore =>
            true,
          _ => false,
        };
    return StoreItemCard(
      icon: const StoreIcon(imagePath: null),
      title: t.otzariaCardTitle,
      meta: StoreMetaLine(
        items: [
          if (working) StoreMetaChip(t.otzariaTaskChip, tonal: true),
          if (online) StoreMetaChip(t.chipUpdateOnline, tonal: true),
          if (onDrive)
            m.installedVersion == null
                ? StoreMetaChip(t.chipOnDriveNotInstalled)
                : StoreMetaChip(t.chipNewerOnDrive, tonal: true),
          if (version != null) StoreMetaItem(t.versionLabel(version)),
        ],
      ),
      description: t.otzariaCardDescription,
      onTap: onOpen,
      action: ActionButton.neutral(
        text: t.openOtzariaButton,
        onPressed: onOpen,
      ),
    );
  }
}
